// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import UserNotifications

final class PomodoroNotifier: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private var panel: NSPanel?
    private var silenceButton: NSButton?
    private var countdownLabel: NSTextField?
    private var countdownCaption: NSTextField?
    private var stateURL: URL!
    private var stopURL: URL!
    private var noticeURL: URL!
    private var alarmActiveURL: URL!
    private var token = ""
    private var timerCommand = ""
    private var resumeWork = false
    private var testAlarm = false
    private var alarmSilenced = false
    private var watcher: Timer?

    private struct TimerState: Decodable {
        let phase: String
        let deadline: Double?
        let paused: Double?
        let completed: Int
        let mode: Int?
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 6 || arguments.count == 7 else {
            NSApp.terminate(nil)
            return
        }
        let message = arguments[0]
        stopURL = URL(fileURLWithPath: arguments[1])
        noticeURL = URL(fileURLWithPath: arguments[2])
        stateURL = arguments.count == 7 ? URL(fileURLWithPath: arguments[6])
            : noticeURL.deletingPathExtension().appendingPathExtension("json")
        alarmActiveURL = stopURL.deletingPathExtension().appendingPathExtension("alarm-active")
        token = arguments[3]
        resumeWork = arguments[4] == "resume"
        testAlarm = arguments[4] == "test"
        timerCommand = arguments[5]
        guard isCurrentNotice else {
            NSApp.terminate(nil)
            return
        }

        showPanel(message: message)
        refreshPanel()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Pomodoro"
            content.body = message
            let request = UNNotificationRequest(identifier: self.token, content: content, trigger: nil)
            center.add(request)
        }
        watcher = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if !self.isCurrentNotice {
                NSApp.terminate(nil)
            } else {
                self.refreshPanel()
            }
        }
    }

    private var isCurrentNotice: Bool {
        (try? String(contentsOf: noticeURL, encoding: .utf8)) == token
    }

    private func refreshPanel() {
        if let data = try? Data(contentsOf: stateURL),
           let state = try? JSONDecoder().decode(TimerState.self, from: data) {
            let isReady = state.phase == "ready"
            let seconds = isReady ? (state.mode ?? 50) * 60 : Int(ceil(max(0,
                state.paused ?? ((state.deadline ?? 0) - Date().timeIntervalSince1970))))
            countdownLabel?.stringValue = String(format: "%02d:%02d", seconds / 60, seconds % 60)
            let phase = isReady ? "Next focus session" : (state.phase == "break" ? "Break remaining" : "Focus remaining")
            countdownCaption?.stringValue = state.paused != nil ? "\(phase) · Paused" : phase
        } else {
            countdownLabel?.stringValue = "--:--"
            countdownCaption?.stringValue = "Timer ready"
        }
        let alarmActive = (try? String(contentsOf: alarmActiveURL, encoding: .utf8)) == token
        let stopped = FileManager.default.fileExists(atPath: stopURL.path)
        let canSilence = alarmActive && !stopped && !alarmSilenced
        silenceButton?.isEnabled = canSilence
        silenceButton?.title = canSilence ? "Mute sound" : (alarmSilenced || stopped ? "Sound muted" : "Sound off")
    }

    private func showPanel(message: String) {
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 436, height: 392),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pomodoro"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let tomato = Bundle.main.url(forResource: "tomato-alarm", withExtension: "icns")
            .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = tomato
        installAppMenu()
        let icon = NSImageView()
        icon.image = tomato
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 82),
            icon.heightAnchor.constraint(equalToConstant: 82)
        ])

        let heading = NSTextField(wrappingLabelWithString: message)
        heading.font = .systemFont(ofSize: 21, weight: .semibold)
        heading.alignment = .center
        heading.lineBreakMode = .byWordWrapping
        heading.maximumNumberOfLines = 3
        let detail = testAlarm ? "Your timer will keep running." : (resumeWork
            ? "Start the next focus session when you're ready."
            : "Your break has started automatically.")
        let body = NSTextField(wrappingLabelWithString: detail)
        body.font = .systemFont(ofSize: 15)
        body.alignment = .center
        body.textColor = .secondaryLabelColor
        let text = NSStackView(views: [heading, body])
        text.orientation = .vertical
        text.alignment = .centerX
        text.spacing = 6

        let countdown = NSTextField(labelWithString: "--:--")
        countdown.font = .monospacedDigitSystemFont(ofSize: 52, weight: .semibold)
        countdown.alignment = .center
        countdownLabel = countdown
        let caption = NSTextField(labelWithString: "Timer")
        caption.font = .systemFont(ofSize: 14)
        caption.textColor = .secondaryLabelColor
        caption.alignment = .center
        countdownCaption = caption
        let clock = NSStackView(views: [countdown, caption])
        clock.orientation = .vertical
        clock.alignment = .centerX
        clock.spacing = 2

        let silence = NSButton(title: "Mute sound", target: self, action: #selector(silenceAlarm))
        silence.bezelStyle = .rounded
        silence.controlSize = .large
        self.silenceButton = silence
        let proceed = NSButton(
            title: resumeWork ? "Start next Pomodoro" : (testAlarm ? "Close test" : "Close reminder"),
            target: self,
            action: #selector(continueWork)
        )
        proceed.bezelStyle = .rounded
        proceed.controlSize = .large
        proceed.keyEquivalent = "\r"
        func actionColumn(_ button: NSButton, detail: String) -> NSStackView {
            let hint = NSTextField(labelWithString: detail)
            hint.font = .systemFont(ofSize: 12)
            hint.textColor = .secondaryLabelColor
            hint.alignment = .center
            let column = NSStackView(views: [button, hint])
            column.orientation = .vertical
            column.alignment = .centerX
            column.spacing = 4
            button.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
            return column
        }
        let muteColumn = actionColumn(silence, detail: "Keep this window open")
        let proceedColumn = actionColumn(proceed, detail: resumeWork ? "Begin focus and close" : (testAlarm ? "Timer keeps running" : "Break keeps running"))
        let buttons = NSStackView(views: [muteColumn, proceedColumn])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.distribution = .fillEqually
        buttons.spacing = 12
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let layout = NSStackView(views: [icon, text, clock, buttons])
        layout.orientation = .vertical
        layout.alignment = .centerX
        layout.spacing = 24
        layout.setCustomSpacing(26, after: icon)
        layout.setCustomSpacing(20, after: text)
        layout.translatesAutoresizingMaskIntoConstraints = false
        guard let view = window.contentView else { return }
        view.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            layout.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            layout.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            text.widthAnchor.constraint(equalTo: layout.widthAnchor),
            heading.widthAnchor.constraint(equalTo: text.widthAnchor),
            body.widthAnchor.constraint(equalTo: text.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: layout.widthAnchor)
        ])
        panel = window
        window.center()
        bringPanelToFront()
    }

    private func installAppMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Pomodoro",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    private func bringPanelToFront() {
        guard let window = panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringPanelToFront()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return testAlarm
    }

    @objc private func silenceAlarm() {
        guard isCurrentNotice else { return }
        _ = FileManager.default.createFile(atPath: stopURL.path, contents: Data(), attributes: nil)
        alarmSilenced = true
        refreshPanel()
    }

    @objc private func continueWork() {
        if isCurrentNotice {
            silenceAlarm()
            if resumeWork {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: timerCommand)
                process.arguments = ["start"]
                try? process.run()
            }
        }
        NSApp.terminate(nil)
    }

    func windowWillClose(_ notification: Notification) {
        silenceAlarm()
        if testAlarm {
            NSApp.terminate(nil)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.bringPanelToFront()
            completionHandler()
        }
    }
}

let application = NSApplication.shared
let delegate = PomodoroNotifier()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
