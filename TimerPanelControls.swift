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

    var action: String { phase == "ready" ? "start" : paused ? "resume" : "pause" }
    var actionLabel: String { phase == "ready" ? "Start" : paused ? "Resume" : "Pause" }
    var actionIcon: String { action == "pause" ? "pause.fill" : "play.fill" }
    var phaseLabel: String {
        if phase == "ready" { return "Ready to focus" }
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
    private let green = Color(red: 0.25, green: 0.52, blue: 0.42)

    var body: some View {
        let state = store.snapshot
        let color = state.phase == "ready" ? Color.secondary : state.phase == "break" ? green : coral
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 6, height: 6)
                        Text(state.phaseLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Text(state.clock).font(.system(size: 32, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                }
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(state.todayCount)").font(.system(size: 23, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("Pomodoros today").font(.caption2).foregroundStyle(.secondary)
                }
                Divider().frame(height: 32)
                if state.phase != "ready" || state.completed > 0 {
                    Button {
                        onCommand("reset")
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 31, height: 34)
                            .background(Color.primary.opacity(0.055), in: Circle())
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .help("Reset cycle")
                        .accessibilityLabel("Reset cycle")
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
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.actionLabel + " Pomodoro")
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
