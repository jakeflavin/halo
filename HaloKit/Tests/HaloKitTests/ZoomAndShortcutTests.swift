import CoreGraphics
import Testing
@testable import HaloKit

@Suite struct ZoomTests {
    let size = CGSize(width: 360, height: 240)

    @Test func clampsToRange() {
        var z = ZoomState()
        z.setScale(10, viewSize: size)
        #expect(z.scale == 5)
        z.setScale(0.2, viewSize: size)
        #expect(z.scale == 1)
        #expect(z.offset == .zero)
    }

    @Test func pictureAlwaysCoversView() {
        var z = ZoomState()
        z.setScale(2, viewSize: size)
        z.pan(by: CGPoint(x: 10_000, y: -10_000), viewSize: size)
        #expect(z.offset.x == 180)   // (360*2-360)/2
        #expect(z.offset.y == -120)  // (240*2-240)/2
    }

    @Test func doubleClickTogglesAndCentresSpot() {
        var z = ZoomState()
        z.toggle(at: CGPoint(x: 20, y: 10), viewSize: size)
        #expect(z.scale == 3)
        #expect(z.offset == CGPoint(x: -60, y: -30))
        z.toggle(at: .zero, viewSize: size)
        #expect(z.scale == 1)
        #expect(z.offset == .zero)
    }

    @Test func panDoesNothingAt1x() {
        var z = ZoomState()
        z.pan(by: CGPoint(x: 50, y: 50), viewSize: size)
        #expect(z.offset == .zero)
    }

    @Test func anchoredZoomKeepsPointStill() {
        var z = ZoomState()
        let anchor = CGPoint(x: 40, y: 20)
        z.setScale(2, anchor: anchor, viewSize: size)
        // The picture point under the anchor at 1× was anchor itself; at 2× it maps to offset + anchor*2.
        #expect(z.offset.x + anchor.x * 2 == anchor.x)
        #expect(z.offset.y + anchor.y * 2 == anchor.y)
    }

    @Test func labels() {
        var z = ZoomState()
        #expect(z.label == "1×")
        z.setScale(2.5, viewSize: size)
        #expect(z.label == "2.5×")
        z.setScale(3, viewSize: size)
        #expect(z.label == "3×")
    }
}

@Suite struct ShortcutTests {
    @Test func defaultIsOptionBacktick() {
        let s = Shortcut.defaultPreview
        #expect(s.display(keyName: Shortcut.keyName(for: s.keyCode, character: nil)) == "⌥`")
        #expect(s.isUsable)
    }

    @Test func modifierOrder() {
        let s = Shortcut(keyCode: 0, modifiers: Shortcut.commandKey | Shortcut.controlKey | Shortcut.optionKey | Shortcut.shiftKey)
        #expect(s.display(keyName: "A") == "⌃⌥⇧⌘A")
    }

    @Test func plainKeysAreRefused() {
        #expect(Shortcut(keyCode: 0, modifiers: Shortcut.shiftKey).isUsable == false)
    }
}
