// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Foundation

final class PomodoroMenuBar: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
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
    private var setupWindow: NSWindow?
    private let timerPanelStore = TimerPanelStore()
    private var activityController: ActivityPanelController?
    private var pendingActivityURLs: [URL] = []
    private var launchingInstaller = false
    private let setSize = 4

    private struct TimerState: Decodable {
        let phase: String
        let completed: Int
        let deadline: Double?
        let paused: Double?
        let mode: Int?
        let cycleMode: Int?
        let day: String?
        let breakFinished: Bool?
        let finishedFocus: FinishedFocus?

        struct FinishedFocus: Decodable {
            let seconds: Int
        }

        private enum CodingKeys: String, CodingKey {
            case phase, completed, deadline, paused, mode, day
            case cycleMode = "cycle_mode"
            case breakFinished = "break_finished"
            case finishedFocus = "finished_focus"
        }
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

        activityController = ActivityPanelController(
            timerCommand: timerCommand, stateURL: stateURL, timerStore: timerPanelStore,
            onCommand: { [weak self] in self?.runCommand($0) }
        )

        if installationIsReady(home: home) {
            let opensPanel = arguments.isEmpty && pendingActivityURLs.isEmpty
            startMenuBar()
            if opensPanel { openActivity() }
        } else {
            showSetupWindow(home: home)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if statusItem != nil {
            openActivity()
        } else {
            setupWindow?.makeKeyAndOrderFront(nil)
        }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let requests = urls.filter { $0.scheme == "agent-cli-pomodoro" }
        guard statusItem != nil else {
            pendingActivityURLs.append(contentsOf: requests)
            return
        }
        handleActivityURLs(requests)
    }

    private func handleActivityURLs(_ urls: [URL]) {
        if urls.contains(where: { $0.host == "activity" || isCurrentReturnRequest($0) }) {
            refreshStatus()
            openActivity()
        }
    }

    private func isCurrentReturnRequest(_ url: URL) -> Bool {
        guard url.host == "return-to-focus",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let path = items.first(where: { $0.name == "state" })?.value,
              let expiration = items.first(where: { $0.name == "expires" })?.value,
              let deadline = Double(expiration),
              deadline > Date().timeIntervalSince1970,
              URL(fileURLWithPath: path).resolvingSymlinksInPath() == stateURL.resolvingSymlinksInPath()
        else { return false }
        let state = loadState()
        return state.phase == "ready" && state.breakFinished == true
    }

    private func startMenuBar() {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        menu.delegate = self
        menu.autoenablesItems = false

        refreshStatus()
        if !pendingActivityURLs.isEmpty {
            handleActivityURLs(pendingActivityURLs)
            pendingActivityURLs.removeAll()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        if let timer = timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func installationIsReady(home: URL) -> Bool {
        let launchAgents = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let receipt = home.appendingPathComponent(".local/share/pomodoro/menubar-build")
        guard let build = Bundle.main.object(forInfoDictionaryKey: "PomodoroBuildHash") as? String,
              (try? String(contentsOf: receipt, encoding: .utf8)) == build else { return false }
        return FileManager.default.isExecutableFile(atPath: timerCommand)
            && FileManager.default.fileExists(atPath: launchAgents
                .appendingPathComponent("io.github.diegonzn.agent-cli-pomodoro.timer.plist").path)
            && FileManager.default.fileExists(atPath: launchAgents
                .appendingPathComponent("io.github.diegonzn.agent-cli-pomodoro.menubar.plist").path)
    }

    private func hasPython311(home: URL) -> Bool {
        var candidates = [
            home.appendingPathComponent(".pyenv/shims/python3").path,
            home.appendingPathComponent(".local/bin/python3").path,
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3",
        ]
        let frameworkVersions = "/Library/Frameworks/Python.framework/Versions"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: frameworkVersions) {
            candidates += versions
                .filter { $0 != "Current" }
                .map { "\(frameworkVersions)/\($0)/bin/python3" }
        }

        for candidate in Set(candidates) where FileManager.default.isExecutableFile(atPath: candidate) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: candidate)
            process.arguments = [
                "-c", "import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)",
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus == 0 { return true }
            } catch {
                continue
            }
        }
        return false
    }

    private func showSetupWindow(home: URL) {
        let spanish = Locale.preferredLanguages.first?.hasPrefix("es") ?? false
        let pythonAvailable = hasPython311(home: home)
        let installerAvailable = Bundle.main.url(forResource: "Pomodoro-Setup", withExtension: "pkg") != nil
        let titleText = pythonAvailable ? (spanish ? "Bienvenido a Pomodoro" : "Welcome to Pomodoro")
            : (spanish ? "Antes necesitamos Python" : "Python is needed first")
        let bodyText: String
        let detailText: String
        if !pythonAvailable {
            bodyText = spanish
                ? "El temporizador necesita Python 3.11 o posterior. Instálalo y vuelve a abrir Pomodoro."
                : "The timer needs Python 3.11 or later. Install it, then open Pomodoro again."
            detailText = spanish
                ? "Se abrirá la página oficial de descargas de Python."
                : "We’ll open Python’s official downloads page."
        } else if installerAvailable {
            bodyText = spanish
                ? "Configuraremos el temporizador y conectaremos las herramientas compatibles que ya tengas. No necesitas usar Terminal."
                : "We’ll set up the timer and connect compatible tools already on your Mac. No Terminal commands are needed."
            detailText = spanish
                ? "Se abrirá el instalador de macOS y puede pedirte confirmar con tu contraseña."
                : "The macOS installer will open and may ask you to confirm with your password."
        } else {
            bodyText = spanish
                ? "Esta copia no incluye el instalador completo. Descarga la versión oficial para continuar."
                : "This copy does not include the full installer. Download the official release to continue."
            detailText = spanish
                ? "El instalador configura el temporizador y las integraciones detectadas."
                : "The installer sets up the timer and detected integrations."
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pomodoro"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self

        let background = NSVisualEffectView()
        background.material = .windowBackground
        background.blendingMode = .behindWindow
        background.state = .active
        background.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = background

        let appIcon = NSImageView(image: NSApp.applicationIconImage)
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        appIcon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: titleText)
        title.font = .systemFont(ofSize: 25, weight: .semibold)
        title.alignment = .center

        let body = NSTextField(wrappingLabelWithString: bodyText)
        body.font = .systemFont(ofSize: 14)
        body.textColor = .secondaryLabelColor
        body.alignment = .center

        let detail = NSTextField(wrappingLabelWithString: detailText)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .tertiaryLabelColor
        detail.alignment = .center

        let primaryTitle: String
        let primaryAction: Selector
        if !pythonAvailable {
            primaryTitle = spanish ? "Obtener Python" : "Get Python"
            primaryAction = #selector(openPythonDownloads)
        } else if installerAvailable {
            primaryTitle = spanish ? "Instalar Pomodoro" : "Install Pomodoro"
            primaryAction = #selector(launchSetupInstaller)
        } else {
            primaryTitle = spanish ? "Descargar instalador" : "Download installer"
            primaryAction = #selector(openPomodoroRelease)
        }
        let primary = NSButton(title: primaryTitle, target: self, action: primaryAction)
        primary.bezelStyle = .rounded
        primary.controlSize = .large
        primary.keyEquivalent = "\r"

        let quit = NSButton(title: spanish ? "Salir" : "Quit", target: self, action: #selector(quitApp))
        quit.bezelStyle = .rounded
        quit.controlSize = .large

        let buttons = NSStackView(views: [quit, primary])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 12

        let content = NSStackView(views: [appIcon, title, body, detail, buttons])
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = 13
        content.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(content)

        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 36),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -36),
            content.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            appIcon.widthAnchor.constraint(equalToConstant: 72),
            appIcon.heightAnchor.constraint(equalToConstant: 72),
            body.widthAnchor.constraint(lessThanOrEqualToConstant: 430),
            detail.widthAnchor.constraint(lessThanOrEqualToConstant: 430),
        ])

        setupWindow = window
        window.center()
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func launchSetupInstaller() {
        guard let package = Bundle.main.url(forResource: "Pomodoro-Setup", withExtension: "pkg"),
              NSWorkspace.shared.open(package) else {
            showSetupError()
            return
        }
        launchingInstaller = true
        NSApp.terminate(nil)
    }

    @objc private func openPythonDownloads() {
        guard let url = URL(string: "https://www.python.org/downloads/macos/") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openPomodoroRelease() {
        guard let url = URL(string: "https://github.com/diegonzn/agent-cli-pomodoro/releases/latest") else { return }
        NSWorkspace.shared.open(url)
    }

    private func showSetupError() {
        let alert = NSAlert()
        let spanish = Locale.preferredLanguages.first?.hasPrefix("es") ?? false
        alert.messageText = spanish ? "No se pudo abrir el instalador" : "The installer could not be opened"
        alert.informativeText = spanish
            ? "Cierra Pomodoro y vuelve a descargar el instalador desde el sitio oficial."
            : "Quit Pomodoro and download the installer again from the official site."
        alert.alertStyle = .warning
        alert.runModal()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = setupWindow, notification.object as? NSWindow === window,
              !launchingInstaller,
              !installationIsReady(home: FileManager.default.homeDirectoryForCurrentUser) else { return }
        NSApp.terminate(nil)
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
                        cycleMode: nil,
                        day: today,
                        breakFinished: nil, finishedFocus: nil
                    )
                }
            }
            return state
        }
        return TimerState(phase: "ready", completed: 0, deadline: nil, paused: nil, mode: 50, cycleMode: nil,
                          day: today, breakFinished: nil, finishedFocus: nil)
    }

    private func loadHistory() -> [String: HistoryEntry] {
        guard let data = try? Data(contentsOf: historyURL),
              let history = try? JSONDecoder().decode([String: HistoryEntry].self, from: data) else {
            return [:]
        }
        return history
    }

    private func focusMix(for entry: HistoryEntry) -> String? {
        guard entry.count > 0,
              let mix = focusModeCounts(count: entry.count, minutes: entry.minutes) else { return nil }
        var parts: [String] = []
        if mix.classic > 0 { parts.append("\(mix.classic)×25m") }
        if mix.extended > 0 { parts.append("\(mix.extended)×50m") }
        return parts.joined(separator: " + ")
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

    private func tomatoImage() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "tomato-menubar", withExtension: "png"),
              let silhouette = NSImage(contentsOf: url) else {
            return nil
        }
        let image = NSImage(size: NSSize(width: 17, height: 17), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            silhouette.draw(in: rect, from: .zero, operation: .sourceOver,
                            fraction: 1, respectFlipped: true, hints: nil)
            context.setBlendMode(.destinationOut)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(1.2)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 4.2, y: 8.2))
            context.addLine(to: CGPoint(x: 7, y: 9.5))
            context.move(to: CGPoint(x: 10, y: 9.5))
            context.addLine(to: CGPoint(x: 12.8, y: 8.2))
            context.move(to: CGPoint(x: 7.1, y: 12.3))
            context.addQuadCurve(to: CGPoint(x: 10.2, y: 11.7), control: CGPoint(x: 8.9, y: 13.1))
            context.strokePath()
            context.endTransparencyLayer()
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func statusIcon(named name: String) -> NSImage? {
        if name == "tomato", let image = tomatoImage() {
            return image
        }
        let fallback = name == "tomato" ? "timer" : name
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        let image = NSImage(systemSymbolName: fallback, accessibilityDescription: "Pomodoro")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func refreshStatus() {
        let now = Date()
        let state = loadState()
        let history = loadHistory()
        let today = todayString(now: now)
        let todayEntry = history[today] ?? HistoryEntry(count: 0, minutes: 0)
        let todayCount = todayEntry.count
        let intervalAlarmActive = FileManager.default.fileExists(atPath: alarmActiveURL.path)
        let snapshot = TimerPanelSnapshot(
            phase: state.phase,
            clock: state.phase == "ready" ? formatClock((state.mode ?? 50) * 60)
                : formatClock(remainingSeconds(for: state, now: now.timeIntervalSince1970)),
            paused: state.paused != nil, mode: state.mode ?? 50, completed: state.completed,
            todayCount: todayCount, todayMinutes: todayEntry.minutes, day: today,
            alarmActive: intervalAlarmActive || FileManager.default.fileExists(atPath: testAlarmActiveURL.path),
            intervalAlarmActive: intervalAlarmActive,
            breakFinished: state.breakFinished == true,
            finishedFocusSeconds: state.finishedFocus?.seconds,
            suggestedBreakMinutes: (state.cycleMode ?? state.mode) == 25 ? 5 : 10
        )
        let previous = timerPanelStore.snapshot
        if previous != snapshot {
            timerPanelStore.snapshot = snapshot
            if previous.todayCount != snapshot.todayCount || previous.day != snapshot.day
                || (previous.finishedFocusSeconds == nil && snapshot.finishedFocusSeconds != nil) {
                activityController?.refreshIfVisible()
            }
        }
        let symbolName: String
        let newTitle: String
        if state.phase == "ready" {
            symbolName = "tomato"
            newTitle = " \(todayCount)"
        } else {
            let seconds = remainingSeconds(for: state, now: now.timeIntervalSince1970)
            if state.paused != nil {
                symbolName = "pause.circle.fill"
            } else {
                symbolName = state.phase == "break" ? "cup.and.saucer.fill" : "tomato"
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

        let todayNoun = todayEntry.count == 1 ? "session" : "sessions"
        menu.addItem(disabledHeader("Today: \(todayEntry.count) \(todayNoun) · \(todayEntry.minutes) min"))
        if let todayMix = focusMix(for: todayEntry) {
            menu.addItem(disabledHeader(todayMix))
        }

        let recentDays = history.keys
            .filter { $0 != today && (history[$0]?.count ?? 0) > 0 }
            .sorted(by: >)
            .prefix(6)
        for day in recentDays {
            if let entry = history[day] {
                let noun = entry.count == 1 ? "session" : "sessions"
                menu.addItem(disabledHeader("\(day)  ·  \(entry.count) \(noun) · \(entry.minutes)m"))
            }
        }
        menu.addItem(.separator())

        menu.addItem(actionItem("Activity dashboard", action: #selector(openActivity)))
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
        menu.addItem(actionItem("Quit", action: #selector(quitApp), key: "q"))
    }

    private func runCommand(_ argument: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: timerCommand)
        if argument.hasPrefix("start-break:") {
            process.arguments = ["start-break", "--minutes", String(argument.dropFirst("start-break:".count))]
        } else {
            process.arguments = [argument]
        }
        var environment = ProcessInfo.processInfo.environment
        environment["POMODORO_STATE_PATH"] = stateURL.path
        process.environment = environment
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
    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showTimerMenu()
        } else if activityController?.isPanelVisible == true {
            activityController?.hidePanel()
        } else {
            openActivity()
        }
    }

    private func showTimerMenu() {
        activityController?.hidePanel(animated: false)
        guard let button = statusItem.button else { return }
        rebuildMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: button)
    }

    @objc private func openActivity() { activityController?.showPanel() }

    @objc private func quitApp() { NSApp.terminate(nil) }
}


@main
struct PomodoroBarApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = PomodoroMenuBar()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
