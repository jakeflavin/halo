import AppKit
import Sparkle
import os

/// Keeps Halo up to date with Sparkle 2 from the feed on the project's website (Docs/RELEASING.md, F-25).
/// The only network request Halo makes, and only in builds that carry both the feed address and the public key
/// that checks each update's signature. Debug builds never check.
@MainActor
final class Updater: NSObject {
    static let shared = Updater()
    private var controller: SPUStandardUpdaterController?

    /// False in builds that can't update.
    var isAvailable: Bool { controller != nil }

    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Started a few seconds after launch so it never slows the first preview.
    func start() {
        guard controller == nil, Self.canUpdate else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        do {
            try controller.updater.start()
            self.controller = controller
        } catch {
            Logger(subsystem: "com.jakeflavin.halo", category: "debug").error("updates could not start: \(error.localizedDescription)")
        }
    }

    func checkNow() {
        controller?.checkForUpdates(nil)
    }

    private static var canUpdate: Bool {
        #if DEBUG
        return false
        #else
        let info = Bundle.main.infoDictionary ?? [:]
        return !(info["SUFeedURL"] as? String ?? "").isEmpty && !(info["SUPublicEDKey"] as? String ?? "").isEmpty
        #endif
    }
}
