// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Foundation

final class PomodoroMenuBar: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var menu = NSMenu()
    private var timer: Timer?
    private var timerCommand = ""
    private var stateURL: URL!
    private var historyURL: URL!
    private var alarmActiveURL: URL!
    private var testAlarmActiveURL: URL!
    private var currentTitle = ""
    private var currentSymbol = ""
    private let setSize = 4

    private struct TimerState: Decodable {
        let phase: String
        let completed: Int
        let deadline: Double?
        let paused: Double?
        let mode: Int?
        let day: String?
    }

    private struct HistoryEntry: Decodable {
        let count: Int
        let minutes: Int
    }

    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let arguments = Array(CommandLine.arguments.dropFirst())
        timerCommand = arguments.count >= 1 ? arguments[0]
            : home.appendingPathComponent(".local/bin/pomodoro").path
        stateURL = arguments.count >= 2 ? URL(fileURLWithPath: arguments[1])
            : home.appendingPathComponent(".local/share/pomodoro/state.json")
        if stateURL.lastPathComponent == "state.json" {
            historyURL = stateURL.deletingLastPathComponent().appendingPathComponent("history.json")
        } else {
            historyURL = stateURL.deletingPathExtension().appendingPathExtension("history.json")
        }
        alarmActiveURL = stateURL.deletingPathExtension().appendingPathExtension("alarm-active")
        let stem = stateURL.deletingPathExtension().lastPathComponent
        testAlarmActiveURL = stateURL.deletingLastPathComponent()
            .appendingPathComponent("\(stem).test.alarm-active")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        refreshStatus()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        if let timer = timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func todayString(now: Date = Date()) -> String {
        dayFormatter.string(from: now)
    }

    private func loadState() -> TimerState {
        let today = todayString()
        if let data = try? Data(contentsOf: stateURL),
           var state = try? JSONDecoder().decode(TimerState.self, from: data) {
            let savedDay = state.day ?? (state.deadline.map { todayString(now: Date(timeIntervalSince1970: $0)) } ?? today)
            if savedDay != today {
                let isActiveUnexpired = (state.phase == "focus" || state.phase == "break")
                    && state.paused == nil
                    && (state.deadline ?? 0) > Date().timeIntervalSince1970
                if !isActiveUnexpired {
                    state = TimerState(
                        phase: "ready",
                        completed: 0,
                        deadline: nil,
                        paused: nil,
                        mode: state.mode ?? 50,
                        day: today
                    )
                }
            }
            return state
        }
        return TimerState(phase: "ready", completed: 0, deadline: nil, paused: nil, mode: 50, day: today)
    }

    private func loadHistory() -> [String: HistoryEntry] {
        guard let data = try? Data(contentsOf: historyURL),
              let history = try? JSONDecoder().decode([String: HistoryEntry].self, from: data) else {
            return [:]
        }
        return history
    }

    private func remainingSeconds(for state: TimerState, now: Double) -> Int {
        if let paused = state.paused {
            return max(0, Int(ceil(paused)))
        }
        guard let deadline = state.deadline else { return 0 }
        return max(0, Int(ceil(deadline - now)))
    }

    private func formatClock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func tomatoImage(outlineOnly: Bool) -> NSImage {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = min(rect.width, rect.height) / 18.0
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 9.0 * s, y: 11.8 * s))
            body.curve(to: NSPoint(x: 15.8 * s, y: 7.3 * s),
                       controlPoint1: NSPoint(x: 13.6 * s, y: 13.0 * s),
                       controlPoint2: NSPoint(x: 16.0 * s, y: 10.5 * s))
            body.curve(to: NSPoint(x: 9.0 * s, y: 1.9 * s),
                       controlPoint1: NSPoint(x: 15.6 * s, y: 3.7 * s),
                       controlPoint2: NSPoint(x: 12.6 * s, y: 1.8 * s))
            body.curve(to: NSPoint(x: 2.2 * s, y: 7.3 * s),
                       controlPoint1: NSPoint(x: 5.4 * s, y: 1.8 * s),
                       controlPoint2: NSPoint(x: 2.4 * s, y: 3.7 * s))
            body.curve(to: NSPoint(x: 9.0 * s, y: 11.8 * s),
                       controlPoint1: NSPoint(x: 2.0 * s, y: 10.5 * s),
                       controlPoint2: NSPoint(x: 4.4 * s, y: 13.0 * s))
            body.close()

            NSColor.black.setFill()
            NSColor.black.setStroke()
            if outlineOnly {
                body.lineWidth = 1.45 * s
                body.lineJoinStyle = .round
                body.stroke()
            } else {
                body.fill()
            }

            if let context = NSGraphicsContext.current {
                context.saveGraphicsState()
                context.compositingOperation = .destinationOut
                if !outlineOnly {
                    let cut = NSBezierPath()
                    cut.move(to: NSPoint(x: 4.3 * s, y: 12.1 * s))
                    cut.curve(to: NSPoint(x: 9.0 * s, y: 10.5 * s),
                              controlPoint1: NSPoint(x: 6.2 * s, y: 11.4 * s),
                              controlPoint2: NSPoint(x: 7.6 * s, y: 10.5 * s))
                    cut.curve(to: NSPoint(x: 13.7 * s, y: 12.1 * s),
                              controlPoint1: NSPoint(x: 10.4 * s, y: 10.5 * s),
                              controlPoint2: NSPoint(x: 11.8 * s, y: 11.4 * s))
                    cut.lineWidth = 1.15 * s
                    cut.lineCapStyle = .round
                    cut.stroke()

                    let shine = NSBezierPath()
                    shine.move(to: NSPoint(x: 4.8 * s, y: 6.7 * s))
                    shine.curve(to: NSPoint(x: 6.1 * s, y: 8.9 * s),
                                controlPoint1: NSPoint(x: 4.8 * s, y: 7.8 * s),
                                controlPoint2: NSPoint(x: 5.3 * s, y: 8.5 * s))
                    shine.lineWidth = 1.15 * s
                    shine.lineCapStyle = .round
                    shine.stroke()
                } else {
                    let notch = NSBezierPath()
                    notch.move(to: NSPoint(x: 6.1 * s, y: 12.0 * s))
                    notch.curve(to: NSPoint(x: 11.9 * s, y: 12.0 * s),
                                controlPoint1: NSPoint(x: 8.0 * s, y: 12.2 * s),
                                controlPoint2: NSPoint(x: 10.0 * s, y: 12.2 * s))
                    notch.lineWidth = 2.6 * s
                    notch.stroke()
                }
                context.restoreGraphicsState()
            }

            let leaves = NSBezierPath()
            leaves.move(to: NSPoint(x: 9.0 * s, y: 13.3 * s))
            leaves.curve(to: NSPoint(x: 3.9 * s, y: 12.8 * s),
                         controlPoint1: NSPoint(x: 7.0 * s, y: 14.1 * s),
                         controlPoint2: NSPoint(x: 5.2 * s, y: 13.7 * s))
            leaves.curve(to: NSPoint(x: 8.0 * s, y: 11.9 * s),
                         controlPoint1: NSPoint(x: 5.6 * s, y: 12.1 * s),
                         controlPoint2: NSPoint(x: 6.9 * s, y: 12.0 * s))
            leaves.curve(to: NSPoint(x: 9.0 * s, y: 10.5 * s),
                         controlPoint1: NSPoint(x: 8.4 * s, y: 11.2 * s),
                         controlPoint2: NSPoint(x: 8.7 * s, y: 10.7 * s))
            leaves.curve(to: NSPoint(x: 10.0 * s, y: 11.9 * s),
                         controlPoint1: NSPoint(x: 9.3 * s, y: 10.7 * s),
                         controlPoint2: NSPoint(x: 9.6 * s, y: 11.2 * s))
            leaves.curve(to: NSPoint(x: 14.1 * s, y: 12.8 * s),
                         controlPoint1: NSPoint(x: 11.1 * s, y: 12.0 * s),
                         controlPoint2: NSPoint(x: 12.4 * s, y: 12.1 * s))
            leaves.curve(to: NSPoint(x: 9.0 * s, y: 13.3 * s),
                         controlPoint1: NSPoint(x: 12.8 * s, y: 13.7 * s),
                         controlPoint2: NSPoint(x: 11.0 * s, y: 14.1 * s))
            leaves.close()
            leaves.fill()

            let stem = NSBezierPath()
            stem.move(to: NSPoint(x: 9.0 * s, y: 12.9 * s))
            stem.curve(to: NSPoint(x: 10.4 * s, y: 16.3 * s),
                       controlPoint1: NSPoint(x: 9.0 * s, y: 14.3 * s),
                       controlPoint2: NSPoint(x: 9.4 * s, y: 15.6 * s))
            stem.lineWidth = 1.6 * s
            stem.lineCapStyle = .round
            stem.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func statusIcon(named name: String) -> NSImage? {
        switch name {
        case "tomato-filled":
            return tomatoImage(outlineOnly: false)
        case "tomato-outline":
            return tomatoImage(outlineOnly: true)
        default:
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            let image = NSImage(systemSymbolName: name, accessibilityDescription: "Pomodoro")?
                .withSymbolConfiguration(config)
            image?.isTemplate = true
            return image
        }
    }

    private func refreshStatus() {
        let now = Date()
        let state = loadState()
        let history = loadHistory()
        let todayCount = history[todayString(now: now)]?.count ?? 0
        let symbolName: String
        let newTitle: String
        if state.phase == "ready" {
            symbolName = "tomato-outline"
            newTitle = " \(todayCount)"
        } else {
            let seconds = remainingSeconds(for: state, now: now.timeIntervalSince1970)
            if state.paused != nil {
                symbolName = "pause.circle.fill"
            } else {
                symbolName = state.phase == "break" ? "cup.and.saucer.fill" : "tomato-filled"
            }
            newTitle = " \(formatClock(seconds)) · \(todayCount)"
        }
        guard let button = statusItem.button else { return }
        if symbolName != currentSymbol {
            currentSymbol = symbolName
            button.image = statusIcon(named: symbolName)
            button.imagePosition = .imageLeading
        }
        if newTitle != currentTitle {
            currentTitle = newTitle
            button.title = newTitle
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func disabledHeader(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, action: Selector, key: String = "", enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
        return item
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let now = Date()
        let state = loadState()
        let history = loadHistory()
        let today = todayString(now: now)
        let todayEntry = history[today] ?? HistoryEntry(count: 0, minutes: 0)

        let statusText: String
        if state.phase == "ready" {
            statusText = "Ready · \(state.completed)/\(setSize)"
        } else {
            let seconds = remainingSeconds(for: state, now: now.timeIntervalSince1970)
            let label = state.phase == "break" ? "Break" : "Focus"
            let index = state.phase == "focus" ? state.completed + 1 : state.completed
            let pause = state.paused != nil ? " · Paused" : ""
            statusText = "\(label) \(formatClock(seconds)) · \(index)/\(setSize)\(pause)"
        }
        menu.addItem(disabledHeader(statusText))
        menu.addItem(.separator())

        let noun = todayEntry.count == 1 ? "pomodoro" : "pomodoros"
        menu.addItem(disabledHeader("Today: \(todayEntry.count) \(noun) (\(todayEntry.minutes) min)"))

        let recentDays = history.keys
            .filter { $0 != today && (history[$0]?.count ?? 0) > 0 }
            .sorted(by: >)
            .prefix(6)
        for day in recentDays {
            if let entry = history[day] {
                menu.addItem(disabledHeader("\(day)  ·  \(entry.count) (\(entry.minutes) min)"))
            }
        }
        menu.addItem(.separator())

        if state.phase == "ready" {
            menu.addItem(actionItem("Start Pomodoro", action: #selector(startTimer)))
        } else if state.paused != nil {
            menu.addItem(actionItem("Resume", action: #selector(resumeTimer)))
        } else {
            menu.addItem(actionItem("Pause", action: #selector(pauseTimer)))
        }

        let alarmActive = FileManager.default.fileExists(atPath: alarmActiveURL.path)
            || FileManager.default.fileExists(atPath: testAlarmActiveURL.path)
        menu.addItem(actionItem("Stop alarm", action: #selector(silenceAlarm), enabled: alarmActive))

        let mode = state.mode ?? 50
        let modeItem = NSMenuItem(title: "Mode", action: nil, keyEquivalent: "")
        let modeMenu = NSMenu()
        let classic = actionItem("Classic (25/5)", action: #selector(setClassicMode))
        classic.state = mode == 25 ? .on : .off
        let extended = actionItem("Extended (50/10)", action: #selector(setExtendedMode))
        extended.state = mode == 50 ? .on : .off
        modeMenu.addItem(classic)
        modeMenu.addItem(extended)
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        menu.addItem(actionItem("Reset cycle", action: #selector(resetCycle)))
        menu.addItem(.separator())
        menu.addItem(actionItem("Quit menu bar", action: #selector(quitApp), key: "q"))
    }

    private func runCommand(_ argument: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: timerCommand)
        process.arguments = [argument]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshStatus()
            }
        }
        try? process.run()
    }

    @objc private func startTimer() { runCommand("start") }
    @objc private func pauseTimer() { runCommand("pause") }
    @objc private func resumeTimer() { runCommand("resume") }
    @objc private func silenceAlarm() { runCommand("silence") }
    @objc private func resetCycle() { runCommand("reset") }
    @objc private func setClassicMode() { runCommand("classic") }
    @objc private func setExtendedMode() { runCommand("extended") }
    @objc private func quitApp() { NSApp.terminate(nil) }
}

let application = NSApplication.shared
let delegate = PomodoroMenuBar()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
