import CoreGraphics
import Foundation

/// One framing hint (F-08). Directions are for the person, worked out from the camera's own (unmirrored) view.
public enum FramingHint: String, Sendable, CaseIterable {
    case moveUp, moveDown, moveLeft, moveRight, moveBack, moveCloser

    public var text: String {
        switch self {
        case .moveUp: "Move up a little"
        case .moveDown: "Move down a little"
        case .moveLeft: "Move left"
        case .moveRight: "Move right"
        case .moveBack: "Move back a little"
        case .moveCloser: "Move closer"
        }
    }
}

public enum Framing {
    /// The hint for a face rectangle in normalised camera coordinates (Vision's: origin bottom left, 0...1),
    /// or nil when framing is fine or there is no face. Size first, then height, then side to side.
    public static func hint(face: CGRect?) -> FramingHint? {
        guard let face, face.width > 0, face.height > 0 else { return nil }
        if face.height > Tuning.faceTooBig { return .moveBack }
        if face.height < Tuning.faceTooSmall { return .moveCloser }
        // Eyes sit a little above the face's middle; aim for them near the upper third line.
        let eyes = face.minY + face.height * 0.6
        if face.maxY > 0.98 || eyes > Tuning.eyeLine + Tuning.eyeLineSlack { return .moveDown }
        if eyes < Tuning.eyeLine - Tuning.eyeLineSlack * 2 { return .moveUp }
        // A face on the left of the camera's picture is on the person's right: they move to their left.
        if face.midX < 0.5 - Tuning.centreSlack { return .moveLeft }
        if face.midX > 0.5 + Tuning.centreSlack { return .moveRight }
        return nil
    }
}

/// One light hint (F-09).
public enum LightHint: String, Sendable, CaseIterable {
    case tooDark, backlit, uneven

    public var text: String {
        switch self {
        case .tooDark: "Too dark. Turn on a light or use the ring light."
        case .backlit: "Bright light behind you. Face the window or close the blind."
        case .uneven: "Light is uneven on your face."
        }
    }
}

/// Brightness measures from one check frame, each 0 (black) to 1 (white).
public struct LightSample: Sendable, Equatable {
    public var face: Double?
    public var background: Double
    /// Left and right halves of the face, when there is one.
    public var faceLeft: Double?
    public var faceRight: Double?

    public init(face: Double?, background: Double, faceLeft: Double? = nil, faceRight: Double? = nil) {
        self.face = face
        self.background = background
        self.faceLeft = faceLeft
        self.faceRight = faceRight
    }
}

public enum Light {
    public static func hint(_ sample: LightSample) -> LightHint? {
        let subject = sample.face ?? sample.background
        if subject < Tuning.tooDark { return .tooDark }
        if let face = sample.face, sample.background - face > Tuning.backlitGap { return .backlit }
        if let left = sample.faceLeft, let right = sample.faceRight, let face = sample.face, face > 0,
           abs(left - right) / face > Tuning.unevenShare {
            return .uneven
        }
        return nil
    }

    /// Rec. 601 luma of 8-bit BGRA, 0...1.
    public static func luma(blue: UInt8, green: UInt8, red: UInt8) -> Double {
        (0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue)) / 255
    }
}

/// Holds a hint back until it has lasted `delay` seconds, so hints don't flicker while you move (F-08, F-09).
/// A fine reading clears the hint at once.
public struct HintDebouncer<Hint: Equatable & Sendable>: Sendable {
    public private(set) var shown: Hint?
    private var candidate: Hint?
    private var since: Date?
    public let delay: TimeInterval

    public init(delay: TimeInterval = Tuning.hintDelay) {
        self.delay = delay
    }

    /// Feeds one reading; returns the hint to show now.
    @discardableResult
    public mutating func feed(_ hint: Hint?, at now: Date) -> Hint? {
        guard let hint else {
            candidate = nil
            since = nil
            shown = nil
            return nil
        }
        if hint != candidate {
            candidate = hint
            since = now
        }
        if let since, now.timeIntervalSince(since) >= delay {
            shown = hint
        }
        return shown
    }
}

/// Finds a video call link in an event's URL, location or notes (F-10).
public enum MeetingLink {
    private static let pattern = try! NSRegularExpression(
        pattern: #"https?://(?:[a-z0-9-]+\.)*(?:zoom\.us/(?:j|my|w)/[^\s<>"]+|meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s<>"]*|teams\.microsoft\.com/l/meetup-join/[^\s<>"]+|teams\.live\.com/meet/[^\s<>"]+|[a-z0-9-]+\.webex\.com/[^\s<>"]+|facetime\.apple\.com/join[^\s<>"]*)"#,
        options: [.caseInsensitive]
    )

    public static func find(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            if let match = pattern.firstMatch(in: text, range: range), let swiftRange = Range(match.range, in: text) {
                var link = String(text[swiftRange])
                while let last = link.last, ".,;)>]".contains(last) { link.removeLast() }
                if let url = URL(string: link) { return url }
            }
        }
        return nil
    }

    /// Lead times offered in Settings, in minutes.
    public static let leadChoices = [1, 2, 5]
}

/// Mic check (F-16).
public enum MicHint: String, Sendable {
    case muted, silent

    public var text: String {
        switch self {
        case .muted: "Your mic is muted."
        case .silent: "This mic hears nothing. Pick another input."
        }
    }
}

/// Notices a mic that hears nothing at all (digital silence) for `Tuning.micSilentSeconds`.
/// Quiet rooms still have noise above the floor, so they never count.
public struct MicSilence: Sendable {
    private var silentSince: Date?

    public init() {}

    /// Feeds one level in dBFS; returns true when the mic has been silent long enough.
    @discardableResult
    public mutating func feed(decibels: Float, at now: Date) -> Bool {
        if decibels > Tuning.micSilenceFloor {
            silentSince = nil
            return false
        }
        if silentSince == nil { silentSince = now }
        return now.timeIntervalSince(silentSince!) >= Tuning.micSilentSeconds
    }

    /// The meter's fill, 0...1, from dBFS (−60 dB and below is empty).
    public static func meterLevel(decibels: Float) -> Double {
        Double(min(max((decibels + 60) / 60, 0), 1))
    }
}
