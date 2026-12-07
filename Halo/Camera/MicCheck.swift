import AVFoundation
import CoreAudio
import HaloKit

/// Mic check (F-16): a level meter and two hints. Audio is measured on its own queue and never stored. The mic is
/// part of the camera session, so it stops with the camera, and it is only added once the check is on.
nonisolated final class MicCheck: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let shared = MicCheck()

    private let output = AVCaptureAudioDataOutput()
    private var input: AVCaptureDeviceInput?
    private let audioQueue = DispatchQueue(label: "com.jakeflavin.halo.mic", qos: .utility)
    private var lastPost = Date.distantPast
    private var peak: Float = -160
    private var silence = MicSilence()

    static var authorization: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func availableMics() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    /// Adds or removes the mic from the camera session to match the setting. Runs on the engine's queue.
    @MainActor func configure() {
        let model = AppModel.shared
        let want = model.micCheck && Self.authorization == .authorized
        let micID = model.micID
        if !want {
            model.micHint = nil
            model.micLevel = 0
        }
        let engine = CameraEngine.shared
        engine.queue.async { [self] in
            let session = engine.session
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            if let input, !want || input.device.uniqueID != (micID ?? input.device.uniqueID) {
                session.removeInput(input)
                self.input = nil
            }
            if !want {
                if session.outputs.contains(output) { session.removeOutput(output) }
                return
            }
            if input == nil {
                let device = micID.flatMap(AVCaptureDevice.init(uniqueID:)) ?? AVCaptureDevice.default(for: .audio)
                if let device, let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) {
                    session.addInput(newInput)
                    input = newInput
                }
            }
            if !session.outputs.contains(output), session.canAddOutput(output) {
                output.audioSettings = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsNonInterleaved: false,
                ]
                output.setSampleBufferDelegate(self, queue: audioQueue)
                session.addOutput(output)
            }
            let name = input?.device.localizedName
            let uid = input?.device.uniqueID
            Task { @MainActor in
                AppModel.shared.micName = name
                MicCheck.shared.currentUID = uid
            }
        }
    }

    @MainActor var currentUID: String?

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        var blockBuffer: CMBlockBuffer?
        var list = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil, bufferListOut: &list, bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &blockBuffer
        )
        guard status == noErr, let data = list.mBuffers.mData else { return }
        let count = Int(list.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        guard count > 0 else { return }
        let samples = data.assumingMemoryBound(to: Float.self)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = rms > 0 ? 20 * log10(rms) : -160
        peak = max(peak, decibels)

        let now = Date()
        // About 15 updates a second is plenty for a meter.
        guard now.timeIntervalSince(lastPost) >= 1.0 / 15 else { return }
        lastPost = now
        let level = peak
        peak = -160
        let silent = silence.feed(decibels: level, at: now)
        Task { @MainActor in MicCheck.shared.post(level: level, silent: silent) }
    }

    @MainActor private func post(level: Float, silent: Bool) {
        let model = AppModel.shared
        guard model.micCheck else { return }
        model.micLevel = MicSilence.meterLevel(decibels: level)
        let hint: MicHint? = Self.isMuted(uid: currentUID) ? .muted : silent ? .silent : nil
        if model.micHint != hint { model.micHint = hint }
    }

    // MARK: Core Audio

    private static func deviceID(uid: String?) -> AudioDeviceID? {
        guard let uid else { return nil }
        var id = AudioDeviceID(0)
        var cfUID = uid as CFString
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { uidPointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), uidPointer, &size, &id)
        }
        return status == noErr && id != 0 ? id : nil
    }

    /// The input is muted, or its volume is at zero.
    static func isMuted(uid: String?) -> Bool {
        guard let device = deviceID(uid: uid) else { return false }
        var mute: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(device, &address), AudioObjectGetPropertyData(device, &address, 0, nil, &size, &mute) == noErr, mute != 0 {
            return true
        }
        var volume: Float32 = 1
        size = UInt32(MemoryLayout<Float32>.size)
        address.mSelector = kAudioDevicePropertyVolumeScalar
        if AudioObjectHasProperty(device, &address), AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr, volume <= 0.001 {
            return true
        }
        return false
    }

    /// "Use for Calls": makes this mic the system's input. Only ever on the person's request (F-16).
    static func makeSystemInput(uid: String) {
        guard var device = deviceID(uid: uid) else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &device)
    }

    static func systemInputUID() -> String? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }
}
