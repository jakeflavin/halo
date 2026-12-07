import AppKit
import AVFoundation
import HaloKit

/// Starts and stops recordings (F-20, F-21) and hands the finished file to the capture drawer (F-22, F-23).
/// One recording at a time.
enum Recorder {
    private static var countTask: Task<Void, Never>?
    private static var clock: Timer?
    private static var warned = false
    private static var pickMonitor: Any?
    /// The mirror window's shape before it became the bubble, put back afterwards.
    private static var shapeBefore: MirrorShape?
    private static var preferMirrorBefore = false

    private static var model: AppModel { .shared }
    private static var controller: PreviewController { .shared }

    static var isBusy: Bool { model.recording != nil || countTask != nil || pickMonitor != nil }

    // MARK: Face clip (F-20)

    /// The record button and ⌘R: start a face clip, or stop the recording that is running.
    /// `askForMic` false records picture only when mic access hasn't been asked yet (debug hooks, never a prompt).
    /// `withMic` false records picture only (an agent that asked for no sound).
    static func toggleFaceClip(askForMic: Bool = true, withMic: Bool = true) {
        if model.recording != nil { stop(); return }
        if countTask != nil { cancelCountIn(); return }
        guard model.cameraState == .live else {
            model.showFlash("The camera isn't on.")
            return
        }
        faceClipMic = withMic
        let go: @MainActor @Sendable () -> Void = {
            FaceRecorder.shared.prepare(micID: model.micID, mic: withMic)
            countIn { startFaceClip() }
        }
        if withMic { withMicAccess(ask: askForMic, go) } else { go() }
    }

    private static var faceClipMic = true

    private static func startFaceClip() {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Halo-\(UUID().uuidString).mov")
        // Match what you see, unless the setting saves clips unmirrored.
        let mirrored = model.mirrored && !model.clipUnmirrored
        FaceRecorder.shared.start(
            to: temp, mirrored: mirrored, hevc: model.clipHEVC, micID: model.micID, mic: faceClipMic,
            onStarted: { began(.face, showsFace: true) },
            onFinished: { url in Task { await faceClipFinished(url) } }
        )
    }

    private static func faceClipFinished(_ temp: URL?) async {
        ended()
        guard let temp else {
            notifyFinished(nil)
            model.showFlash("The recording didn't save.", for: 3)
            return
        }
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let folder = CaptureFolder.ready() else {
            notifyFinished(nil)
            model.showFlash("Choose a folder in Settings to save recordings.", for: 3)
            return
        }
        let url = CaptureFolder.newFileURL(in: folder, prefix: "Halo Clip", ext: "mp4")
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        // The camera writes QuickTime; rewrap as .mp4 without re-encoding so it plays anywhere.
        let asset = AVURLAsset(url: temp)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { return }
        do {
            try await export.export(to: url, as: .mp4)
        } catch {
            notifyFinished(nil)
            model.showFlash("Couldn't save to \(CaptureFolder.displayName).", for: 3)
            return
        }
        notifyFinished(url)
        CaptureView.present(url)
    }

    // MARK: Screen and bubble (F-21)

    /// Opens the record choices in the panel's drawer, on the screen choices.
    static func showScreenChoices() {
        if !controller.isOpen { controller.open(.panel) }
        if model.recordKind == .face { model.recordKind = model.screenTarget == .window ? .window : .screen }
        controller.openDrawer(.record)
    }

    /// Start in the record choices: a face clip, or the screen.
    static func startChosen() {
        if model.recordKind == .face {
            controller.closeDrawer()
            toggleFaceClip(withMic: model.recordMic)
        } else {
            startScreen()
        }
    }

    /// Start from the record drawer (or Shortcuts).
    static func startScreen() {
        guard !isBusy else { return }
        guard ScreenRecorder.hasPermission else {
            ScreenRecorder.requestPermission()
            model.showFlash("Allow Halo in System Settings › Privacy & Security › Screen Recording, then try again.", for: 5)
            return
        }
        let go: @MainActor @Sendable () -> Void = {
            controller.closeDrawer()
            if model.recordFace {
                showBubble()
            } else {
                controller.close()
            }
            if model.screenTarget == .window {
                pickWindow { windowID in
                    countIn(onlyWithFace: true) { startScreen(window: windowID) }
                }
            } else {
                countIn(onlyWithFace: true) { startScreen(window: nil) }
            }
        }
        if model.recordMic { withMicAccess(go) } else { go() }
    }

    private static func showBubble() {
        shapeBefore = model.mirrorShape
        preferMirrorBefore = model.preferMirror
        controller.setMirrorShape(.circle)
        controller.popOut()
        // Halo's own recording must see the bubble, even though other apps can't (F-03).
        controller.mirror.sharingType = .readOnly
        model.bubbleReady = true
    }

    private static func hideBubble() {
        guard model.bubbleReady else { return }
        model.bubbleReady = false
        controller.mirror.sharingType = model.hideFromSharing ? .none : .readOnly
        if let shapeBefore { controller.setMirrorShape(shapeBefore) }
        shapeBefore = nil
        model.preferMirror = preferMirrorBefore
        if model.surface == .mirror { controller.close() }
    }

