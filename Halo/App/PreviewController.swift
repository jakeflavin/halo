import AppKit
import AVFoundation
import HaloKit

/// Shows and hides the two surfaces (panel and mirror window), decides when the camera runs, and carries out the
/// actions every control and shortcut calls (F-01 to F-07, F-18, F-19).
final class PreviewController {
    static let shared = PreviewController()

    private let model = AppModel.shared
    private let engine = CameraEngine.shared
    private var warm = WarmTimer(stayWarm: AppModel.shared.stayWarm)
    private var stopTimer: Timer?
    // Made at launch, so the first open only orders it in.
    let panel = PreviewPanel()
    private(set) lazy var mirror = MirrorWindow()
    let ringLight = RingLight()
    weak var statusItem: StatusItemController?

    private init() {
        engine.onFirstFrame = { [weak self] in self?.cameraIsLive() }
        engine.onThumbnail = { image in AppModel.shared.placeholder = image }
        engine.onCheckFrame = { pixels in Checks.shared.process(pixels) }
    }

    var isOpen: Bool { model.surface != nil }

    private func host(for surface: AppModel.Surface) -> PreviewHostView {
        surface == .panel ? panel.host : mirror.host
    }

    /// The window of the surface showing now, if any.
    var activeWindow: NSWindow? {
        switch model.surface {
        case .panel: panel
        case .mirror: mirror
        case nil: nil
        }
    }

    // MARK: Open and close

    /// Menu bar click and the shortcut: the panel, or the mirror window after a pop out (F-04).
    func toggle() {
        if isOpen { close() } else { open(model.preferMirror ? .mirror : .panel) }
    }

    func togglePanel() {
        model.surface == .panel ? close() : open(.panel)
    }

    func toggleMirror() {
        model.surface == .mirror ? close() : open(.mirror)
    }

