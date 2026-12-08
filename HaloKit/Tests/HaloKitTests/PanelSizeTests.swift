import CoreGraphics
import Testing
@testable import HaloKit

struct PanelSizeTests {
    let ratio: CGFloat = 1.5

    @Test func bottomFollowsHeight() {
        #expect(PanelSize.width(dragging: .bottom, from: 360, dx: 50, dy: 40, ratio: ratio) == 420)
        #expect(PanelSize.width(dragging: .bottom, from: 360, dx: 0, dy: -20, ratio: ratio) == 330)
    }

    @Test func sidesMoveTwiceTheDragBecauseThePanelStaysCentred() {
        #expect(PanelSize.width(dragging: .right, from: 360, dx: 30, dy: 99, ratio: ratio) == 420)
        #expect(PanelSize.width(dragging: .left, from: 360, dx: -30, dy: 0, ratio: ratio) == 420)
        #expect(PanelSize.width(dragging: .left, from: 360, dx: 30, dy: 0, ratio: ratio) == 300)
    }

    @Test func cornerFollowsTheLargerDrag() {
        // Height says +60, side says +20: height wins.
        #expect(PanelSize.width(dragging: .bottomRight, from: 360, dx: 10, dy: 40, ratio: ratio) == 420)
        // Side says +100, height says +15: side wins.
        #expect(PanelSize.width(dragging: .bottomLeft, from: 360, dx: -50, dy: 10, ratio: ratio) == 460)
    }

    @Test func staysInRange() {
        #expect(PanelSize.width(dragging: .bottom, from: 360, dx: 0, dy: 2000, ratio: ratio) == Tuning.panelWidthRange.upperBound)
        #expect(PanelSize.width(dragging: .right, from: 360, dx: -500, dy: 0, ratio: ratio) == Tuning.panelWidthRange.lowerBound)
    }

    @Test func keyStepsStopAtTheLimits() {
        #expect(PanelSize.stepped(360, bigger: true) == 360 + Tuning.sizeStep)
        #expect(PanelSize.stepped(360, bigger: false) == 360 - Tuning.sizeStep)
        #expect(PanelSize.stepped(Tuning.panelWidthRange.upperBound - 5, bigger: true) == Tuning.panelWidthRange.upperBound)
        #expect(PanelSize.stepped(Tuning.panelWidthRange.lowerBound, bigger: false) == Tuning.panelWidthRange.lowerBound)
    }
}