    private static func startScreen(window: CGWindowID?) {
        guard let folder = CaptureFolder.ready() else {
            hideBubble()
            model.showFlash("Choose a folder in Settings to save recordings.", for: 3)
            return
        }
        let url = CaptureFolder.newFileURL(in: folder, prefix: "Halo Recording", ext: "mp4")
        let bubble = model.recordFace && controller.mirror.isVisible ? CGWindowID(controller.mirror.windowNumber) : nil
        let options = ScreenRecorder.Options(
            window: window, bubble: bubble, mic: model.recordMic && MicCheck.authorization == .authorized,
            micID: model.micID, systemAudio: model.recordSystemAudio, clicks: model.highlightClicks, hevc: model.clipHEVC
        )
        let scoped = folder.startAccessingSecurityScopedResource()
        Task {
            await ScreenRecorder.shared.start(
                to: url, options: options,
                onStarted: { began(.screen, showsFace: bubble != nil) },
                onFinished: { url, problem in
                    if scoped { folder.stopAccessingSecurityScopedResource() }
                    screenFinished(url, problem)
                }
            )
        }
    }

    private static func screenFinished(_ url: URL?, _ problem: String?) {
        ended()
        hideBubble()
        if let problem { model.showFlash(problem, for: 4) }
        notifyFinished(url)
        if let url { CaptureView.present(url) }
    }

    /// "One window": the next click on a window picks it. Esc on the bubble, or the menu bar icon, cancels.
    private static func pickWindow(_ picked: @escaping @MainActor @Sendable (CGWindowID) -> Void) {
        model.pickingWindow = true
        model.showFlash("Click the window to record.", for: 4)
        pickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            MainActor.assumeIsolated {
                let id = windowUnderPointer()
                stopPicking()
                if let id { picked(id) } else { cancelScreen() }
            }
        }
    }

    private static func stopPicking() {
        if let pickMonitor { NSEvent.removeMonitor(pickMonitor) }
        pickMonitor = nil
        model.pickingWindow = false
    }

    /// The front-most normal window under the pointer that isn't Halo's.
    private static func windowUnderPointer() -> CGWindowID? {
        let mouse = NSEvent.mouseLocation
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let point = CGPoint(x: mouse.x, y: top - mouse.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != me,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point),
                  let number = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            return number
        }
        return nil
    }

    /// Esc or the menu bar icon before a screen recording starts.
    static func cancelScreen() {
        stopPicking()
        cancelCountIn()
        hideBubble()
    }

    // MARK: Shared

    private static var finishWaiters: [CheckedContinuation<URL?, Never>] = []

    /// Stops and waits for the saved file (F-24 stop_recording).
    static func stopAndWait() async -> URL? {
        guard model.recording != nil else { return nil }
        return await withCheckedContinuation { continuation in
            finishWaiters.append(continuation)
            stop()
        }
    }

    private static func notifyFinished(_ url: URL?) {
        let waiters = finishWaiters
        finishWaiters = []
        for waiter in waiters { waiter.resume(returning: url) }
    }

    static func stop() {
        guard let recording = model.recording else {
            if pickMonitor != nil || model.bubbleReady { cancelScreen() }
            return
        }
        switch recording.kind {
        case .face: FaceRecorder.shared.stop()
        case .screen: ScreenRecorder.shared.stop()
        }
    }

    private static func began(_ kind: AppModel.Recording.Kind, showsFace: Bool) {
        model.recording = AppModel.Recording(kind: kind, started: .now, showsFace: showsFace)
        model.controlsVisible = true
        warned = false
        controller.statusItem?.setRecording(true)
        clock?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Recorder.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private static func tick() {
        guard let recording = model.recording else { return }
        switch ClipTime.state(elapsed: Date.now.timeIntervalSince(recording.started)) {
        case .fine: break
        case .nearEnd:
            if !warned {
                warned = true
                model.showFlash("30 seconds left", for: 3)
            }
        case .over: stop()
        }
    }

    private static func ended() {
        clock?.invalidate()
        clock = nil
        model.recording = nil
        controller.statusItem?.setRecording(false)
        model.showControlsNow()
    }

    /// 3-2-1 on the video first, when the setting is on (F-20). Screen recordings count only when the face shows.
    private static func countIn(onlyWithFace: Bool = false, _ then: @escaping @MainActor @Sendable () -> Void) {
        guard model.clipCountIn, !onlyWithFace || model.recordFace else { then(); return }
        countTask?.cancel()
        countTask = Task {
            for second in stride(from: 3, to: 0, by: -1) {
                model.countdown = second
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            model.countdown = nil
            countTask = nil
            then()
        }
    }

    static func cancelCountIn() {
        guard let countTask else { return }
        if model.recording == nil { FaceRecorder.shared.unprepare() }
        countTask.cancel()
        self.countTask = nil
        model.countdown = nil
    }

    /// Asks for the mic the first time (F-20). Without it, records picture only and says so.
    private static func withMicAccess(ask: Bool = true, _ then: @escaping @MainActor @Sendable () -> Void) {
        switch MicCheck.authorization {
        case .authorized:
            then()
        case .notDetermined where !ask:
            then()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                Task { @MainActor in then() }
            }
        default:
            model.showFlash("Recording without sound: the microphone is off for Halo.", for: 3)
            then()
        }
    }
}
