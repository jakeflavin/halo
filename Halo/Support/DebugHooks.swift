#if DEBUG
import AppKit
import HaloKit
import os
import Speech
import SwiftUI

/// Debug builds only: commands posted as a distributed notification, so recording, the capture tray and every surface can be
/// exercised from a script without clicking (TESTING.md). Never compiled into Release.
enum DebugHooks {
    static let name = Notification.Name("com.jakeflavin.halo.debug")
    private static let log = Logger(subsystem: "com.jakeflavin.halo", category: "debug")

    static func start() {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { run(command) }
        }
    }

    /// Draws every visible Halo window (its real views) into `<prefix>-<n>.png`, for layout review.
    private static func snapWindows(prefix: String) {
        for (index, window) in NSApp.windows.enumerated() where window.isVisible {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let name = "\(prefix)-\(index)-\(type(of: window)).png"
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: name))
            log.info("winsnap \(name, privacy: .public) \(NSStringFromRect(window.frame), privacy: .public)")
        }
    }

    /// Renders the controls of the surface showing now over a grey stand-in for the video, into a PNG at 2×.
    /// A layout check only: glass draws flatter than on screen.
    private static func snap(to path: String) {
        guard let surface = AppModel.shared.surface, let window = PreviewController.shared.activeWindow else { return }
        let size = window.frame.size
        let video = size.height - AppModel.shared.drawerHeight(on: surface)
        let view = ZStack(alignment: .top) {
            Color(white: 0.92)
            Color(white: 0.35).frame(height: video)
            PreviewOverlay(surface: surface, regions: OverlayRegions())
        }
        .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func run(_ command: String) {
        let model = AppModel.shared
        log.info("mic=\(MicCheck.authorization.rawValue) speech=\(SFSpeechRecognizer.authorizationStatus().rawValue) screen=\(ScreenRecorder.hasPermission)")
        log.info("command \(command, privacy: .public)")
        let tray = CaptureTray.shared
        switch command {
        case "open": PreviewController.shared.open(.panel)
        case "showcontrols": model.controlsVisible = true
        case "bigger": PreviewController.shared.resizeStep(bigger: true)
        case "smaller": PreviewController.shared.resizeStep(bigger: false)
        case let c where c.hasPrefix("width:"):
            if let w = Double(c.dropFirst(6)) { PreviewController.shared.panelResized(toWidth: w); PreviewController.shared.panel.relayout() }
        case "close": PreviewController.shared.close()
        case "clip": Recorder.toggleFaceClip(askForMic: false)
        case "stop": Recorder.stop()
        case "allow": AgentBridge.answer(allow: true)
        case "deny": AgentBridge.answer(allow: false)
        case "screenchoices": Recorder.showScreenChoices()
        case "play": if let id = tray.latestRecordingID { CaptureView.togglePlay(id) }
        case "trim": if let id = tray.latestRecordingID { CaptureView.trim(id) }
        case "text": if let id = tray.latestRecordingID { CaptureView.toggleTranscript(id) }
        case "gif": if let id = tray.latestRecordingID { CaptureView.makeGIF(id) }
        case "ai": if let id = tray.latestRecordingID { CaptureView.copyForAI(id) }
        case "aisave": if let id = tray.latestRecordingID { CaptureView.copyForAI(id, save: true) }
        case "copy": if let id = tray.items.last?.id { CaptureView.copy(id) }
        case "trash": if let id = tray.items.last?.id { CaptureView.moveToTrash(id) }
        case "closecard": if let id = tray.items.last?.id { CaptureView.close(id) }
        case "snapshot": Snapshot.take()
        case "record": PreviewController.shared.toggleDrawer(.record)
        case "firstrun": FirstRunWindow.show()
        case "popout": PreviewController.shared.popOut()
        case "circle": PreviewController.shared.setMirrorShape(.circle)
        case "rect": PreviewController.shared.setMirrorShape(.rectangle)
        case let c where c.hasPrefix("drawer:"):
            let drawers: [String: AppModel.Drawer] = ["zoom": .zoom, "ring": .ring, "compare": .compare, "meeting": .meeting, "record": .record]
            if let d = drawers[String(c.dropFirst(7))] { PreviewController.shared.openDrawer(d) }
        case let c where c.hasPrefix("kind:"):
            let kinds: [String: AppModel.RecordKind] = ["face": .face, "screen": .screen, "window": .window]
            if let k = kinds[String(c.dropFirst(5))] { model.recordKind = k }
        case let c where c.hasPrefix("settings:"):
            SettingsWindow.show(SettingsWindow.Section(rawValue: Int(c.dropFirst(9)) ?? 0))
        case let c where c.hasPrefix("winsnap:"):
            snapWindows(prefix: String(c.dropFirst(8)))
        case "regions": log.info("regions \(PreviewController.shared.activeHost?.debugRegions ?? "-", privacy: .public)")
        case let c where c.hasPrefix("ring:"):
            let view = RingView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
            view.band = model.ringWidth.points(screenShortSide: 900)
            let rgb = RingLightColor.rgb(warmth: model.ringWarmth)
            view.color = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
            let backdrop = NSView(frame: view.frame)
            backdrop.wantsLayer = true
            backdrop.layer?.backgroundColor = NSColor(white: 0.2, alpha: 1).cgColor
            backdrop.addSubview(view)
            if let rep = backdrop.bitmapImageRepForCachingDisplay(in: backdrop.bounds) {
                backdrop.cacheDisplay(in: backdrop.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: String(c.dropFirst(5))))
            }
        case let c where c.hasPrefix("tray:"):
            tray.render(to: String(c.dropFirst(5)))
        case let c where c.hasPrefix("snap:"):
            snap(to: String(c.dropFirst(5)))
        case let c where c.hasPrefix("trimto:"):
            let parts = c.dropFirst(7).split(separator: "-").compactMap { Double($0) }
            if parts.count == 2, let id = tray.latestRecordingID { CaptureView.trimEnded(id, start: parts[0], end: parts[1]) }
        default: break
        }
        let capture = tray.items.last { $0.kind == .recording }
        log.info("""
            state surface=\(String(describing: model.surface), privacy: .public) drawer=\(String(describing: model.drawer), privacy: .public) \
            recording=\(model.recording != nil) camera=\(String(describing: model.cameraState), privacy: .public) \
            capture=\(capture?.url.lastPathComponent ?? "-", privacy: .public) duration=\(capture?.duration ?? 0) \
            working=\(capture?.working ?? "-", privacy: .public) transcribing=\(capture?.transcribing ?? false) \
            transcript=\(capture?.transcript?.lines.count ?? -1) flash=\(model.flash ?? "-", privacy: .public) \
            tray=\(tray.items.count) frame=\(NSStringFromRect(tray.panelFrame), privacy: .public) note=\(tray.items.last?.note ?? "-", privacy: .public)
            """)
    }
}
#endif
