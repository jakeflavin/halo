import CoreGraphics
import Testing
@testable import HaloKit

struct MirrorTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)

    @Test func snapsIntoNearCorner() {
        let frame = CGRect(x: 20, y: 30, width: 300, height: 200)
        let snapped = CornerSnap.snapped(frame, in: screen)
        #expect(snapped.origin == CGPoint(x: 16, y: 16))
    }

    @Test func snapsTopRight() {
        let frame = CGRect(x: 1440 - 300 - 30, y: 875 - 200 - 10, width: 300, height: 200)
        let snapped = CornerSnap.snapped(frame, in: screen)
        #expect(snapped.origin == CGPoint(x: 1440 - 16 - 300, y: 875 - 16 - 200))
    }

    @Test func leavesMiddleAlone() {
        let frame = CGRect(x: 500, y: 300, width: 300, height: 200)
        #expect(CornerSnap.snapped(frame, in: screen) == frame)
    }

    @Test func nearOneEdgeOnlyDoesNotSnap() {
        let frame = CGRect(x: 20, y: 300, width: 300, height: 200)
        #expect(CornerSnap.snapped(frame, in: screen) == frame)
    }

    @Test func ringWarmthEnds() {
        let cool = RingLightColor.rgb(warmth: 0)
        let warm = RingLightColor.rgb(warmth: 1)
        #expect(cool.blue > cool.red)
        #expect(warm.red > warm.blue)
        #expect(RingLightColor.rgb(warmth: 3) == warm)
    }

    @Test func ringWidthsGrow() {
        let thin = RingWidth.thin.points(screenShortSide: 900)
        let wide = RingWidth.wide.points(screenShortSide: 900)
        #expect(thin < RingWidth.medium.points(screenShortSide: 900))
        #expect(wide > 60)
    }

    @Test func compareCycles() {
        #expect(CompareMode.off.next == .sideBySide)
        #expect(CompareMode.sideBySide.next == .overlay)
        #expect(CompareMode.overlay.next == .off)
    }

    @Test func circleIsSquare() {
        #expect(MirrorShape.circle.aspectRatio == 1)
        #expect(MirrorShape.rectangle.aspectRatio == 1.5)
    }
}
