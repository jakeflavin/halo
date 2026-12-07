import Foundation
import Testing
@testable import HaloKit

@Suite struct WarmTimerTests {
    let t0 = Date(timeIntervalSince1970: 1000)

    @Test func coldOpenThenWarmReopen() {
        var w = WarmTimer(stayWarm: 30)
        #expect(w.previewOpened() == false)
        #expect(w.previewClosed(at: t0) == t0.addingTimeInterval(30))
        #expect(w.cameraOn)
        #expect(w.tick(at: t0.addingTimeInterval(10)) == false)
        #expect(w.previewOpened() == true) // still warm: instant
        #expect(w.phase == .showing)
    }

    @Test func stopsAtDeadline() {
        var w = WarmTimer(stayWarm: 30)
        w.previewOpened()
        w.previewClosed(at: t0)
        #expect(w.tick(at: t0.addingTimeInterval(29.9)) == false)
        #expect(w.tick(at: t0.addingTimeInterval(30)) == true)
        #expect(w.cameraOn == false)
    }

    @Test func offMeansStopAtOnce() {
        var w = WarmTimer(stayWarm: 0)
        w.previewOpened()
        #expect(w.previewClosed(at: t0) == nil)
        #expect(w.cameraOn == false)
    }

    @Test func sleepForcesOff() {
        var w = WarmTimer(stayWarm: 120)
        w.previewOpened()
        w.previewClosed(at: t0)
        w.forceOff()
        #expect(w.cameraOn == false)
        #expect(w.previewOpened() == false)
    }

    @Test func closeWhenNotShowingIsIgnored() {
        var w = WarmTimer(stayWarm: 30)
        #expect(w.previewClosed(at: t0) == nil)
        #expect(w.phase == .off)
    }
}
