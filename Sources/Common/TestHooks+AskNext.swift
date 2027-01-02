import EventKit
import NexusCore

extension TestHooks {
    static let askMeeting = "Check-in with Ms Lee"

    /// `-NexusTestAskNext`: Ms Lee's page as `-NexusTestPerson` makes it, two things to ask her, and two meetings with her on the
    /// simulator's own calendar, tomorrow and three days on (UITests/AskNextTests). What an earlier test left goes first.
    static func askNext(_ store: NexusStore) {
        person(store)
        for t in store.snapshot.tasks.values where t.ask != nil { store.delete(t) }
        store.addAsk("Ask Ms Lee about the portfolio", who: "Ms Lee", workstream: "ms-lee")
        store.addAsk("Blood drive sign-up sheet", who: "Ms Lee", workstream: "ms-lee")
        store.toast = nil
        let cal = AppServices.calendar
        guard cal.canRead, let home = cal.newEventCalendar, let day = Days.date(Days.iso(Date())) else { return }
        let old = cal.ek.predicateForEvents(withStart: day.addingTimeInterval(-3 * 86400), end: day.addingTimeInterval(7 * 86400), calendars: nil)
        for e in cal.ek.events(matching: old) where e.title == askMeeting { try? cal.ek.remove(e, span: .thisEvent, commit: false) }
        for ahead in [1, 3] {
            let e = EKEvent(eventStore: cal.ek)
            e.calendar = home
            e.title = askMeeting
            let on: Date = Calendar.current.date(byAdding: .day, value: ahead, to: day) ?? day
            e.startDate = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: on) ?? on
            e.endDate = e.startDate.addingTimeInterval(1800)
            try? cal.ek.save(e, span: .thisEvent, commit: false)
        }
        try? cal.ek.commit()
        cal.reloadCalendars()
    }
}
