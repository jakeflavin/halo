import AppKit
import AVFoundation
import HaloKit
import SwiftUI

/// The video surface used by both the panel and the mirror window: the shared preview layer (moved here, never
/// rebuilt), the blurred placeholder, the frozen frame, the compare snapshot, the warm glow and the SwiftUI controls.
/// Handles zoom, pan, freeze and window-drag gestures on the video (F-01 to F-05, F-18, F-19).
final class PreviewHostView: NSView {
    let surface: AppModel.Surface
    private let model = AppModel.shared

    private let videoLayer = CALayer()
    private let liveArea = CALayer()
    private let liveZoom = CALayer()
    private let frozenLayer = CALayer()
    private let placeholderLayer = CALayer()
    private let compareArea = CALayer()
    private let compareZoom = CALayer()
    private let glowLayer = CAShapeLayer()
    private let flashLayer = CALayer()
    private var lastShutter = 0
    private let regions = OverlayRegions()
    #if DEBUG
    var debugRegions: String { overlay.regionList }
    #endif
    private let overlay: OverlayHostingView
    private let handles = PanelSize.Edge.allCases.map { ResizeHandle(edge: $0) }

    static let cornerRadius: CGFloat = 14
    static let warmLight = NSColor(srgbRed: 1, green: 0.91, blue: 0.78, alpha: 1)

    init(surface: AppModel.Surface) {
        self.surface = surface
        overlay = OverlayHostingView(rootView: PreviewOverlay(surface: surface, regions: regions))
        overlay.regions = regions
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        videoLayer.backgroundColor = NSColor(white: 0.07, alpha: 1).cgColor
        videoLayer.cornerCurve = .continuous
        videoLayer.masksToBounds = true
        for area in [liveArea, compareArea] {
            area.masksToBounds = true
            videoLayer.addSublayer(area)
        }
        liveArea.addSublayer(liveZoom)
        frozenLayer.contentsGravity = .resizeAspectFill
        frozenLayer.isHidden = true
        liveZoom.addSublayer(frozenLayer)
        placeholderLayer.contentsGravity = .resizeAspectFill
        placeholderLayer.opacity = 0
        liveArea.addSublayer(placeholderLayer)
        compareZoom.contentsGravity = .resizeAspectFill
        compareArea.addSublayer(compareZoom)
        compareArea.isHidden = true
        flashLayer.backgroundColor = NSColor.white.cgColor
        flashLayer.opacity = 0
        videoLayer.addSublayer(flashLayer)
        layer?.addSublayer(videoLayer)

        glowLayer.fillColor = nil
        glowLayer.strokeColor = Self.warmLight.cgColor
        glowLayer.lineWidth = 3
        glowLayer.shadowColor = Self.warmLight.cgColor
        glowLayer.shadowRadius = 8
        glowLayer.shadowOpacity = 1
        glowLayer.shadowOffset = .zero
        glowLayer.opacity = 0
        layer?.addSublayer(glowLayer)

        overlay.sizingOptions = []
        addSubview(overlay)
        if surface == .panel { handles.forEach(addSubview) }

        observeModel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Moves the one preview layer into this view.
    func attachPreview() {
        let preview = CameraEngine.shared.previewLayer
        guard preview.superlayer !== liveZoom else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.removeFromSuperlayer()
        liveZoom.insertSublayer(preview, below: frozenLayer)
        preview.frame = liveZoom.bounds
        CATransaction.commit()
        needsLayout = true
    }

    // MARK: Layout

    /// The video's rectangle: the whole view less the drawer, if one is open on this surface.
    var videoRect: CGRect {
        let drawer = model.drawerHeight(on: surface)
        return CGRect(x: 0, y: drawer, width: bounds.width, height: max(0, bounds.height - drawer))
    }

    /// Size of the live picture, the zoom's view size.
    var liveSize: CGSize { liveArea.bounds.size }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let video = videoRect
        videoLayer.frame = video
        let circle = surface == .mirror && model.mirrorShape == .circle
        videoLayer.cornerRadius = circle ? min(video.width, video.height) / 2 : Self.cornerRadius
        // With a drawer open the video and drawer are one shape: only the top corners are rounded.
        let drawerOpen = video.minY > 0 && !circle
        videoLayer.maskedCorners = drawerOpen
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]

