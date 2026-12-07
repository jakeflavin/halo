import AppKit
import AVFoundation
import ScreenCaptureKit

/// Screen and face bubble (F-21): ScreenCaptureKit records the display, or one window's area, straight to an .mp4
/// with the mic and, if chosen, system sound. The bubble is the mirror window, made visible to capture while recording.
final class ScreenRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    static let shared = ScreenRecorder()

    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var url: URL?
    private var onStarted: (() -> Void)?
    private var onFinished: ((URL?, String?) -> Void)?

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows macOS's own Screen Recording request (the person answers it in System Settings).
    static func requestPermission() {
        CGRequestScreenCaptureAccess()
    }

    struct Options {
        var window: CGWindowID?
        var bubble: CGWindowID?
        var mic: Bool
        var micID: String?
        var systemAudio: Bool
        var clicks: Bool
        var hevc: Bool
    }

    /// Starts recording to `url`. Records the display under the pointer, or only the chosen window's area.
    func start(to url: URL, options: Options, onStarted: @escaping () -> Void, onFinished: @escaping (URL?, String?) -> Void) async {
        self.url = url
        self.onStarted = onStarted
        self.onFinished = onFinished
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            let screenNumber = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            var display = content.displays.first { $0.displayID == screenNumber } ?? content.displays.first
            let config = SCStreamConfiguration()
            let filter: SCContentFilter

            if let windowID = options.window, let window = content.windows.first(where: { $0.windowID == windowID }) {
                // One window: the display, cropped to the window, showing only that window and the bubble.
                display = content.displays.first { $0.frame.intersects(window.frame) } ?? display
                guard let display else { throw RecordError.noDisplay }
                var shown = [window]
                if let bubble = options.bubble, let bubbleWindow = content.windows.first(where: { $0.windowID == bubble }) {
                    shown.append(bubbleWindow)
                }
                filter = SCContentFilter(display: display, including: shown)
                config.sourceRect = window.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
                let scale = CGFloat(filter.pointPixelScale)
                config.width = Int((window.frame.width * scale).rounded())
                config.height = Int((window.frame.height * scale).rounded())
            } else {
                guard let display else { throw RecordError.noDisplay }
                // Halo's own windows are left out, except the bubble.
                let mine = content.windows.filter {
                    $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier && $0.windowID != options.bubble
                }
                filter = SCContentFilter(display: display, excludingWindows: mine)
                let scale = CGFloat(filter.pointPixelScale)
                config.width = Int((CGFloat(display.width) * scale).rounded())
                config.height = Int((CGFloat(display.height) * scale).rounded())
            }

            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.showsCursor = true
            config.showMouseClicks = options.clicks
            config.capturesAudio = options.systemAudio
            config.excludesCurrentProcessAudio = true
            config.captureMicrophone = options.mic
            if options.mic, let micID = options.micID { config.microphoneCaptureDeviceID = micID }

            let recording = SCRecordingOutputConfiguration()
            recording.outputURL = url
            recording.outputFileType = .mp4
            recording.videoCodecType = options.hevc ? .hevc : .h264
            let output = SCRecordingOutput(configuration: recording, delegate: self)
            let stream = SCStream(filter: filter, configuration: config, delegate: self)
            try stream.addRecordingOutput(output)
            self.output = output
            self.stream = stream
            try await stream.startCapture()
        } catch {
            finish(nil, error is RecordError ? "Couldn't find a screen to record." : "Couldn't start recording the screen.")
        }
    }

    func stop() {
        guard let stream else { return }
        Task { try? await stream.stopCapture() }
    }

    var isRecording: Bool { stream != nil }

    private enum RecordError: Error { case noDisplay }

    private func finish(_ url: URL?, _ problem: String?) {
        let done = onFinished
        stream = nil
        output = nil
        onStarted = nil
        onFinished = nil
        done?(url, problem)
    }

    // MARK: Delegates (called off the main thread)

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.onStarted?() }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.finish(self.url, nil) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in
            let url = self.url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            self.finish(url, url == nil ? "The screen recording stopped with an error." : nil)
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream != nil else { return }
            let url = self.url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            self.finish(url, url == nil ? "The screen recording stopped." : nil)
        }
    }
}
