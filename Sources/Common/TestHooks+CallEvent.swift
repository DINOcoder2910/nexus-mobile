import EventKit
import NexusCore

extension TestHooks {
    static let callTitle = "Maths help call"

    /// `-NexusTestCallEvent`: one event today with a video link, on the simulator's own calendar (UITests/HoldMenuTests). It starts in
    /// the next hour, so the hours open near it. One left by an earlier test goes first.
    static func callEvent() {
        let cal = AppServices.calendar
        // the clock's date, as the Calendar shows it: the app's day (Days.today) is still yesterday's until 4 am
        guard cal.canRead, let home = cal.newEventCalendar, let day = Days.date(Days.iso(Date())) else { return }
        let old = cal.ek.predicateForEvents(withStart: day.addingTimeInterval(-3 * 86400), end: day.addingTimeInterval(3 * 86400), calendars: nil)
        for e in cal.ek.events(matching: old) where e.title == callTitle { try? cal.ek.remove(e, span: .thisEvent, commit: false) }
        let hour = min(22, Calendar.current.component(.hour, from: Date()) + 1)
        let e = EKEvent(eventStore: cal.ek)
        e.calendar = home
        e.title = callTitle
        e.location = "Online"
        e.notes = "Join: https://meet.google.com/abc-defg-hij"
        e.startDate = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        e.endDate = e.startDate.addingTimeInterval(3000)
        try? cal.ek.save(e, span: .thisEvent, commit: false)
        try? cal.ek.commit()
        cal.reloadCalendars()
    }
}
