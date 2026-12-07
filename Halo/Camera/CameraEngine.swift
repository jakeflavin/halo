import AVFoundation
import CoreImage
import HaloKit

/// Owns the one capture session (ARCHITECTURE.md, fast path). Built at launch and kept stopped; opening the preview
/// only starts it. Every session call runs on `queue`, never on the main thread (STANDARDS.md).
nonisolated final class CameraEngine: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = CameraEngine()

    let session = AVCaptureSession()
    /// The single preview layer, moved between the panel and the mirror window, never rebuilt.
    let previewLayer: AVCaptureVideoPreviewLayer
    let queue = DispatchQueue(label: "com.jakeflavin.halo.camera", qos: .userInteractive)
    private let analysisQueue = DispatchQueue(label: "com.jakeflavin.halo.analysis", qos: .utility)
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    private let checkOutput = AVCaptureVideoDataOutput()
    let photoOutput = AVCapturePhotoOutput()
    private(set) var input: AVCaptureDeviceInput?

    // Touched only on analysisQueue.
    private var lastCheck: CMTime = .invalid
    private var pendingOpen: Speed.OpenMeasure?
    private let pendingOpenLock = NSLock()

    /// Called on the main actor when a new open sees its first frame.
    var onFirstFrame: (@MainActor @Sendable () -> Void)?
    /// A small frame (160×90 BGRA) for checks, at most `Tuning.checksPerSecond` times a second, on the analysis queue.
    var onCheckFrame: (@Sendable (CVPixelBuffer) -> Void)?
    /// A small blurred still of the last frame, taken when the preview closes, for the placeholder shown while the
    /// camera starts next time.
    /// Kept in memory only, never written to disk (PRIVACY.md).
    var onThumbnail: (@MainActor @Sendable (CGImage) -> Void)?

    override init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        super.init()
    }

    static var authorization: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    /// Every camera this Mac can use now: built-in, Continuity Camera, USB and other external cameras (F-11).
    static func availableCameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
            mediaType: .video, position: .unspecified
        ).devices
    }

    static func preferredCamera(uniqueID: String?) -> AVCaptureDevice? {
        let all = availableCameras()
        if let id = uniqueID, let match = all.first(where: { $0.uniqueID == id }) { return match }
        return all.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? AVCaptureDevice.default(for: .video) ?? all.first
    }

    // MARK: Setup

    /// Builds the session without starting it. Safe to call again (it only adds what is missing).
    func prepare(cameraID: String?, completion: (@MainActor @Sendable () -> Void)? = nil) {
        queue.async { [self] in
            guard Self.authorization == .authorized else {
                if let completion { Task { @MainActor in completion() } }
                return
            }
            session.beginConfiguration()
            if input == nil, let device = Self.preferredCamera(uniqueID: cameraID),
               let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) {
                session.addInput(newInput)
                input = newInput
            }
            if !session.outputs.contains(checkOutput) {
                checkOutput.alwaysDiscardsLateVideoFrames = true
                checkOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: Int(Tuning.checkFrameSize.width),
                    kCVPixelBufferHeightKey as String: Int(Tuning.checkFrameSize.height),
                ]
                checkOutput.setSampleBufferDelegate(self, queue: analysisQueue)
                if session.canAddOutput(checkOutput) { session.addOutput(checkOutput) }
            }
            if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
            }
            session.commitConfiguration()
            if let completion { Task { @MainActor in completion() } }
        }
    }

    /// Swaps the camera inside one configuration block, so the session keeps running (F-11).
    func switchCamera(to uniqueID: String) {
        queue.async { [self] in
            guard let device = AVCaptureDevice(uniqueID: uniqueID), device.uniqueID != input?.device.uniqueID,
                  let newInput = try? AVCaptureDeviceInput(device: device) else { return }
            session.beginConfiguration()
            let old = input
            if let old { session.removeInput(old) }
            if session.canAddInput(newInput) {
                session.addInput(newInput)
                input = newInput
            } else if let old, session.canAddInput(old) {
                session.addInput(old)
            }
            session.commitConfiguration()
            Task { @MainActor in self.setMirrored(AppModel.shared.mirrored) }
        }
    }

    // MARK: Run

    /// Starts the camera (or, when warm, just waits for the next frame to report). Never blocks the caller.
    func start(measure: Speed.OpenMeasure) {
        pendingOpenLock.withLock { pendingOpen = measure }
        queue.async { [self] in
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        pendingOpenLock.withLock { pendingOpen = nil }
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    var isRunning: Bool { session.isRunning }

    /// Mirroring is a property of the preview layer's connection, so it costs nothing (F-07).
    @MainActor func setMirrored(_ mirrored: Bool) {
        guard let connection = previewLayer.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = mirrored
    }

    // MARK: Check output on demand

    private let checkLock = NSLock()
    private var checksWanted = false
    private var thumbnailWanted = false

    /// The small check output costs CPU at the camera's full frame rate, so it only runs while checks are on,
    /// or for one frame to refresh the placeholder when the preview closes (F-02, F-15).
    func setChecksWanted(_ wanted: Bool) {
        checkLock.withLock { checksWanted = wanted }
        updateCheckConnection()
    }

    /// Takes one blurred still for next time's placeholder.
    func refreshPlaceholder() {
        checkLock.withLock { thumbnailWanted = true }
        updateCheckConnection()
    }

    private func updateCheckConnection() {
        let enable = checkLock.withLock { checksWanted || thumbnailWanted }
        queue.async { [self] in
            checkOutput.connection(with: .video)?.isEnabled = enable
        }
    }

    // MARK: Stills and sharp format

    private var photoCatchers: [Int64: PhotoCatcher] = [:]
    private let photoLock = NSLock()
    private var sharp = false

    /// A full-resolution still from the running camera, as the camera sees it (not mirrored). Used by freeze (F-18),
    /// snapshot (F-13) and compare (F-19). The completion runs on the main actor; nil when there is no frame.
    func capturePhoto(_ completion: @escaping @MainActor @Sendable (CGImage?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, photoOutput.connection(with: .video)?.isActive == true else {
                Task { @MainActor in completion(nil) }
                return
            }
            let settings = AVCapturePhotoSettings()
            let id = settings.uniqueID
            let catcher = PhotoCatcher { [weak self] image in
                self?.photoLock.withLock { _ = self?.photoCatchers.removeValue(forKey: id) }
                Task { @MainActor in completion(image) }
            }
            photoLock.withLock { photoCatchers[id] = catcher }
            photoOutput.capturePhoto(with: settings, delegate: catcher)
        }
    }

    /// Past `Tuning.sharpFormatZoom` the camera switches to its largest format so close-ups stay sharp (F-05).
    /// Done inside one configuration block, so the session keeps running.
    func setSharp(_ wantSharp: Bool) {
        queue.async { [self] in
            guard wantSharp != sharp, let device = input?.device else { return }
            sharp = wantSharp
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            if wantSharp {
                let pixels: (AVCaptureDevice.Format) -> Int32 = {
                    let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                    return d.width * d.height
                }
                guard let best = device.formats.max(by: { pixels($0) < pixels($1) }), best != device.activeFormat,
                      (try? device.lockForConfiguration()) != nil else { return }
                device.activeFormat = best
                device.unlockForConfiguration()
            } else if session.canSetSessionPreset(.high) {
                session.sessionPreset = .high
            }
        }
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        if let measure = pendingOpenLock.withLock({ () -> Speed.OpenMeasure? in
            defer { pendingOpen = nil }
            return pendingOpen
        }) {
            measure.firstFrame()
            if let onFirstFrame { Task { @MainActor in onFirstFrame() } }
        }

        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let (wantChecks, wantThumbnail) = checkLock.withLock { (checksWanted, thumbnailWanted) }

        if wantChecks, !lastCheck.isValid || (time - lastCheck).seconds >= 1 / Tuning.checksPerSecond {
            lastCheck = time
            onCheckFrame?(pixels)
        }
        if wantThumbnail {
            checkLock.withLock { thumbnailWanted = false }
            let frame = CIImage(cvPixelBuffer: pixels)
            let blurred = frame.clampedToExtent().applyingGaussianBlur(sigma: 2.5).cropped(to: frame.extent)
            if let onThumbnail, let image = ciContext.createCGImage(blurred, from: frame.extent) {
                Task { @MainActor in onThumbnail(image) }
            }
            if !wantChecks { updateCheckConnection() }
        }
    }
}

/// Receives one photo. Kept alive by the engine until it finishes.
nonisolated private final class PhotoCatcher: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let done: @Sendable (CGImage?) -> Void

    init(done: @escaping @Sendable (CGImage?) -> Void) {
        self.done = done
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        done(error == nil ? photo.cgImageRepresentation() : nil)
    }
}
