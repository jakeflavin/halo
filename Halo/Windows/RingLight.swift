import AppKit
import HaloKit

/// The ring light (F-06): a band of white light around the edges of the screen the preview is on, behind the
/// preview, above other windows. Clicks pass through. One window, moved to the right screen when needed.
final class RingLight {
    private var window: NSWindow?
    private var view: RingView?
    private let model = AppModel.shared

    /// Just under floating windows, so the panel and the mirror window stay on top of it.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)

    func update() {
        let surfaceWindow = PreviewController.shared.activeWindow
        guard model.ringOn, let screen = surfaceWindow?.screen ?? window?.screen ?? NSScreen.main else {
            window?.orderOut(nil)
            return
        }
        let ringWindow = window ?? makeWindow()
        let frame = screen.visibleFrame
        if ringWindow.frame != frame { ringWindow.setFrame(frame, display: false) }
        view?.band = model.ringWidth.points(screenShortSide: min(frame.width, frame.height))
        let rgb = RingLightColor.rgb(warmth: model.ringWarmth)
        view?.color = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        if !ringWindow.isVisible { ringWindow.orderFrontRegardless() }
    }

    func applySharing() {
        window?.sharingType = model.hideFromSharing ? .none : .readOnly
    }

    private func makeWindow() -> NSWindow {
        let ringWindow = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        ringWindow.isOpaque = false
        ringWindow.backgroundColor = .clear
        ringWindow.hasShadow = false
        ringWindow.ignoresMouseEvents = true
        ringWindow.level = Self.level
        ringWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ringWindow.isReleasedWhenClosed = false
        ringWindow.animationBehavior = .none
        ringWindow.sharingType = model.hideFromSharing ? .none : .readOnly
        let ringView = RingView()
        ringWindow.contentView = ringView
        window = ringWindow
        view = ringView
        return ringWindow
    }
}

/// Draws the band as a soft glow: full light at the screen edge for the outer part of the band, then fading
/// to nothing toward the middle, with wide rounded inner corners (the hard band looked bad).
/// Drawn once per size or colour change, not per frame.
final class RingView: NSView {
    var band: CGFloat = 40 { didSet { if band != oldValue { needsDisplay = true } } }
    var color: NSColor = .white { didSet { if color != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let solid = (band * Tuning.ringSolidShare).rounded()
        let reach = (band * Tuning.ringReachShare).rounded()
        let steps = max(1, Int(reach - solid))
        // Rings from the edge inward: solid first, then each step a little fainter (eased).
        var previous = bounds
        for step in 0...steps {
            let inset = step == 0 ? solid : solid + (reach - solid) * CGFloat(step) / CGFloat(steps)
            let alpha = step == 0 ? 1 : pow(1 - CGFloat(step) / CGFloat(steps), 2)
            let inner = bounds.insetBy(dx: inset, dy: inset)
            guard inner.width > 0, inner.height > 0 else { break }
            let radius = min(inset * 1.4, 80)
            let path = CGMutablePath()
            path.addPath(Self.roundedPath(previous, radius: step == 0 ? 0 : min((inset - (reach - solid) / CGFloat(steps)) * 1.4, 80)))
            path.addPath(Self.roundedPath(inner, radius: radius))
            context.addPath(path)
            context.setFillColor(color.withAlphaComponent(alpha).cgColor)
            context.fillPath(using: .evenOdd)
            previous = inner
        }
    }

    private static func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let r = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
