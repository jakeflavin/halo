import CoreGraphics
import Foundation
import Testing
@testable import HaloKit

struct FramingTests {
    @Test func goodFrameHasNoHint() {
        #expect(Framing.hint(face: CGRect(x: 0.38, y: 0.42, width: 0.24, height: 0.34)) == nil)
    }

    @Test func noFaceNoHint() {
        #expect(Framing.hint(face: nil) == nil)
    }

    @Test func tooCloseAndTooFar() {
        #expect(Framing.hint(face: CGRect(x: 0.2, y: 0.1, width: 0.6, height: 0.8)) == .moveBack)
        #expect(Framing.hint(face: CGRect(x: 0.45, y: 0.55, width: 0.08, height: 0.1)) == .moveCloser)
    }

    @Test func tooLowAndTooHigh() {
        #expect(Framing.hint(face: CGRect(x: 0.38, y: 0.05, width: 0.24, height: 0.3)) == .moveUp)
        #expect(Framing.hint(face: CGRect(x: 0.38, y: 0.68, width: 0.24, height: 0.3)) == .moveDown)
    }

    @Test func sideToSide() {
        #expect(Framing.hint(face: CGRect(x: 0.05, y: 0.42, width: 0.24, height: 0.34)) == .moveLeft)
        #expect(Framing.hint(face: CGRect(x: 0.7, y: 0.42, width: 0.24, height: 0.34)) == .moveRight)
    }
}

struct LightTests {
    @Test func dark() {
        #expect(Light.hint(LightSample(face: 0.1, background: 0.1)) == .tooDark)
        #expect(Light.hint(LightSample(face: nil, background: 0.1)) == .tooDark)
    }

    @Test func backlit() {
        #expect(Light.hint(LightSample(face: 0.35, background: 0.8)) == .backlit)
    }

    @Test func uneven() {
        #expect(Light.hint(LightSample(face: 0.5, background: 0.5, faceLeft: 0.75, faceRight: 0.25)) == .uneven)
    }

    @Test func fine() {
        #expect(Light.hint(LightSample(face: 0.55, background: 0.5, faceLeft: 0.56, faceRight: 0.52)) == nil)
    }

    @Test func lumaRange() {
        #expect(Light.luma(blue: 255, green: 255, red: 255) > 0.999)
        #expect(Light.luma(blue: 0, green: 0, red: 0) == 0)
    }
}

struct DebouncerTests {
    @Test func waitsBeforeShowing() {
        var d = HintDebouncer<FramingHint>(delay: 1)
        let t = Date(timeIntervalSince1970: 0)
        let r1 = d.feed(.moveUp, at: t)
        #expect(r1 == nil)
        let r2 = d.feed(.moveUp, at: t.addingTimeInterval(0.5))
        #expect(r2 == nil)
        let r3 = d.feed(.moveUp, at: t.addingTimeInterval(1.1))
        #expect(r3 == .moveUp)
    }

    @Test func changeRestartsWait() {
        var d = HintDebouncer<FramingHint>(delay: 1)
        let t = Date(timeIntervalSince1970: 0)
        d.feed(.moveUp, at: t)
        d.feed(.moveLeft, at: t.addingTimeInterval(0.9))
        let r4 = d.feed(.moveLeft, at: t.addingTimeInterval(1.5))
        #expect(r4 == nil)
        let r5 = d.feed(.moveLeft, at: t.addingTimeInterval(2))
        #expect(r5 == .moveLeft)
    }

    @Test func fineClearsAtOnce() {
        var d = HintDebouncer<FramingHint>(delay: 1)
        let t = Date(timeIntervalSince1970: 0)
        d.feed(.moveUp, at: t)
        d.feed(.moveUp, at: t.addingTimeInterval(2))
        let r6 = d.feed(nil, at: t.addingTimeInterval(2.1))
        #expect(r6 == nil)
    }
}

struct MeetingLinkTests {
    @Test func findsCommonLinks() {
        #expect(MeetingLink.find(in: ["Join: https://us02web.zoom.us/j/123456789?pwd=abc."])?.host == "us02web.zoom.us")
        #expect(MeetingLink.find(in: [nil, "https://meet.google.com/abc-defg-hij"])?.absoluteString == "https://meet.google.com/abc-defg-hij")
        #expect(MeetingLink.find(in: ["<https://teams.microsoft.com/l/meetup-join/19%3ameeting>"]) != nil)
        #expect(MeetingLink.find(in: ["https://acme.webex.com/meet/pat"]) != nil)
        #expect(MeetingLink.find(in: ["https://facetime.apple.com/join#v=1&p=xyz"]) != nil)
    }

    @Test func ignoresOtherLinks() {
        #expect(MeetingLink.find(in: ["https://example.com/zoom.us", "Lunch at noon"]) == nil)
    }
}

struct MicTests {
    @Test func silenceNeedsTime() {
        var m = MicSilence()
        let t = Date(timeIntervalSince1970: 0)
        let r7 = m.feed(decibels: -120, at: t)
        #expect(!r7)
        let r8 = m.feed(decibels: -120, at: t.addingTimeInterval(4))
        #expect(!r8)
        let r9 = m.feed(decibels: -120, at: t.addingTimeInterval(5.1))
        #expect(r9)
    }

    @Test func quietRoomIsNotSilence() {
        var m = MicSilence()
        let t = Date(timeIntervalSince1970: 0)
        m.feed(decibels: -70, at: t)
        let r10 = m.feed(decibels: -70, at: t.addingTimeInterval(10))
        #expect(!r10)
    }

    @Test func meter() {
        #expect(MicSilence.meterLevel(decibels: -80) == 0)
        #expect(MicSilence.meterLevel(decibels: 0) == 1)
    }
}
