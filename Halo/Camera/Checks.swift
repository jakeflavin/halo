import AVFoundation
import CoreVideo
import HaloKit
import Vision

/// Framing and light checks (F-08, F-09). Runs on the engine's analysis queue on the small check frame, at most
/// `Tuning.checksPerSecond` times a second; the debounced results go to the model on the main actor.
nonisolated final class Checks: @unchecked Sendable {
    static let shared = Checks()

    /// Read by the analysis queue; written on the main actor when settings change.
    private let lock = NSLock()
    private var wantFaces = false
    private var wantLight = false

    private let faceRequest = VNDetectFaceRectanglesRequest()

    @MainActor func configure() {
        let model = AppModel.shared
        let faces = model.guidesOn && model.framingHints
        let light = model.lightCheck
        lock.withLock {
            wantFaces = faces || light
            wantLight = light
        }
        CameraEngine.shared.setChecksWanted(faces || light)
        if !faces { model.framingHint = nil }
        if !light { model.lightHint = nil }
    }

    /// One reading for an agent (F-24), whatever the settings: framing, light and whether a face was found.
    struct Sample: Sendable {
        var framing: FramingHint?
        var light: LightHint?
        var faceFound: Bool
    }

    private var oneShot: (@Sendable (Sample) -> Void)?

    @MainActor func sampleOnce() async -> Sample {
        let sample = await withCheckedContinuation { (continuation: CheckedContinuation<Sample, Never>) in
            lock.withLock { oneShot = { continuation.resume(returning: $0) } }
            CameraEngine.shared.setChecksWanted(true)
        }
        configure()
        return sample
    }

    func process(_ pixels: CVPixelBuffer) {
        let (wantedFaces, wantedLight, shot) = lock.withLock { () -> (Bool, Bool, (@Sendable (Sample) -> Void)?) in
            defer { oneShot = nil }
            return (wantFaces, wantLight, oneShot)
        }
        let faces = wantedFaces || shot != nil
        let light = wantedLight || shot != nil
        guard faces || light else { return }

        var face: CGRect?
        if faces {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels, options: [:])
            if (try? handler.perform([faceRequest])) != nil {
                face = faceRequest.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width })?.boundingBox
            }
        }
        let sample = light ? Self.measure(pixels, face: face) : nil
        let framing = Framing.hint(face: face)
        let lightHint = sample.flatMap(Light.hint)
        if let shot {
            shot(Sample(framing: framing, light: lightHint, faceFound: face != nil))
            if !wantedFaces && !wantedLight { return }
        }
        Task { @MainActor in CheckResults.shared.update(framing: framing, light: lightHint) }
    }

    /// Average brightness of the face, the background, and the face's two halves, straight from the BGRA bytes.
    static func measure(_ pixels: CVPixelBuffer, face: CGRect?) -> LightSample {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return LightSample(face: nil, background: 0.5) }
        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        let bytes = base.assumingMemoryBound(to: UInt8.self)

        // Vision's rectangle has its origin at the bottom left; rows in the buffer run top down.
        let faceRect = face.map { f in
            CGRect(x: f.minX * CGFloat(width), y: (1 - f.maxY) * CGFloat(height), width: f.width * CGFloat(width), height: f.height * CGFloat(height))
        }
        // Hair and shoulders are not background: leave a margin round the face.
        let keepOut = faceRect?.insetBy(dx: -(faceRect!.width * 0.4), dy: -(faceRect!.height * 0.4))

        var faceSum = 0.0, faceCount = 0, leftSum = 0.0, leftCount = 0, rightSum = 0.0, rightCount = 0
        var backSum = 0.0, backCount = 0
        for y in stride(from: 0, to: height, by: 2) {
            let row = bytes + y * rowBytes
            for x in stride(from: 0, to: width, by: 2) {
                let p = row + x * 4
                let luma = Light.luma(blue: p[0], green: p[1], red: p[2])
                let point = CGPoint(x: x, y: y)
                if let faceRect, faceRect.contains(point) {
                    faceSum += luma
                    faceCount += 1
                    if CGFloat(x) < faceRect.midX { leftSum += luma; leftCount += 1 } else { rightSum += luma; rightCount += 1 }
                } else if keepOut?.contains(point) != true {
                    backSum += luma
                    backCount += 1
                }
            }
        }
        func average(_ sum: Double, _ count: Int) -> Double? { count > 8 ? sum / Double(count) : nil }
        return LightSample(
            face: average(faceSum, faceCount),
            background: average(backSum, backCount) ?? average(faceSum, faceCount) ?? 0.5,
            faceLeft: average(leftSum, leftCount),
            faceRight: average(rightSum, rightCount)
        )
    }
}

/// Debounces check results on the main actor and hands them to the model.
final class CheckResults {
    static let shared = CheckResults()
    private var framing = HintDebouncer<FramingHint>()
    private var light = HintDebouncer<LightHint>()

    func update(framing newFraming: FramingHint?, light newLight: LightHint?) {
        let model = AppModel.shared
        guard model.cameraState == .live, !model.isFrozen else { return }
        let now = Date()
        let shownFraming = framing.feed(newFraming, at: now)
        let shownLight = light.feed(newLight, at: now)
        if model.framingHint != shownFraming { model.framingHint = shownFraming }
        if model.lightHint != shownLight { model.lightHint = shownLight }
    }

    func reset() {
        framing = HintDebouncer()
        light = HintDebouncer()
        AppModel.shared.framingHint = nil
        AppModel.shared.lightHint = nil
    }
}
