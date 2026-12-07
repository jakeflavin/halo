import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Snapshot (F-13): a full-resolution still, mirrored to match what you see (setting), copied to the clipboard and
/// saved to the capture folder, with a white flash, a soft shutter sound (setting) and a thumbnail for 4 s.
enum Snapshot {
    private static let shutter = NSSound(contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif", byReference: true)
    private static var timerTask: Task<Void, Never>?

    /// Option-click (or ⌥⌘S) starts a 3 s timer first.
    static func take(withTimer: Bool = false) {
        let model = AppModel.shared
        guard model.cameraState == .live else {
            model.showFlash("The camera isn't on.")
            return
        }
        guard withTimer else { capture(); return }
        timerTask?.cancel()
        timerTask = Task {
            for second in stride(from: 3, to: 0, by: -1) {
                model.countdown = second
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { model.countdown = nil; return }
            }
            model.countdown = nil
            capture()
        }
    }

    static func cancelTimer() {
        timerTask?.cancel()
        AppModel.shared.countdown = nil
    }

    /// For an agent (F-24): the same shutter, flash and saved file as pressing Snapshot, but the clipboard is left
    /// alone. Returns the saved picture and where it went.
    static func takeForAgent() async -> (CGImage, URL?)? {
        let model = AppModel.shared
        guard model.cameraState == .live else { return nil }
        model.shutterCount += 1
        if model.shutterSound {
            shutter?.volume = 0.5
            shutter?.stop()
            shutter?.play()
        }
        let raw: CGImage? = if let frozen = model.frozen { frozen } else {
            await withCheckedContinuation { continuation in CameraEngine.shared.capturePhoto { continuation.resume(returning: $0) } }
        }
        guard let raw else { return nil }
        let image = model.snapshotMirrored && model.mirrored ? (raw.flippedHorizontally() ?? raw) : raw
        let url = write(image)
        if let url { showThumbnail(url: url, image: image) }
        return (image, url)
    }

    /// Writes a JPEG to the capture folder; nil if there is no folder or the write fails.
    private static func write(_ image: CGImage) -> URL? {
        guard let folder = CaptureFolder.url else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = CaptureFolder.newFileURL(in: folder, ext: "jpg")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? url : nil
    }

    private static func capture() {
        let model = AppModel.shared
        model.shutterCount += 1
        if model.shutterSound {
            shutter?.volume = 0.5
            shutter?.stop()
            shutter?.play()
        }
        // A frozen picture is what you are looking at: save that.
        if let frozen = model.frozen {
            save(frozen)
            return
        }
        CameraEngine.shared.capturePhoto { image in
            guard let image else {
                AppModel.shared.showFlash("Couldn't take a snapshot.")
                return
            }
            save(image)
        }
    }

    private static func save(_ raw: CGImage) {
        let model = AppModel.shared
        // Compare (F-19) keeps the camera's own view.
        model.snapshot = raw
        let image = model.snapshotMirrored && model.mirrored ? (raw.flippedHorizontally() ?? raw) : raw

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([NSImage(cgImage: image, size: .zero)])

        guard let folder = CaptureFolder.ready() else {
            model.showFlash("Copied. Choose a folder in Settings to save snapshots.", for: 3)
            return
        }
        let url = CaptureFolder.newFileURL(in: folder, ext: "jpg")
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            model.showFlash("Couldn't save to \(CaptureFolder.displayName). Copied instead.", for: 3)
            return
        }
        pasteboard.writeObjects([url as NSURL])
        showThumbnail(url: url, image: image)
    }

    /// The saved still goes to the capture tray (F-13).
    static func showThumbnail(url: URL, image: CGImage) {
        CaptureView.presentStill(url: url, image: image)
    }
}

extension CGImage {
    func scaled(maxSide: CGFloat) -> CGImage? {
        let scale = min(1, maxSide / CGFloat(max(width, height)))
        let w = Int(CGFloat(width) * scale), h = Int(CGFloat(height) * scale)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }
}
