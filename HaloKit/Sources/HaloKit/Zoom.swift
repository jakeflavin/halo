import CoreGraphics

/// Zoom and pan maths for the preview (F-05). The preview layer is scaled about the view's centre and moved by an
/// offset; this keeps the picture covering the view at every zoom, so no edge of empty space ever shows.
public struct ZoomState: Equatable, Sendable {
    public private(set) var scale: CGFloat = 1
    /// Offset of the picture's centre from the view's centre, in view points, before clamping.
    public private(set) var offset: CGPoint = .zero

    public init() {}

    public var isZoomed: Bool { scale > 1.001 }

    /// Sets the zoom, keeping `anchor` (a point in view coordinates, origin at the centre) under the same spot.
    public mutating func setScale(_ newScale: CGFloat, anchor: CGPoint = .zero, viewSize: CGSize) {
        let clamped = min(max(newScale, Tuning.zoomRange.lowerBound), Tuning.zoomRange.upperBound)
        let ratio = clamped / scale
        // The point under the anchor moves with the scale; shift so it stays put.
        offset = CGPoint(x: anchor.x - (anchor.x - offset.x) * ratio,
                         y: anchor.y - (anchor.y - offset.y) * ratio)
        scale = clamped
        clamp(viewSize: viewSize)
    }

    /// Multiplies the zoom (pinch, ⌘-scroll, + and −).
    public mutating func zoom(by factor: CGFloat, anchor: CGPoint = .zero, viewSize: CGSize) {
        setScale(scale * factor, anchor: anchor, viewSize: viewSize)
    }

    /// Double-click: zoom to the double-click level centred on `point`, or back to 1× when zoomed.
    public mutating func toggle(at point: CGPoint, viewSize: CGSize) {
        if isZoomed {
            reset()
        } else {
            setScale(Tuning.doubleClickZoom, anchor: .zero, viewSize: viewSize)
            // Bring the clicked spot to the centre.
            offset = CGPoint(x: -point.x * Tuning.doubleClickZoom, y: -point.y * Tuning.doubleClickZoom)
            clamp(viewSize: viewSize)
        }
    }

    /// Drags the picture while zoomed.
    public mutating func pan(by delta: CGPoint, viewSize: CGSize) {
        guard isZoomed else { return }
        offset = CGPoint(x: offset.x + delta.x, y: offset.y + delta.y)
        clamp(viewSize: viewSize)
    }

    public mutating func reset() {
        scale = 1
        offset = .zero
    }

    /// Keeps the scaled picture covering the view.
    private mutating func clamp(viewSize: CGSize) {
        let maxX = (viewSize.width * scale - viewSize.width) / 2
        let maxY = (viewSize.height * scale - viewSize.height) / 2
        offset = CGPoint(x: min(max(offset.x, -maxX), maxX), y: min(max(offset.y, -maxY), maxY))
    }

    /// The zoom label shown while changing, like "2.5×".
    public var label: String {
        let rounded = (scale * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }
}