    /// `takeFocus` false shows the window without taking the keyboard (the before-meeting preview, F-10).
    func open(_ surface: AppModel.Surface = .panel, takeFocus: Bool = true) {
        guard model.surface != surface else { return }
        if let current = model.surface {
            // Switching surfaces: the camera keeps running, the layer moves.
            hideWindow(current)
            showWindow(surface, measure: nil, takeFocus: takeFocus)
            return
        }
        stopTimer?.invalidate()
        stopTimer = nil
        warm.stayWarm = model.stayWarm

        let wasWarm = warm.previewOpened()
        let measure = Speed.OpenMeasure(warm: wasWarm)
        // The window goes up first; the camera starts behind it (ARCHITECTURE.md, fast path).
        showWindow(surface, measure: measure, takeFocus: takeFocus)

        switch CameraEngine.authorization {
        case .authorized:
            startCamera(measure: measure, wasWarm: wasWarm)
        case .notDetermined:
            model.cameraState = .starting
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in PreviewController.shared.accessAnswered(granted, measure: measure) }
            }
        default:
            model.cameraState = .denied
            warm.forceOff()
        }
    }

    private func accessAnswered(_ granted: Bool, measure: Speed.OpenMeasure) {
        guard granted else {
            model.cameraState = .denied
            warm.forceOff()
            return
        }
        engine.prepare(cameraID: model.cameraID) {
            let controller = PreviewController.shared
            controller.engine.setMirrored(controller.model.mirrored)
            if controller.isOpen { controller.startCamera(measure: measure, wasWarm: false) }
        }
    }

    private func showWindow(_ surface: AppModel.Surface, measure: Speed.OpenMeasure?, takeFocus: Bool) {
        model.surface = surface
        model.showControlsNow()
        switch surface {
        case .panel: panel.show(below: statusItem?.buttonFrameOnScreen, takeFocus: takeFocus)
        case .mirror: mirror.show(takeFocus: takeFocus)
        }
        measure?.panelVisible()
        ringLight.update()
    }

    private func hideWindow(_ surface: AppModel.Surface) {
        closeDrawer()
        switch surface {
        case .panel: panel.hide()
        case .mirror: mirror.hide()
        }
        model.surface = nil
    }

    private func startCamera(measure: Speed.OpenMeasure, wasWarm: Bool) {
        guard CameraEngine.preferredCamera(uniqueID: model.cameraID) != nil else {
            model.cameraState = .noCamera
            warm.forceOff()
            return
        }
        if !wasWarm { model.cameraState = .starting }
        engine.start(measure: measure)
        statusItem?.setCameraOn(true)
    }

    private func cameraIsLive() {
        guard warm.cameraOn else { return }
        model.cameraState = .live
    }

    func close() {
        guard let surface = model.surface else { return }
        // A face clip needs the camera: closing the preview ends it.
        if model.recording?.kind == .face { Recorder.stop() }
        // Closing the panel answers an agent's request with Don't Allow.
        if model.agentRequest != nil { AgentBridge.answer(allow: false) }
        Recorder.cancelCountIn()
        hideWindow(surface)
        if model.cameraState == .live { engine.refreshPlaceholder() }
        unfreeze()
        Snapshot.cancelTimer()
        model.meeting = nil
        CheckResults.shared.reset()
        model.compareMode = .off
        setZoom { $0.reset() }
        if !model.ringKeepOn { model.ringOn = false }
        ringLight.update()
        guard warm.cameraOn else { return }
        if let deadline = warm.previewClosed(at: .now) {
            let timer = Timer(fire: deadline, interval: 0, repeats: false) { _ in
                MainActor.assumeIsolated {
                    let controller = PreviewController.shared
                    if controller.warm.tick(at: .now) { controller.stopCamera() }
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            stopTimer = timer
        } else {
            stopCamera()
        }
    }

    /// Sleep, lock or quit: the camera stops at once, whatever was showing.
    func stopNow() {
        if isOpen { close() }
        warm.forceOff()
        stopCamera()
    }

    private func stopCamera() {
        stopTimer?.invalidate()
        stopTimer = nil
        engine.stop()
        engine.setSharp(false)
        model.cameraState = .off
        statusItem?.setCameraOn(false)
    }

    // MARK: Mirror window (F-03)

    func popOut() {
        model.preferMirror = true
        open(.mirror)
    }

    func backToMenuBar() {
        model.preferMirror = false
        open(.panel)
    }

    func closeMirror() {
        model.preferMirror = false
        close()
    }

    func setMirrorShape(_ shape: MirrorShape) {
        model.mirrorShape = shape
        mirror.applyShape()
    }

    func setMirrorFloat(_ float: Bool) {
        model.mirrorFloat = float
        mirror.applyLevel()
    }

    func setHideFromSharing(_ hide: Bool) {
        model.hideFromSharing = hide
        let type: NSWindow.SharingType = hide ? .none : .readOnly
        panel.sharingType = type
        mirror.sharingType = type
        ringLight.applySharing()
    }

    // MARK: Flip (F-07)

    func setMirrored(_ mirrored: Bool) {
        model.mirrored = mirrored
        engine.setMirrored(mirrored)
        model.showFlash(mirrored ? "Mirror" : "As others see you")
    }

    // MARK: Zoom (F-05)

    /// Changes zoom through one path, so the label, the sharp format and both surfaces stay in step.
    func setZoom(showLabel: Bool = false, _ change: (inout ZoomState) -> Void) {
        let before = model.zoom.scale
        change(&model.zoom)
        guard model.zoom.scale != before || showLabel else { return }
        engine.setSharp(model.sharpZoom && model.zoom.scale > Tuning.sharpFormatZoom)
        if showLabel || model.zoom.scale != before, model.surface != nil {
            model.showFlash(model.zoom.label, for: 0.9)
        }
    }

    func zoomStep(in zoomIn: Bool) {
        guard let size = activeHost?.liveSize else { return }
        setZoom(showLabel: true) { $0.zoom(by: zoomIn ? Tuning.zoomStep : 1 / Tuning.zoomStep, viewSize: size) }
    }

    func setZoomScale(_ scale: CGFloat) {
        guard let size = activeHost?.liveSize else { return }
        setZoom(showLabel: true) { $0.setScale(scale, viewSize: size) }
    }

    var activeHost: PreviewHostView? {
        model.surface.map(host(for:))
    }

    // MARK: Freeze (F-18)

    func toggleFreeze() {
        model.isFrozen ? unfreeze() : freeze()
    }

    func freeze() {
        guard model.cameraState == .live, !model.isFrozen else { return }
        model.freezing = true
        engine.capturePhoto { image in
            let model = AppModel.shared
            guard model.freezing else { return }
            if let image {
                model.frozen = image
            } else {
                model.freezing = false
            }
        }
    }

    func unfreeze() {
        model.freezing = false
        model.frozen = nil
    }

    // MARK: Ring light (F-06)

    func toggleRingLight() {
        model.ringOn.toggle()
        ringLight.update()
        if !model.ringOn, model.drawer == .ring { closeDrawer() }
    }

    func ringSettingsChanged() {
        ringLight.update()
    }

    // MARK: Compare (F-19)

    func cycleCompare() {
        guard model.snapshot != nil else { return }
        model.compareMode = model.compareMode.next
        model.showFlash(model.compareMode.title)
        if model.compareMode == .overlay {
            openDrawer(.compare)
        } else if model.drawer == .compare {
            closeDrawer()
        }
        activeHost?.needsLayout = true
    }

    func chooseSnapshotToCompare() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.png, .jpeg, .heic]
        open.directoryURL = CaptureFolder.url
        open.message = "Choose a snapshot to compare with."
        NSApp.activate()
        guard open.runModal() == .OK, let url = open.url,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        // Saved snapshots are stored as shown; compare keeps the camera's own view and flips it like the live layer.
        if model.mirrored, let flipped = image.flippedHorizontally() { image = flipped }
        model.snapshot = image
        if model.compareMode == .off { model.compareMode = .sideBySide }
        activeHost?.needsLayout = true
    }

    // MARK: Meeting check (F-08, F-09, F-16)

    func toggleGuides() {
        model.guidesOn.toggle()
        Checks.shared.configure()
        model.showFlash(model.guidesOn ? "Guides on" : "Guides off")
    }

    /// The light dot: show the light hint again, or say the light is fine.
    func showLightHint() {
        model.showFlash(model.lightHint?.text ?? "The light looks good.", for: 3)
    }

    func toggleMicMeter() {
        model.micMeterVisible.toggle()
    }

    // MARK: Drawers

    func toggleDrawer(_ drawer: AppModel.Drawer) {
        model.drawer == drawer ? closeDrawer() : openDrawer(drawer)
    }

    func openDrawer(_ drawer: AppModel.Drawer) {
        let oldHeight = model.drawer?.height
        model.drawer = drawer
        model.controlsVisible = true
        if oldHeight != drawer.height { resizeForDrawer() }
    }

    func closeDrawer() {
        guard model.drawer != nil else { return }
        if model.drawer == .meeting { model.meeting = nil }
        if model.drawer == .agent, model.agentRequest != nil {
            // Answer through AgentBridge, which closes the drawer itself.
            AgentBridge.answer(allow: false)
            return
        }
        model.drawer = nil
        resizeForDrawer()
        model.showControlsNow()
    }

    private func resizeForDrawer() {
        switch model.surface {
        case .panel: panel.relayout()
        case .mirror: mirror.drawerChanged()
        case nil: break
        }
    }

    // MARK: Panel size

    func panelResized(toWidth width: CGFloat) {
        model.panelWidth = width
    }

    /// ⌘+ and ⌘− make the open surface bigger or smaller (F-01, F-03).
    func resizeStep(bigger: Bool) {
        switch model.surface {
        case .panel:
            model.panelWidth = PanelSize.stepped(model.panelVideoSize.width, bigger: bigger)
            panel.relayout()
        case .mirror: mirror.resizeStep(bigger: bigger)
        case nil: break
        }
    }

    // MARK: Keys

    /// Keys on either surface (F-05, F-06, F-07, F-18, F-19). Returns false for keys it doesn't use.
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command, key == "l" {
            toggleRingLight()
            return true
        }
        if flags == .command, key == "r" {
            Recorder.toggleFaceClip()
            return true
        }
        if flags == .command || flags == [.command, .shift], ["+", "=", "-", "_"].contains(key) {
            resizeStep(bigger: key == "+" || key == "=")
            return true
        }
        if flags == .command || flags == [.command, .option], key == "s" {
            Snapshot.take(withTimer: flags.contains(.option))
            return true
        }
        guard flags.subtracting([.shift, .numericPad]).isEmpty else { return false }
        switch key {
        case " ": toggleFreeze()
        case "+", "=": zoomStep(in: true)
        case "-", "_": zoomStep(in: false)
        case "0": setZoom(showLabel: true) { $0.reset() }
        case "f": setMirrored(!model.mirrored)
        case "c": cycleCompare()
        case "g": toggleGuides()
        default: return false
        }
        return true
    }

    /// Esc lets go of a freeze, then closes a drawer, then closes the surface.
    func escape() {
        if model.countdown != nil {
            Snapshot.cancelTimer()
            Recorder.cancelCountIn()
            if model.bubbleReady, model.recording == nil { Recorder.cancelScreen() }
        } else if model.pickingWindow || (model.bubbleReady && model.recording == nil) {
            Recorder.cancelScreen()
        } else if model.isFrozen {
            unfreeze()
        } else if model.agentRequest != nil {
            AgentBridge.answer(allow: false)
        } else if model.drawer != nil {
            closeDrawer()
        } else {
            close()
        }
    }
}

extension CGImage {
    func flippedHorizontally() -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: CGFloat(width), y: 0)
        context.scaleBy(x: -1, y: 1)
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
