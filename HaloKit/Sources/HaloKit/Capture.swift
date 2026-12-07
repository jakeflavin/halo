import Foundation

/// Where a recording is against its length limit (F-20).
public enum ClipTime: Equatable, Sendable {
    case fine, nearEnd, over

    public static func state(elapsed: TimeInterval) -> ClipTime {
        if elapsed >= Tuning.maxClipSeconds { return .over }
        if elapsed >= Tuning.clipWarningSeconds { return .nearEnd }
        return .fine
    }
}

/// Times as people read them and as caption files need them.
public enum Timecode {
    /// "0:42", "4:30", "1:02:05".
    public static func short(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// WebVTT: "00:01:02.500".
    public static func vtt(_ seconds: TimeInterval) -> String {
        let ms = max(0, Int((seconds * 1000).rounded()))
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
    }
}

/// One timed piece of speech: a word or a few words from the recognizer.
public struct SpeechPiece: Equatable, Sendable {
    public var text: String
    public var start: TimeInterval
    public var duration: TimeInterval

    public init(text: String, start: TimeInterval, duration: TimeInterval) {
        self.text = text
        self.start = start
        self.duration = duration
    }

    public var end: TimeInterval { start + duration }
}

/// A transcript as caption lines (F-22).
public struct Transcript: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var start: TimeInterval
        public var end: TimeInterval
        public var text: String
    }

    public var lines: [Line]

    /// Longest caption line, and the pause that starts a new one.
    public static let maxLineSeconds: TimeInterval = 6
    public static let pauseSeconds: TimeInterval = 0.8

    public init(lines: [Line]) {
        self.lines = lines
    }

    /// Groups recognizer pieces into readable lines: a new line after a pause or when one gets long.
    public init(pieces: [SpeechPiece]) {
        var lines: [Line] = []
        for piece in pieces where !piece.text.trimmingCharacters(in: .whitespaces).isEmpty {
            if var last = lines.last,
               piece.start - last.end < Self.pauseSeconds,
               piece.end - last.start <= Self.maxLineSeconds {
                last.text += " " + piece.text
                last.end = piece.end
                lines[lines.count - 1] = last
            } else {
                lines.append(Line(start: piece.start, end: piece.end, text: piece.text))
            }
        }
        self.lines = lines
    }

    public var isEmpty: Bool { lines.isEmpty }

    /// Plain text, one line per caption line.
    public var plainText: String {
        lines.map(\.text).joined(separator: "\n")
    }

    /// The same, each line with its start time: "[0:05] text". What Copy for AI copies.
    public var timedText: String {
        lines.map { "[\(Timecode.short($0.start))] \($0.text)" }.joined(separator: "\n")
    }

    /// A WebVTT caption file.
    public var vtt: String {
        var out = "WEBVTT\n"
        for line in lines {
            out += "\n\(Timecode.vtt(line.start)) --> \(Timecode.vtt(max(line.end, line.start + 0.5)))\n\(line.text)\n"
        }
        return out
    }
}

/// Picks the moments to show an AI from a recording (F-22): the start, then the biggest scene changes, spread out,
/// topped up with evenly spaced moments when the recording barely changes.
public enum KeyFrames {
    /// `samples` are (time, how different that frame is from the one before, 0...1).
    public static func pick(samples: [(time: TimeInterval, change: Double)], duration: TimeInterval,
                            range: ClosedRange<Int> = Tuning.keyFrameRange) -> [TimeInterval] {
        guard duration > 0 else { return [0] }
        let gap = duration / Double(range.upperBound + 2)
        var picked: [TimeInterval] = [min(0.1, duration / 2)]
        func farEnough(_ t: TimeInterval) -> Bool { picked.allSatisfy { abs($0 - t) >= gap } }

        for sample in samples.sorted(by: { $0.change > $1.change }) where sample.change >= 0.12 {
            guard picked.count < range.upperBound else { break }
            if farEnough(sample.time) { picked.append(sample.time) }
        }
        var step = 1
        // A few seconds don't need four pictures: about one per 2 s, at least one.
        let wanted = min(range.lowerBound, max(1, Int(duration / 2)))
        while picked.count < wanted, step < 64 {
            // Even spacing, coarse first, so the fill-ins spread across the whole recording.
            for i in 1..<(step * 2) where picked.count < wanted {
                let t = duration * Double(i) / Double(step * 2)
                if t < duration, farEnough(t) { picked.append(t) }
            }
            step *= 2
        }
        return picked.sorted()
    }
}

/// The frames of a GIF made from a stretch of a recording (F-23).
public enum GIFPlan {
    /// Frame times from `start`, capped at `Tuning.maxGIFSeconds`, at `Tuning.gifFPS`.
    public static func frameTimes(start: TimeInterval, end: TimeInterval) -> [TimeInterval] {
        let length = min(max(0, end - start), Tuning.maxGIFSeconds)
        let count = max(1, Int((length * Tuning.gifFPS).rounded(.down)))
        return (0..<count).map { start + Double($0) / Tuning.gifFPS }
    }

    /// Output size: `Tuning.gifWidth` wide (never upscaled), height to match, even numbers.
    public static func size(for source: CGSize) -> CGSize {
        guard source.width > 0, source.height > 0 else { return .zero }
        let width = min(Tuning.gifWidth, source.width)
        let height = (source.height * width / source.width / 2).rounded() * 2
        return CGSize(width: (width / 2).rounded() * 2, height: height)
    }
}

extension Transcript {
    /// Reads back a WebVTT file Halo wrote (F-24 reads transcripts of earlier recordings).
    public init(vtt text: String) {
        var lines: [Line] = []
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let rows = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timing = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = rows[timing].components(separatedBy: "-->").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, let start = Timecode.seconds(vtt: parts[0]), let end = Timecode.seconds(vtt: parts[1]) else { continue }
            let body = rows[(timing + 1)...].joined(separator: " ")
            if !body.isEmpty { lines.append(Line(start: start, end: end, text: body)) }
        }
        self.init(lines: lines)
    }
}

extension Timecode {
    /// "00:01:02.500" or "01:02.500" back to seconds.
    public static func seconds(vtt: String) -> TimeInterval? {
        let parts = vtt.split(separator: ":").map(String.init)
        guard (2...3).contains(parts.count), let last = Double(parts[parts.count - 1]) else { return nil }
        let numbers = parts.dropLast().compactMap { Double($0) }
        guard numbers.count == parts.count - 1 else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 } * 60 + last
    }
}
