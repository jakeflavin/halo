import CoreGraphics
import Foundation
import Testing
@testable import HaloKit

struct CaptureTests {
    @Test func clipTimeStates() {
        #expect(ClipTime.state(elapsed: 10) == .fine)
        #expect(ClipTime.state(elapsed: 4 * 60 + 31) == .nearEnd)
        #expect(ClipTime.state(elapsed: 300) == .over)
    }

    @Test func timecodes() {
        #expect(Timecode.short(42.9) == "0:42")
        #expect(Timecode.short(3725) == "1:02:05")
        #expect(Timecode.vtt(62.5) == "00:01:02.500")
    }

    @Test func transcriptGroupsByPause() {
        let pieces = [
            SpeechPiece(text: "Hello", start: 0, duration: 0.4),
            SpeechPiece(text: "there", start: 0.5, duration: 0.4),
            SpeechPiece(text: "Next", start: 2.5, duration: 0.3),
        ]
        let transcript = Transcript(pieces: pieces)
        #expect(transcript.lines.count == 2)
        #expect(transcript.lines[0].text == "Hello there")
        #expect(transcript.timedText == "[0:00] Hello there\n[0:02] Next")
        #expect(transcript.vtt.hasPrefix("WEBVTT\n\n00:00:00.000 --> 00:00:00.900\nHello there\n"))
    }

    @Test func transcriptSplitsLongLines() {
        let pieces = (0..<20).map { SpeechPiece(text: "w\($0)", start: Double($0) * 0.5, duration: 0.4) }
        let transcript = Transcript(pieces: pieces)
        #expect(transcript.lines.count >= 2)
        #expect(transcript.lines.allSatisfy { $0.end - $0.start <= Transcript.maxLineSeconds })
    }

    @Test func keyFramesTopUpAndSpread() {
        let still = KeyFrames.pick(samples: [], duration: 60)
        #expect(still.count == 4)
        #expect(still.first! < 1)
        let changes = [(time: 10.0, change: 0.9), (time: 10.5, change: 0.8), (time: 40.0, change: 0.5)]
        let picked = KeyFrames.pick(samples: changes, duration: 60)
        #expect(picked.contains(10) && picked.contains(40) && !picked.contains(10.5))
        #expect(picked.count >= 4 && picked.count <= 8)
        #expect(picked == picked.sorted())
    }

    @Test func shortClipsGetFewerFrames() {
        #expect(KeyFrames.pick(samples: [], duration: 1.8).count == 1)
        #expect(KeyFrames.pick(samples: [], duration: 5).count == 2)
    }

    @Test func vttRoundTrip() {
        let transcript = Transcript(pieces: [
            SpeechPiece(text: "Hello", start: 0, duration: 0.4),
            SpeechPiece(text: "Next", start: 62.5, duration: 0.5),
        ])
        // Cues last at least 0.5 s in the file, so compare text and start times.
        let back = Transcript(vtt: transcript.vtt)
        #expect(back.lines.map(\.text) == transcript.lines.map(\.text))
        #expect(back.lines.map(\.start) == transcript.lines.map(\.start))
        #expect(Timecode.seconds(vtt: "01:02.500") == 62.5)
    }

    @Test func gifPlan() {
        #expect(GIFPlan.frameTimes(start: 2, end: 3).count == 15)
        #expect(GIFPlan.frameTimes(start: 0, end: 60).count == 300)
        #expect(GIFPlan.size(for: CGSize(width: 1920, height: 1080)) == CGSize(width: 640, height: 360))
        #expect(GIFPlan.size(for: CGSize(width: 320, height: 214)) == CGSize(width: 320, height: 214))
    }
}