        let local = CGRect(origin: .zero, size: video.size)
        switch model.compareMode {
        case .sideBySide where model.snapshot != nil:
            let half = (local.width / 2).rounded()
            compareArea.frame = CGRect(x: 0, y: 0, width: half, height: local.height)
            liveArea.frame = CGRect(x: half, y: 0, width: local.width - half, height: local.height)
        default:
            compareArea.frame = local
            liveArea.frame = local
        }
        for (zoomLayer, area) in [(liveZoom, liveArea), (compareZoom, compareArea)] {
            zoomLayer.transform = CATransform3DIdentity
            zoomLayer.frame = area.bounds
        }
        let preview = CameraEngine.shared.previewLayer
        if preview.superlayer === liveZoom { preview.frame = liveZoom.bounds }
        frozenLayer.frame = liveZoom.bounds
        placeholderLayer.frame = liveArea.bounds
        flashLayer.frame = videoLayer.bounds
        applyZoomTransform()

        // The glow goes round the whole surface, drawer included.
        let glowArea = drawerOpen ? bounds : video
        glowLayer.frame = glowArea
        let glowRect = CGRect(origin: .zero, size: glowArea.size).insetBy(dx: 1.5, dy: 1.5)
        glowLayer.path = videoLayer.cornerRadius >= min(video.width, video.height) / 2 - 0.5
            ? CGPath(ellipseIn: glowRect, transform: nil)
            : CGPath(roundedRect: glowRect, cornerWidth: Self.cornerRadius - 1, cornerHeight: Self.cornerRadius - 1, transform: nil)
        CATransaction.commit()

