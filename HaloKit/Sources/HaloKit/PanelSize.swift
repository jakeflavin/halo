import CoreGraphics

/// Resizing the menu bar panel (F-01). The panel keeps the camera's shape and stays centred under the menu bar icon,
/// so every edge and corner works out a new width.
public enum PanelSize {
    /// The edge or corner being dragged.
    public enum Edge: Sendable, CaseIterable {
        case bottom, left, right, bottomLeft, bottomRight
    }

    /// The new video width after dragging `edge` by `dx`, `dy` points from where the drag started.
    /// `dy` is positive downward. The panel grows on both sides of its centre, so a side moves by half the width change:
    /// the width changes by twice the drag to keep the edge under the pointer. A corner follows whichever drag is larger.
    public static func width(dragging edge: Edge, from startWidth: CGFloat, dx: CGFloat, dy: CGFloat,
                             ratio: CGFloat = Tuning.panelVideoSize.width / Tuning.panelVideoSize.height,
                             range: ClosedRange<CGFloat> = Tuning.panelWidthRange) -> CGFloat {
        let byHeight = startWidth + dy * ratio
        let bySide: CGFloat = switch edge {
        case .left, .bottomLeft: startWidth - 2 * dx
        case .right, .bottomRight: startWidth + 2 * dx
        case .bottom: startWidth
        }
        let width: CGFloat = switch edge {
        case .bottom: byHeight
        case .left, .right: bySide
        case .bottomLeft, .bottomRight: abs(byHeight - startWidth) > abs(bySide - startWidth) ? byHeight : bySide
        }
        return clamp(width, to: range)
    }

    /// One ⌘+ or ⌘− step from `width`.
    public static func stepped(_ width: CGFloat, bigger: Bool, step: CGFloat = Tuning.sizeStep,
                               range: ClosedRange<CGFloat> = Tuning.panelWidthRange) -> CGFloat {
        clamp(width + (bigger ? step : -step), to: range)
    }

    static func clamp(_ width: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(width, range.lowerBound), range.upperBound).rounded()
    }
}
