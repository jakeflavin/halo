import Foundation
import os

/// Speed measurements (F-02, F-15, TESTING.md). Signpost intervals show in Instruments (Points of Interest);
/// each result is also logged in milliseconds so `log stream --predicate 'subsystem == "com.jakeflavin.halo"'` reads it.
nonisolated enum Speed {
    static let log = Logger(subsystem: "com.jakeflavin.halo", category: "speed")
    static let signposter = OSSignposter(subsystem: "com.jakeflavin.halo", category: .pointsOfInterest)

    /// One open of the preview, from the click to the first live frame.
    final class OpenMeasure: @unchecked Sendable {
        let start = DispatchTime.now()
        let warm: Bool
        private let state: OSSignpostIntervalState
        private var panelLogged = false
        private var frameLogged = false
        private let lock = NSLock()

        init(warm: Bool) {
            self.warm = warm
            state = Speed.signposter.beginInterval("Open", id: Speed.signposter.makeSignpostID(), "\(warm ? "warm" : "cold")")
        }

        private func ms() -> Double {
            Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
        }

        func panelVisible() {
            lock.lock(); defer { lock.unlock() }
            guard !panelLogged else { return }
            panelLogged = true
            Speed.signposter.emitEvent("PanelVisible")
            Speed.log.info("panel visible \(self.ms(), format: .fixed(precision: 1)) ms")
        }

        func firstFrame() {
            lock.lock(); defer { lock.unlock() }
            guard !frameLogged else { return }
            frameLogged = true
            Speed.signposter.endInterval("Open", state)
            Speed.log.info("first frame \(self.warm ? "warm" : "cold", privacy: .public) \(self.ms(), format: .fixed(precision: 1)) ms")
        }
    }
}