        overlay.frame = bounds
        for handle in handles { handle.frame = handle.edge.frame(in: bounds) }
    }

    private func applyZoomTransform() {
        let zoom = model.zoom
        var transform = CATransform3DMakeTranslation(zoom.offset.x, zoom.offset.y, 0)
        transform = CATransform3DScale(transform, zoom.scale, zoom.scale, 1)
        liveZoom.transform = transform
        // The snapshot is as the camera saw it; flip it like the live layer when mirrored.
        let flip = model.mirrored ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
        compareZoom.transform = CATransform3DConcat(flip, transform)
    }

    // MARK: Model

    private func observeModel() {
        withObservationTracking {
            apply()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModel() }
        }
    }

    private var lastLayoutKey = ""

    private func apply() {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let flip = model.mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeholderLayer.contents = model.placeholder
        // Check frames, stills and snapshots are as the camera sees; the preview is flipped when mirrored.
        placeholderLayer.setAffineTransform(flip)
        frozenLayer.contents = model.frozen
        frozenLayer.setAffineTransform(flip)
        frozenLayer.isHidden = model.frozen == nil
        compareZoom.contents = model.snapshot
        compareArea.isHidden = model.snapshot == nil || model.compareMode == .off
        compareArea.opacity = model.compareMode == .overlay ? Float(model.compareOpacity) : 1
        applyZoomTransform()
        CATransaction.commit()

        // Layout changes: drawer, compare mode, shape.
        let key = "\(model.drawerHeight(on: surface))-\(model.compareMode)-\(model.mirrorShape)-\(model.snapshot != nil)"
        if key != lastLayoutKey {
            lastLayoutKey = key
            needsLayout = true
        }

        if model.shutterCount != lastShutter {
            lastShutter = model.shutterCount
            if model.surface == surface { flashShutter() }
        }

        let show = model.cameraState == .starting && model.placeholder != nil
        let target: Float = show ? 1 : 0
        guard placeholderLayer.opacity != target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(show || reduceMotion)
        CATransaction.setAnimationDuration(0.15)
        placeholderLayer.opacity = target
        CATransaction.commit()
    }

    /// A short white flash for a snapshot (F-13).
    private func flashShutter() {
        let flash = CABasicAnimation(keyPath: "opacity")
        flash.fromValue = 0.85
        flash.toValue = 0
        flash.duration = 0.25
        flashLayer.add(flash, forKey: "shutter")
    }

    /// The signature: a warm ring of light around the preview for a moment each time it opens (DESIGN.md).
    func playOpenGlow() {
        glowLayer.removeAllAnimations()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            glowLayer.opacity = 0.9
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self?.glowLayer.opacity = 0
                CATransaction.commit()
            }
            return
        }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.12, 0.45, 1]
        fade.duration = 1.1
        fade.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeInEaseOut)]
        glowLayer.opacity = 0
        glowLayer.add(fade, forKey: "open")
    }

    // MARK: Pointer

    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { model.pointerActivity() }
    override func mouseMoved(with event: NSEvent) { model.pointerActivity() }
    override func mouseExited(with event: NSEvent) { model.pointerLeft() }

    /// A point in the live picture, with the origin at its centre (the zoom maths' coordinates).
    private func livePoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        let video = videoRect
        let area = liveArea.frame.offsetBy(dx: video.minX, dy: video.minY)
        return CGPoint(x: p.x - area.midX, y: p.y - area.midY)
    }

    override func magnify(with event: NSEvent) {
        let anchor = livePoint(event)
        let size = liveSize
        PreviewController.shared.setZoom { $0.zoom(by: 1 + event.magnification, anchor: anchor, viewSize: size) }
    }

    override func scrollWheel(with event: NSEvent) {
        let size = liveSize
        if event.modifierFlags.contains(.command) {
            let anchor = livePoint(event)
            let factor = exp(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.08))
            PreviewController.shared.setZoom { $0.zoom(by: factor, anchor: anchor, viewSize: size) }
        } else if model.zoom.isZoomed, event.hasPreciseScrollingDeltas {
            // Two-finger scroll moves around a zoomed picture.
            PreviewController.shared.setZoom { $0.pan(by: CGPoint(x: event.scrollingDeltaX, y: -event.scrollingDeltaY), viewSize: size) }
        } else {
            super.scrollWheel(with: event)
        }
    }

    private var downEvent: NSEvent?
    private var dragged = false
    private var frozeOnClick = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragged = false
        if event.clickCount == 2 {
            // The first click of a double-click froze the picture; undo that and zoom instead.
            if frozeOnClick { PreviewController.shared.unfreeze() }
            frozeOnClick = false
            let point = livePoint(event)
            let size = liveSize
            PreviewController.shared.setZoom(showLabel: true) { $0.toggle(at: point, viewSize: size) }
            downEvent = nil
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = downEvent else { return }
        dragged = true
        if model.zoom.isZoomed {
            let size = liveSize
            PreviewController.shared.setZoom { $0.pan(by: CGPoint(x: event.deltaX, y: -event.deltaY), viewSize: size) }
        } else if surface == .mirror, let mirror = window as? MirrorWindow {
            downEvent = nil
            mirror.performDrag(with: down)
            mirror.dragEnded()
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { downEvent = nil }
        guard downEvent != nil, !dragged, event.clickCount == 1 else { return }
        // A click holds or lets go of the picture (F-18).
        let wasFrozen = model.isFrozen
        PreviewController.shared.toggleFreeze()
        frozeOnClick = !wasFrozen
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        surface == .mirror ? MirrorMenu.make() : nil
    }
}

// MARK: - Overlay hit testing

/// Frames of the SwiftUI controls, so clicks anywhere else reach the video for zoom, pan and drag.
final class OverlayRegions {
    var frames: [String: CGRect] = [:]
}

final class OverlayHostingView: NSHostingView<PreviewOverlay> {
    var regions: OverlayRegions?

    #if DEBUG
    /// Debug builds: the clickable areas now, for scripts.
    var regionList: String {
        (regions?.frames ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\(NSStringFromRect($0.value))" }.joined(separator: " ")
    }
    #endif

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let topLeft = isFlipped ? local : NSPoint(x: local.x, y: bounds.height - local.y)
        guard regions?.frames.values.contains(where: { $0.contains(topLeft) }) == true else { return nil }
        return super.hitTest(point)
    }
}

