import AppKit
import EventKit
import HaloKit

/// Before-meeting preview (F-10): a minute (or 2 or 5) before an accepted event with a video link, the panel opens
/// with the meeting's name and a Join button. Off by default; reads the calendar only, never changes it.
final class CalendarWatcher {
    static let shared = CalendarWatcher()

    let store = EKEventStore()
    private var timer: Timer?
    private var shown: Set<String> = []
    private var changeObserver: Any?

    static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Turning the setting on asks for access. Returns whether access was given.
    func requestAccess() async -> Bool {
        if Self.hasAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    func configure() {
        timer?.invalidate()
        timer = nil
        guard AppModel.shared.meetingPreview, Self.hasAccess else { return }
        let newTimer = Timer(timeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { CalendarWatcher.shared.check() }
        }
        newTimer.tolerance = 5
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        if changeObserver == nil {
            changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
                MainActor.assumeIsolated { CalendarWatcher.shared.check() }
            }
        }
        check()
    }

    var calendars: [EKCalendar] {
        Self.hasAccess ? store.calendars(for: .event) : []
    }

    private func check() {
        let model = AppModel.shared
        guard model.meetingPreview, Self.hasAccess else { return }
        let now = Date()
        let lead = TimeInterval(model.meetingLead * 60)
        let chosen = Set(model.meetingCalendars)
        let calendars = chosen.isEmpty ? nil : store.calendars(for: .event).filter { chosen.contains($0.calendarIdentifier) }
        if let calendars, calendars.isEmpty { return }
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-60), end: now.addingTimeInterval(lead + 60), calendars: calendars)
        for event in store.events(matching: predicate) {
            guard let start = event.startDate, !event.isAllDay, event.status != .canceled,
                  start > now, start.timeIntervalSince(now) <= lead,
                  Self.isMine(event) else { continue }
            let key = "\(event.calendarItemIdentifier)-\(start.timeIntervalSince1970)"
            guard !shown.contains(key),
                  let link = MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]) else { continue }
            shown.insert(key)
            show(AppModel.Meeting(title: event.title ?? "Meeting", start: start, link: link))
            return
        }
    }

    /// Only events you accepted or organised (or that have no guest list).
    static func isMine(_ event: EKEvent) -> Bool {
        guard let attendees = event.attendees, !attendees.isEmpty else { return true }
        if event.organizer?.isCurrentUser == true { return true }
        return attendees.contains { $0.isCurrentUser && $0.participantStatus == .accepted }
    }

    private func show(_ meeting: AppModel.Meeting) {
        let model = AppModel.shared
        model.meeting = meeting
        let controller = PreviewController.shared
        // Never take the keyboard from what you're typing in.
        controller.open(model.surface ?? .panel, takeFocus: false)
        controller.openDrawer(.meeting)
    }

    func join() {
        guard let meeting = AppModel.shared.meeting else { return }
        NSWorkspace.shared.open(meeting.link)
        AppModel.shared.meeting = nil
        PreviewController.shared.close()
    }
}
