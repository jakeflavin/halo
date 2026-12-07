import AppKit
import AVFoundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel.shared
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(model.showInDock ? .regular : .accessory)

        let preview = PreviewController.shared
        statusItem = StatusItemController()
        preview.statusItem = statusItem

        // Build the capture session now, stopped, so opening the preview only has to start it (F-02).
        CameraEngine.shared.prepare(cameraID: model.cameraID) {
            CameraEngine.shared.setMirrored(AppModel.shared.mirrored)
            MicCheck.shared.configure()
        }
        Checks.shared.configure()
        CalendarWatcher.shared.configure()
        VideoEffects.setUp()
        CameraHotPlug.start()
        AgentLog.load()
        Task {
            try? await Task.sleep(for: .seconds(5))
            Updater.shared.start()
        }
        AgentServer.shared.setRunning(model.agentsOn)
        // The Control Center control (F-17).
        DistributedNotificationCenter.default().addObserver(forName: ToggleHaloIntent.notification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PreviewController.shared.toggle() }
        }

        #if DEBUG
        DebugHooks.start()
        #endif
        Shortcuts.registerAll()
        watchSleepAndLock()

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: AppModel.Keys.didFirstRun) && CameraEngine.authorization != .authorized {
            FirstRunWindow.show()
        } else if defaults.bool(forKey: "openPanel") {
            // Debug launch argument: `-openPanel YES` opens the preview at launch (TESTING.md).
            preview.open()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Clicking the Dock icon (when shown) opens the preview.
        PreviewController.shared.open()
        return false
    }

    /// Sleep, display sleep and screen lock stop the camera at once (F-02).
    private func watchSleepAndLock() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { PreviewController.shared.stopNow() }
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PreviewController.shared.stopNow() }
        }
    }
}
