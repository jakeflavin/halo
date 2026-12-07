import CoreGraphics

/// Shape of the mirror window (F-03).
public enum MirrorShape: String, Codable, CaseIterable, Sendable {
    case rectangle, circle

    /// Width over height of the video.
    public var aspectRatio: CGFloat {
        switch self {
        case .rectangle: Tuning.panelVideoSize.width / Tuning.panelVideoSize.height
        case .circle: 1
        }
    }
}

/// Snapping the mirror window to the corners of the screen (F-03).
public enum CornerSnap {
    /// Returns the frame moved into the nearest corner (keeping `margin` from the edges) when it was dropped within
    /// `distance` of that corner on both axes; otherwise the frame unchanged. Frames use AppKit screen coordinates.
    public static func snapped(_ frame: CGRect, in visible: CGRect,
                               distance: CGFloat = Tuning.snapDistance, margin: CGFloat = Tuning.snapMargin) -> CGRect {
        let left = visible.minX + margin
        let right = visible.maxX - margin - frame.width
        let bottom = visible.minY + margin
        let top = visible.maxY - margin - frame.height
        var result = frame
        let nearLeft = abs(frame.minX - left) <= distance
        let nearRight = abs(frame.minX - right) <= distance
        let nearBottom = abs(frame.minY - bottom) <= distance
        let nearTop = abs(frame.minY - top) <= distance
        guard (nearLeft || nearRight) && (nearBottom || nearTop) else { return frame }
        result.origin.x = nearLeft ? left : right
        result.origin.y = nearBottom ? bottom : top
        return result
    }
}

/// Ring light settings (F-06).
public enum RingWidth: String, Codable, CaseIterable, Sendable {
    case thin, medium, wide

    /// Band width as a share of the screen's shorter side, so it looks the same on any display.
    public func points(screenShortSide: CGFloat) -> CGFloat {
        let share: CGFloat = switch self {
        case .thin: 0.025
        case .medium: 0.05
        case .wide: 0.09
        }
        return (screenShortSide * share).rounded()
    }

    public var title: String {
        switch self {
        case .thin: "Thin"
        case .medium: "Medium"
        case .wide: "Wide"
        }
    }
}

public enum RingLightColor {
    /// sRGB components from cool white (warmth 0) to warm white (warmth 1, the signature #FFE8C7 and a little past).
    public static func rgb(warmth: Double) -> (red: Double, green: Double, blue: Double) {
        let t = min(max(warmth, 0), 1)
        let cool = (red: 0.93, green: 0.96, blue: 1.0)
        let warm = (red: 1.0, green: 0.87, blue: 0.70)
        return (cool.red + (warm.red - cool.red) * t,
                cool.green + (warm.green - cool.green) * t,
                cool.blue + (warm.blue - cool.blue) * t)
    }
}

/// Compare with snapshot (F-19): the compare button cycles through these.
public enum CompareMode: String, CaseIterable, Sendable {
    case off, sideBySide, overlay

    public var next: CompareMode {
        switch self {
        case .off: .sideBySide
        case .sideBySide: .overlay
        case .overlay: .off
        }
    }

    public var title: String {
        switch self {
        case .off: "Compare off"
        case .sideBySide: "Side by side"
        case .overlay: "Overlay"
        }
    }
}
