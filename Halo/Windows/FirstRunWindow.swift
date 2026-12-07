import AppKit
import AVFoundation
import SwiftUI

/// First run (F-14): one small window, one sentence, Continue asks for camera access and opens the preview under
/// the menu bar icon.
enum FirstRunWindow {
    private static var window: NSWindow?

    static func show() {
        let hosting = NSHostingController(rootView: FirstRunView(onContinue: finish))
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.title = ""
        newWindow.styleMask = [.titled, .closable, .fullSizeContentView]
        newWindow.standardWindowButton(.miniaturizeButton)?.isHidden = true
        newWindow.standardWindowButton(.zoomButton)?.isHidden = true
        newWindow.titlebarAppearsTransparent = true
        newWindow.isReleasedWhenClosed = false
        newWindow.setContentSize(hosting.view.fittingSize)
        newWindow.center()
        window = newWindow
        NSApp.activate()
        newWindow.makeKeyAndOrderFront(nil)
    }

    private static func finish() {
        UserDefaults.standard.set(true, forKey: AppModel.Keys.didFirstRun)
        AVCaptureDevice.requestAccess(for: .video) { _ in
            Task { @MainActor in
                window?.close()
                window = nil
                CameraEngine.shared.prepare(cameraID: AppModel.shared.cameraID) {
                    CameraEngine.shared.setMirrored(AppModel.shared.mirrored)
                    PreviewController.shared.open()
                }
            }
        }
    }
}

private struct FirstRunView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Halo")
                .font(.title.weight(.semibold))
            Text("Check your camera before a meeting, or use it as a mirror. Video stays on this Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Open it any time from the ring in the menu bar\nor with \(AppModel.shared.shortcutText).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Continue", action: onContinue)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .padding(.top, 6)
        }
        .padding(.horizontal, 36)
        .padding(.top, 14)
        .padding(.bottom, 28)
        .frame(width: 360)
    }
}
