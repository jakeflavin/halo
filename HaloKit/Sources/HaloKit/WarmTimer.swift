import Foundation

/// Decides when the camera should run (F-02). Pure state: the caller feeds it events with the current time and asks
/// when, if ever, to stop. No clock or timers inside, so it is easy to test.
public struct WarmTimer: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Camera off.
        case off
        /// The preview is showing.
        case showing
        /// The preview closed; the camera keeps running until the deadline.
        case warm(until: Date)
    }

    public private(set) var phase: Phase = .off
    /// Seconds to stay warm after the preview closes. 0 turns staying warm off.
    public var stayWarm: TimeInterval

    public init(stayWarm: TimeInterval) {
        self.stayWarm = max(0, stayWarm)
    }

    /// The camera should be running in this phase.
    public var cameraOn: Bool {
        phase != .off
    }

    /// The preview opened. Returns true when the camera was already running (a warm open: no start needed).
    @discardableResult
    public mutating func previewOpened() -> Bool {
        let wasOn = cameraOn
        phase = .showing
        return wasOn
    }

    /// The preview closed at `now`. Returns the time the camera should stop, or nil when it should stop at once.
    @discardableResult
    public mutating func previewClosed(at now: Date) -> Date? {
        guard phase == .showing else { return nil }
        guard stayWarm > 0 else {
            phase = .off
            return nil
        }
        let deadline = now.addingTimeInterval(stayWarm)
        phase = .warm(until: deadline)
        return deadline
    }

    /// A timer fired at `now`. Returns true when the camera should stop now.
    public mutating func tick(at now: Date) -> Bool {
        if case .warm(let deadline) = phase, now >= deadline {
            phase = .off
            return true
        }
        return false
    }

    /// The Mac slept, locked, or the camera was taken: stop at once, whatever the phase.
    public mutating func forceOff() {
        phase = .off
    }
}
