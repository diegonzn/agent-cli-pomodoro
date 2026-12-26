// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import SwiftUI

struct TimerPanelSnapshot: Equatable {
    var phase = "ready"
    var clock = "50:00"
    var paused = false
    var mode = 50
    var completed = 0
    var todayCount = 0
    var todayMinutes = 0
    var day = ""
    var alarmActive = false
    var intervalAlarmActive = false
    var breakFinished = false
    var finishedFocusSeconds: Int?
    var suggestedBreakMinutes = 10

    var action: String { phase == "ready" ? "start" : paused ? "resume" : "pause" }
    var actionLabel: String { phase == "ready" ? "Start" : paused ? "Resume" : "Pause" }
    var actionIcon: String { action == "pause" ? "pause.fill" : "play.fill" }
    var phaseLabel: String {
        if phase == "ready" { return intervalAlarmActive ? "Break finished" : "Ready to focus" }
        if paused { return phase == "break" ? "Break paused" : "Focus paused" }
        return phase == "break" ? "Break time" : "Focusing"
    }
}

final class TimerPanelStore: ObservableObject {
    @Published var snapshot = TimerPanelSnapshot()
}

struct TimerPanelControls: View {
    @ObservedObject var store: TimerPanelStore
    let onCommand: (String) -> Void
    private let coral = Color(red: 0.78, green: 0.34, blue: 0.24)
    var body: some View {
        let state = store.snapshot
        let color = state.phase == "ready" ? Color.secondary : coral
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(state.phaseLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                HStack(spacing: state.phase == "focus" ? 8 : 12) {
                    Text(state.clock).font(.system(size: 32, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(state.todayCount)").font(.system(size: 23, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("Pomodoros today").font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Divider().frame(height: 32)
                    if state.phase == "focus" {
                        Button {
                            onCommand("finish")
                        } label: {
                            Label("Finish", systemImage: "stop.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.50))
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                                .background(coral.opacity(0.10), in: Capsule())
                                .overlay(Capsule().strokeBorder(coral.opacity(0.45)))
                                .contentShape(Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Finish focus session")
                    }
                    Button {
                        onCommand(state.action)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: state.actionIcon).font(.system(size: 11, weight: .semibold))
                            Text(state.actionLabel).font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Color(nsColor: .labelColor), in: Capsule())
                        .contentShape(Rectangle())
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(state.actionLabel + " Pomodoro")
                }
            }
            if state.phase == "ready" || state.alarmActive {
                HStack(spacing: 8) {
                    if state.phase == "ready" {
                        Text("Session").font(.caption).foregroundStyle(.secondary)
                        modeButton(25, label: "25/5", selected: state.mode == 25)
                        modeButton(50, label: "50/10", selected: state.mode == 50)
                    }
                    Spacer(minLength: 0)
                    if state.alarmActive {
                        Button {
                            onCommand("silence")
                        } label: {
                            Label("Stop alarm", systemImage: "bell.slash")
                                .font(.caption.weight(.medium))
                        }.buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(.vertical, 7)
    }

    private func modeButton(_ mode: Int, label: String, selected: Bool) -> some View {
        Button {
            onCommand(mode == 25 ? "classic" : "extended")
        } label: {
            Text(label).font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.primary : Color.secondary)
                .padding(.horizontal, 10).frame(height: 25)
                .background(selected ? Color.primary.opacity(0.10) : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(selected ? 0.32 : 0.15)))
        }.buttonStyle(.plain)
        .accessibilityLabel(mode == 25 ? "Classic 25/5" : "Extended 50/10")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BreakPanelControls: View {
    @ObservedObject var store: TimerPanelStore
    let entrance: Date?
    let onCommand: (String) -> Void
    private let green = Color(red: 0.25, green: 0.52, blue: 0.42)

    var body: some View {
        let state = store.snapshot
        VStack(spacing: 12) {
            BreakEntranceMark(start: entrance)
                .accessibilityHidden(true)
            Text(state.clock)
                .font(.system(size: 56, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .accessibilityLabel("Break remaining: \(state.clock)")
            Text(state.paused ? "Break paused" : "Take a break")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Button {
                    onCommand(state.action)
                } label: {
                    Label(state.paused ? "Resume break" : "Pause break", systemImage: state.actionIcon)
                }
                .buttonStyle(.borderless)
                Button("Skip break") { onCommand("skip-break") }
                    .buttonStyle(.borderless)
                if state.alarmActive {
                    Button {
                        onCommand("silence")
                    } label: {
                        Label("Stop alarm", systemImage: "bell.slash")
                    }
                }
            }
            .font(.subheadline)
            .frame(height: 32)
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [green.opacity(0.14), .clear],
                           center: .center, startRadius: 12, endRadius: 245)
                .accessibilityHidden(true)
        }
    }
}

private struct BreakEntranceMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finished = false
    let start: Date?
    private let duration = 0.66

    var body: some View {
        Group {
            if let start, !reduceMotion, !finished {
                TimelineView(.animation) { timeline in
                    artwork(elapsed: max(0, timeline.date.timeIntervalSince(start)))
                }
                .task {
                    let remaining = max(0, duration - Date().timeIntervalSince(start))
                    do {
                        try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                        finished = true
                    } catch {
                        // Leaving the break cancels the entrance.
                    }
                }
            } else {
                RestCoffeeMark()
            }
        }
        .frame(width: 80, height: 61)
    }

    private func artwork(elapsed: Double) -> some View {
        let burst = min(1.0, max(0.0, (elapsed - 0.12) / 0.33))
        let coffee = min(1.0, max(0.0, (elapsed - 0.27) / 0.34))
        let tomatoScale = 0.72 + min(elapsed / 0.12, 1.0) * 0.12 + burst * 0.22
        return ZStack {
            FocusTomatoMark()
                .scaleEffect(CGFloat(tomatoScale))
                .opacity(1 - min(1, burst * 2.8))
            if burst > 0 {
                particles(progress: burst)
            }
            RestCoffeeMark()
                .scaleEffect(CGFloat(0.92 + coffee * 0.08))
                .opacity(coffee)
        }
    }

    private func particles(progress: Double) -> some View {
        let spread = 1 - pow(1 - progress, 3)
        return Canvas { context, size in
            for index in 0..<8 {
                let angle = Double(index) * Double.pi / 4
                let radius = 19 + spread * Double(15 + index % 3 * 4)
                let diameter: CGFloat = index.isMultiple(of: 2) ? 5 : 3
                let x = size.width / 2 + CGFloat(cos(angle) * radius) - diameter / 2
                let y = size.height / 2 + CGFloat(sin(angle) * radius) - diameter / 2
                let color = index.isMultiple(of: 3)
                    ? Color(red: 0.37, green: 0.64, blue: 0.53)
                    : Color(red: 0.85, green: 0.36, blue: 0.27)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: diameter, height: diameter)),
                             with: .color(color.opacity(1 - progress)))
            }
        }.frame(width: 96, height: 96)
    }
}

struct FocusFinishedControls: View {
    @ObservedObject var store: TimerPanelStore
    let onCommand: (String) -> Void
    let onDone: () -> Void
    @State private var breakMinutes: Int?

    var body: some View {
        let seconds = store.snapshot.finishedFocusSeconds ?? 0
        let duration = seconds < 60 ? "\(seconds)s"
            : seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds / 60)m \(seconds % 60)s"
        VStack(spacing: 14) {
            FocusTomatoMark().accessibilityHidden(true)
            Text("Nice focus session!").font(.largeTitle.weight(.semibold))
            Text("You focused for \(duration).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker("Break duration", selection: Binding(
                get: { breakMinutes ?? store.snapshot.suggestedBreakMinutes },
                set: { breakMinutes = $0 }
            )) {
                ForEach([5, 10, 15, 30], id: \.self) { minutes in
                    Text("\(minutes)m").tag(minutes)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 240)
            Button {
                onCommand("start-break:\(breakMinutes ?? store.snapshot.suggestedBreakMinutes)")
            } label: {
                Label("Start a break", systemImage: "cup.and.saucer.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.85, green: 0.36, blue: 0.27))
            .controlSize(.large)
            .padding(.top, 6)
            Button("Done", action: onDone).buttonStyle(.borderless)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FocusReturnControls: View {
    @ObservedObject var store: TimerPanelStore
    let onCommand: (String) -> Void
    let onViewActivity: () -> Void
    private let coral = Color(red: 0.85, green: 0.36, blue: 0.27)

    var body: some View {
        VStack(spacing: 14) {
            FocusTomatoMark()
                .accessibilityHidden(true)
            Text("Ready to focus?").font(.largeTitle.weight(.semibold))
            Text("\(store.snapshot.mode) min focus session")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                onCommand("start")
            } label: {
                Label("Start focus", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(coral)
            .controlSize(.large)
            .padding(.top, 6)
            HStack(spacing: 16) {
                Button("View activity", action: onViewActivity)
                if store.snapshot.alarmActive {
                    Button("Stop alarm") { onCommand("silence") }
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [coral.opacity(0.12), .clear],
                           center: .center, startRadius: 12, endRadius: 245)
                .accessibilityHidden(true)
        }
    }
}

struct FocusTomatoMark: View {
    var body: some View {
        Canvas { context, _ in
            let tomato = Path(ellipseIn: CGRect(x: 5, y: 17, width: 70, height: 55))
            context.fill(tomato, with: .color(Color(red: 0.85, green: 0.36, blue: 0.27)))
            let leaves = Path { path in
                path.move(to: CGPoint(x: 40, y: 23))
                path.addQuadCurve(to: CGPoint(x: 21, y: 15), control: CGPoint(x: 26, y: 29))
                path.addQuadCurve(to: CGPoint(x: 37, y: 17), control: CGPoint(x: 30, y: 11))
                path.addQuadCurve(to: CGPoint(x: 38, y: 6), control: CGPoint(x: 34, y: 9))
                path.addQuadCurve(to: CGPoint(x: 43, y: 17), control: CGPoint(x: 45, y: 10))
                path.addQuadCurve(to: CGPoint(x: 60, y: 15), control: CGPoint(x: 49, y: 11))
                path.addQuadCurve(to: CGPoint(x: 40, y: 23), control: CGPoint(x: 54, y: 29))
            }
            context.fill(leaves, with: .color(Color(red: 0.27, green: 0.58, blue: 0.43)))
            let expression = Path { path in
                path.move(to: CGPoint(x: 22, y: 34))
                path.addLine(to: CGPoint(x: 34, y: 40))
                path.move(to: CGPoint(x: 46, y: 40))
                path.addLine(to: CGPoint(x: 58, y: 34))
                path.move(to: CGPoint(x: 28, y: 44))
                path.addLine(to: CGPoint(x: 28, y: 46))
                path.move(to: CGPoint(x: 52, y: 44))
                path.addLine(to: CGPoint(x: 52, y: 46))
                path.move(to: CGPoint(x: 36, y: 55))
                path.addQuadCurve(to: CGPoint(x: 48, y: 52), control: CGPoint(x: 44, y: 58))
            }
            context.stroke(expression, with: .color(Color(red: 0.24, green: 0.10, blue: 0.08)),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .frame(width: 80, height: 76)
    }
}

private struct RestCoffeeMark: View {
    private let green = Color(red: 0.37, green: 0.64, blue: 0.53)

    var body: some View {
        Canvas { context, _ in
            let cup = CGRect(x: 10, y: 20, width: 42, height: 32)
            let outline = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            let mug = Path(roundedRect: cup, cornerRadius: 8)
            context.fill(mug, with: .color(green.opacity(0.16)))
            context.stroke(mug, with: .color(green), style: outline)
            let handle = Path { path in
                path.move(to: CGPoint(x: 52, y: 28))
                path.addCurve(to: CGPoint(x: 52, y: 43), control1: CGPoint(x: 67, y: 24),
                              control2: CGPoint(x: 67, y: 45))
                path.move(to: CGPoint(x: 7, y: 57))
                path.addLine(to: CGPoint(x: 57, y: 57))
            }
            context.stroke(handle, with: .color(green), style: outline)
            let face = Path { path in
                for x in [19.0, 35.0] {
                    path.move(to: CGPoint(x: x, y: 34))
                    path.addQuadCurve(to: CGPoint(x: x + 8, y: 34),
                                      control: CGPoint(x: x + 4, y: 38))
                }
                path.move(to: CGPoint(x: 28, y: 41))
                path.addQuadCurve(to: CGPoint(x: 34, y: 41), control: CGPoint(x: 31, y: 45))
            }
            context.stroke(face, with: .color(.primary.opacity(0.72)), style: outline)
            let steam = Path { path in
                for x in [24.0, 36.0] {
                    path.move(to: CGPoint(x: x, y: 15))
                    path.addCurve(to: CGPoint(x: x, y: 4), control1: CGPoint(x: x - 7, y: 11),
                                  control2: CGPoint(x: x + 6, y: 9))
                }
            }
            context.stroke(steam, with: .color(green.opacity(0.65)), style: outline)
        }
        .frame(width: 68, height: 61)
    }
}