extension View {
    /// Marks this view as clickable over the video (see `OverlayHostingView`). Each view that can be on screen at the
    /// same moment needs its own id: a view leaving clears its id after the one replacing it has set it.
    func overlayRegion(_ id: String, _ regions: OverlayRegions) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named("overlay")) } action: { regions.frames[id] = $0 }
            .onDisappear { regions.frames[id] = nil }
    }
}

// MARK: - Resize handles

extension PanelSize.Edge {
    /// Where the edge's drag area sits in the panel. Corners sit on top of the edges.
    func frame(in bounds: NSRect) -> NSRect {
        let edge = Tuning.resizeEdge, corner = Tuning.resizeCorner
        return switch self {
        case .bottom: NSRect(x: corner, y: 0, width: max(0, bounds.width - 2 * corner), height: edge)
        case .left: NSRect(x: 0, y: corner, width: edge, height: max(0, bounds.height - corner))
        case .right: NSRect(x: bounds.width - edge, y: corner, width: edge, height: max(0, bounds.height - corner))
        case .bottomLeft: NSRect(x: 0, y: 0, width: corner, height: corner)
        case .bottomRight: NSRect(x: bounds.width - corner, y: 0, width: corner, height: corner)
        }
    }

    var cursor: NSCursor {
        switch self {
        case .bottom: .frameResize(position: .bottom, directions: .all)
        case .left: .frameResize(position: .left, directions: .all)
        case .right: .frameResize(position: .right, directions: .all)
        case .bottomLeft: .frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight: .frameResize(position: .bottomRight, directions: .all)
        }
    }
}

/// An edge or bottom corner of the panel: drag to resize. The panel keeps the camera's shape, its top edge and its
/// place under the menu bar icon (F-01). The bottom-right corner shows a small grip while the controls show.
final class ResizeHandle: NSView {
    let edge: PanelSize.Edge
    private var startWidth: CGFloat = 0
    private var start: NSPoint = .zero
    private var showsGrip = false

    init(edge: PanelSize.Edge) {
        self.edge = edge
        super.init(frame: .zero)
        guard edge == .bottomRight else { return }
        observeModel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Two short diagonal lines with a soft shadow, tucked inside the rounded corner.
    override func draw(_ dirtyRect: NSRect) {
        guard showsGrip else { return }
        let w = bounds.width
        let path = NSBezierPath()
        path.move(to: NSPoint(x: w - 11, y: 4)); path.line(to: NSPoint(x: w - 4, y: 11))
        path.move(to: NSPoint(x: w - 7, y: 4)); path.line(to: NSPoint(x: w - 4, y: 7))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 1.5
        shadow.set()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        path.stroke()
    }

    /// The grip shows with the controls, and not over an open drawer.
    private func observeModel() {
        withObservationTracking {
            let model = AppModel.shared
            let show = model.controlsVisible && model.drawer == nil
            if show != showsGrip { showsGrip = show; needsDisplay = true }
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModel() }
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: edge.cursor)
    }

    override func mouseDown(with event: NSEvent) {
        startWidth = AppModel.shared.panelVideoSize.width
        start = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window as? PreviewPanel else { return }
        let now = NSEvent.mouseLocation
        AppModel.shared.panelWidth = PanelSize.width(dragging: edge, from: startWidth, dx: now.x - start.x, dy: start.y - now.y)
        panel.relayout()
    }

    override func mouseUp(with event: NSEvent) {
        PreviewController.shared.panelResized(toWidth: AppModel.shared.panelWidth)
    }

    override func isAccessibilityElement() -> Bool { edge == .bottomRight }
    override func accessibilityRole() -> NSAccessibility.Role? { .handle }
    override func accessibilityLabel() -> String? { "Resize preview" }
    override func accessibilityHelp() -> String? { "Drag to resize. Command-plus and Command-minus also change the size." }
}
