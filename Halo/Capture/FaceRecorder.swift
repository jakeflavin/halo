import AVFoundation
import HaloKit

/// Face clip (F-20): an `AVCaptureMovieFileOutput` added to the running camera session only while recording, so the
/// preview path stays untouched until then. Adds the mic too if the mic check hasn't already. All session work runs
/// on the engine's queue.
nonisolated final class FaceRecorder: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    static let shared = FaceRecorder()

    private let output = AVCaptureMovieFileOutput()
    private var addedMic: AVCaptureDeviceInput?
    private var onStarted: (@MainActor @Sendable () -> Void)?
    private var onFinished: (@MainActor @Sendable (URL?) -> Void)?

    var isRecording: Bool { output.isRecording }

    /// Adds the movie output (and mic) to the session ahead of time, so recording starts at once after the count-in.
    func prepare(micID: String?, mic: Bool = true) {
        let engine = CameraEngine.shared
        engine.queue.async { [self] in addParts(micID: micID, mic: mic) }
    }

    /// Takes the parts back out if a count-in was cancelled.
    func unprepare() {
        CameraEngine.shared.queue.async { [self] in
            guard !output.isRecording else { return }
            removeParts()
        }
    }

    private func addParts(micID: String?, mic: Bool) {
        let session = CameraEngine.shared.session
        let hasMic = session.inputs.contains { ($0 as? AVCaptureDeviceInput)?.device.hasMediaType(.audio) == true }
        let needOutput = !session.outputs.contains(output)
        let needMic = mic && !hasMic && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        guard needOutput || needMic else { return }
        session.beginConfiguration()
        if needOutput, session.canAddOutput(output) { session.addOutput(output) }
        if needMic {
            let device = micID.flatMap(AVCaptureDevice.init(uniqueID:)) ?? AVCaptureDevice.default(for: .audio)
            if let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
                addedMic = input
            }
        }
        session.commitConfiguration()
    }

    private func removeParts() {
        let session = CameraEngine.shared.session
        session.beginConfiguration()
        if session.outputs.contains(output) { session.removeOutput(output) }
        if let addedMic { session.removeInput(addedMic) }
        addedMic = nil
        session.commitConfiguration()
    }

    /// Records to `url` (a .mov). `onFinished` gets the file, or nil when nothing usable was written.
    func start(to url: URL, mirrored: Bool, hevc: Bool, micID: String?, mic: Bool = true,
               onStarted: @escaping @MainActor @Sendable () -> Void,
               onFinished: @escaping @MainActor @Sendable (URL?) -> Void) {
        let engine = CameraEngine.shared
        engine.queue.async { [self] in
            self.onStarted = onStarted
            self.onFinished = onFinished
            let session = engine.session
            addParts(micID: micID, mic: mic)

            guard session.outputs.contains(output), let connection = output.connection(with: .video) else {
                finish(nil)
                return
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored
            }
            let codec: AVVideoCodecType = hevc ? .hevc : .h264
            output.setOutputSettings([AVVideoCodecKey: codec], for: connection)
            output.maxRecordedDuration = CMTime(seconds: Tuning.maxClipSeconds, preferredTimescale: 600)
            try? FileManager.default.removeItem(at: url)
            output.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stop() {
        CameraEngine.shared.queue.async { [self] in
            if output.isRecording { output.stopRecording() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        if let onStarted { Task { @MainActor in onStarted() } }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        // Reaching the length limit reports an error but the file is complete.
        let finished = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool
        let ok = error == nil || finished == true
        CameraEngine.shared.queue.async { [self] in
            finish(ok && FileManager.default.fileExists(atPath: outputFileURL.path) ? outputFileURL : nil)
        }
    }

    /// Takes the recording parts back out of the session. On the engine's queue.
    private func finish(_ url: URL?) {
        removeParts()
        let done = onFinished
        onStarted = nil
        onFinished = nil
        if let done { Task { @MainActor in done(url) } }
    }
}
