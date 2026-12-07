import AppIntents
import Foundation

/// Show or hide the preview (F-17). Shared by the app and the Control Center control.
/// In the app it acts directly. In the control's extension it asks the running app with a distributed
/// notification, so the app is never brought forward. (`allowedExecutionTargets` would do this, but needs macOS 27.)
struct ToggleHaloIntent: AppIntent {
    static let title: LocalizedStringResource = "Show or Hide Halo"
    static let description = IntentDescription("Shows the camera preview from the menu bar, or hides it.")
    static let openAppWhenRun = false

    static let notification = Notification.Name("com.jakeflavin.halo.toggle")

    @MainActor
    func perform() async throws -> some IntentResult {
        #if HALO_APP
        PreviewController.shared.toggle()
        #else
        DistributedNotificationCenter.default().postNotificationName(Self.notification, object: nil, userInfo: nil, deliverImmediately: true)
        #endif
        return .result()
    }
}
