// Copyright (C) 2026 Diego Nunez Necochea (diegon)
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Combine
import Darwin
import Foundation
import SwiftUI
import QuartzCore

private final class ActivityPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class ActivityPanelController {
    private let timerCommand: String
    private let stateURL: URL
    private let timerStore: TimerPanelStore
    private let onCommand: (String) -> Void
    private let activityStore = ActivityStore()
    private var activityWindow: NSWindow?
    private var activityPanel: NSPanel?
    private var closingActivityPanel = false
    private var loadingActivity = false
    private var panelLock: Int32 = -1

    init(timerCommand: String, stateURL: URL, timerStore: TimerPanelStore,
         onCommand: @escaping (String) -> Void) {
        self.timerCommand = timerCommand
        self.stateURL = stateURL
        self.timerStore = timerStore
        self.onCommand = onCommand
    }

    var isPanelVisible: Bool { activityPanel?.isVisible == true }

    deinit {
        releasePanelLock()
    }

    private func acquirePanelLock() {
        guard panelLock == -1 else { return }
        let path = stateURL.deletingPathExtension().appendingPathExtension("panel-lock").path
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { return }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            panelLock = descriptor
        } else {
            close(descriptor)
        }
    }

    private func releasePanelLock() {
        guard panelLock >= 0 else { return }
        close(panelLock)
        panelLock = -1
    }

    func refreshIfVisible() {
        if isPanelVisible || activityWindow?.isVisible == true {
            refreshActivityReport()
        }
    }

    private func activeScreen() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) } ?? NSScreen.main
    }

    func showPanel() {
        let visible = activeScreen()?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 900)
        let size = NSSize(width: 440, height: min(780, visible.height - 24))
        let frame = NSRect(x: visible.maxX - size.width - 12, y: visible.maxY - size.height - 10,
                           width: size.width, height: size.height)
        let panel: NSPanel
        if let existing = activityPanel {
            panel = existing
        } else {
            panel = ActivityPanel(contentRect: frame,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.title = "Agent CLI Pomodoro — Activity"
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.isReleasedWhenClosed = false
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            activityPanel = panel
            setActivityContent(ActivitySurface(store: activityStore, timerStore: timerStore,
                isVisible: { [weak self] in
                    self?.isPanelVisible == true && self?.closingActivityPanel == false
                },
                onExpand: { [weak self] in self?.openDesktopActivity() },
                onClose: { [weak self] in self?.hidePanel() },
                onCommand: onCommand,
                onRetry: { [weak self] in self?.refreshActivityReport() }), in: panel)
        }
        if activityStore.report == nil {
            activityStore.report = try? JSONDecoder().decode(ActivityReport.self, from: Data(contentsOf: activityReportURL))
        }
        let wasVisible = panel.isVisible && !closingActivityPanel
        closingActivityPanel = false
        panel.setFrame(frame, display: false)
        if !wasVisible {
            panel.alphaValue = 0
            panel.setFrame(frame.offsetBy(dx: 0, dy: 6), display: false)
            panel.orderFrontRegardless()
            panel.makeKey()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(frame, display: true)
            }
        }
        acquirePanelLock()
        refreshActivityReport()
    }

    func hidePanel(animated: Bool = true) {
        releasePanelLock()
        guard let panel = activityPanel, panel.isVisible else { return }
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            closingActivityPanel = false
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        guard !closingActivityPanel else { return }
        closingActivityPanel = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.closingActivityPanel else { return }
            panel.orderOut(nil)
            panel.alphaValue = 1
            self.closingActivityPanel = false
        })
    }

    private func openDesktopActivity() {
        hidePanel(animated: false)
        let window: NSWindow
        if let existing = activityWindow {
            window = existing
        } else {
            let visible = activeScreen()?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 900)
            let size = NSSize(width: min(1120, visible.width - 40), height: min(790, visible.height - 40))
            window = NSWindow(contentRect: NSRect(x: visible.midX - size.width / 2,
                                                  y: visible.midY - size.height / 2,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
            window.title = "Agent CLI Pomodoro — Activity"
            window.isReleasedWhenClosed = false
            activityWindow = window
            setActivityContent(ActivitySurface(store: activityStore, timerStore: timerStore,
                                               isVisible: { [weak window] in
                                                   window?.isVisible == true && window?.isMiniaturized == false
                                               }, onExpand: nil,
                                               onClose: nil, onCommand: onCommand,
                                               onRetry: { [weak self] in self?.refreshActivityReport() }), in: window)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refreshActivityReport()
    }

    private var activityReportURL: URL {
        stateURL.deletingLastPathComponent().appendingPathComponent("activity-report.json")
    }

    private func refreshActivityReport() {
        guard !loadingActivity else { return }
        loadingActivity = true
        activityStore.failed = false
        let process = Process()
        process.executableURL = URL(fileURLWithPath: timerCommand)
        process.arguments = ["activity", "--no-open"]
        var environment = ProcessInfo.processInfo.environment
        environment["POMODORO_STATE_PATH"] = stateURL.path
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let reportURL = activityReportURL
        process.terminationHandler = { [weak self] result in
            let report = result.terminationStatus == 0
                ? (try? JSONDecoder().decode(ActivityReport.self, from: Data(contentsOf: reportURL))) : nil
            DispatchQueue.main.async {
                self?.loadingActivity = false
                if let report {
                    self?.activityStore.report = report
                } else {
                    self?.activityStore.failed = true
                }
            }
        }
        do { try process.run() } catch {
            loadingActivity = false
            activityStore.failed = true
        }
    }

    private func setActivityContent<Content: View>(_ content: Content, in window: NSWindow) {
        // Host SwiftUI inside an AppKit container so its intrinsic content
        // size cannot replace the user's window dimensions.
        let frame = window.frame
        let container = NSView(frame: NSRect(origin: .zero, size: window.contentRect(forFrameRect: frame).size))
        if window is ActivityPanel {
            container.wantsLayer = true
            container.layer?.cornerRadius = 14
            container.layer?.masksToBounds = true
            container.layer?.borderColor = NSColor.separatorColor.cgColor
            container.layer?.borderWidth = 0.5
        }
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        window.contentViewController = nil
        window.contentView = container
        window.contentMinSize = NSSize(width: 380, height: 490)
        window.setFrame(frame, display: true)
    }

}

private final class ActivityStore: ObservableObject {
    @Published var report: ActivityReport?
    @Published var failed = false
}

private struct ActivitySurface: View {
    private enum TimerScene {
        case activity, resting, returnToFocus, focusFinished

        init(_ snapshot: TimerPanelSnapshot) {
            if snapshot.phase == "break" {
                self = .resting
            } else if snapshot.phase == "ready" && snapshot.finishedFocusSeconds != nil {
                self = .focusFinished
            } else if snapshot.phase == "ready" && (snapshot.breakFinished || snapshot.intervalAlarmActive) {
                self = .returnToFocus
            } else {
                self = .activity
            }
        }
    }

    @ObservedObject var store: ActivityStore
    @State private var scene = TimerScene.activity
    @State private var showActivity = false
    @State private var previousPhase: String?
    @State private var breakEntrance: Date?
    let timerStore: TimerPanelStore
    let isVisible: () -> Bool
    let onExpand: (() -> Void)?
    let onClose: (() -> Void)?
    let onCommand: (String) -> Void
    let onRetry: () -> Void

    var body: some View {
        let showDashboard = scene == .activity || (scene == .returnToFocus && showActivity)
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    FocusTomatoMark()
                        .scaleEffect(0.42)
                        .frame(width: 34, height: 32)
                        .accessibilityHidden(true)
                    Text("Agent CLI Pomodoro").font(.headline)
                    Spacer(minLength: 4)
                    if let onExpand {
                        Button(action: onExpand) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                        }.buttonStyle(.borderless).help("Open desktop dashboard")
                            .accessibilityLabel("Open desktop dashboard")
                    }
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark").font(.caption.weight(.semibold))
                        }.buttonStyle(.borderless).help("Close activity")
                            .accessibilityLabel("Close activity")
                    }
                }
                if showDashboard {
                    TimerPanelControls(store: timerStore, onCommand: onCommand)
                }
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 10)
            .frame(maxWidth: 1260)
            Divider()
            ZStack {
                activityContent
                    .opacity(showDashboard ? 1 : 0)
                    .accessibilityHidden(!showDashboard)
                    .allowsHitTesting(showDashboard)
                if scene == .resting {
                    BreakPanelControls(store: timerStore, entrance: breakEntrance, onCommand: onCommand)
                } else if scene == .focusFinished {
                    FocusFinishedControls(store: timerStore, onCommand: onCommand) {
                        onCommand("dismiss-finish")
                        onClose?()
                    }
                } else if scene == .returnToFocus && !showActivity {
                    FocusReturnControls(store: timerStore, onCommand: onCommand) {
                        showActivity = true
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(timerStore.$snapshot.removeDuplicates(by: { previous, next in
            previous.phase == next.phase && TimerScene(previous) == TimerScene(next)
        })) { snapshot in
            let nextScene = TimerScene(snapshot)
            breakEntrance = previousPhase == "focus" && nextScene == .resting && isVisible() ? Date() : nil
            previousPhase = snapshot.phase
            scene = nextScene
            showActivity = false
        }
    }

    @ViewBuilder private var activityContent: some View {
        if let report = store.report {
            ActivityDashboard(report: report, refreshFailed: store.failed)
        } else if store.failed {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text("Unable to load activity").font(.headline)
                Button("Try again", action: onRetry)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Loading activity…").foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
