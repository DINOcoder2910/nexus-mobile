import XCTest
@testable import NexusCore

/// Snooze and Send later through the G14 (MailTimes.swift, MailBox's snoozed/outbox): the choices, labels and Scheduled rows.
final class MailTimesTests: XCTestCase {
    private func cal() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        cal().date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testSnoozeChoicesOnAThursdayAfternoon() {
        // Thursday 3 Dec 2026, 2:20 pm
        let now = at(2026, 12, 3, 14, 20)
        let c = MailTimes.snooze(now: now, calendar: cal())
        XCTAssertEqual(c.map(\.id), ["later", "evening", "tomorrow", "weekend", "week"])
        XCTAssertEqual(c[0].at, at(2026, 12, 3, 17))
        XCTAssertEqual(c[1].at, at(2026, 12, 3, 18))
        XCTAssertEqual(c[2].at, at(2026, 12, 4, 8))
        XCTAssertEqual(c[3].at, at(2026, 12, 5, 9))
        XCTAssertEqual(c[4].at, at(2026, 12, 7, 8))
    }

    func testLateOnAFridayThereIsNoLaterTodayOrWeekend() {
        let now = at(2026, 12, 4, 21, 5)
        let ids = MailTimes.snooze(now: now, calendar: cal()).map(\.id)
        XCTAssertEqual(ids, ["tomorrow", "week"])
        let send = MailTimes.sendLater(now: now, calendar: cal())
        XCTAssertEqual(send.map(\.at), [at(2026, 12, 5, 8), at(2026, 12, 5, 13), at(2026, 12, 7, 8)])
    }

    func testLabels() {
        let now = at(2026, 12, 3, 14, 20)
        let ms = { (d: Date) -> Double in d.timeIntervalSince1970 * 1000 }
        XCTAssertEqual(MailTimes.label(ms(at(2026, 12, 3, 18)), now: now, calendar: cal()), "Today 6pm")
        XCTAssertEqual(MailTimes.label(ms(at(2026, 12, 4, 8, 30)), now: now, calendar: cal()), "Tomorrow 8:30am")
        XCTAssertEqual(MailTimes.label(ms(at(2026, 12, 5, 9)), now: now, calendar: cal()), "Sat 9am")
        XCTAssertEqual(MailTimes.label(ms(at(2026, 12, 14, 12)), now: now, calendar: cal()), "Mon 14 Dec 12pm")
    }

    func testStatusListsAndScheduledRows() throws {
        let st = MailBox.status(try JSONValue.parse("""
        {"connected":true,"email":"me@example.com","flagLabel":"Needs reply","unread":2,"flagged":0,"labels":[],"snoozed":1,"outbox":2}
        """))
        XCTAssertEqual(st.snoozed, 1)
        XCTAssertEqual(st.outbox, 2)
        let ids = MailBox.views(st).map(\.id)
        XCTAssertTrue(ids.contains("snoozed"))
        XCTAssertTrue(ids.contains("outbox"))
        var none = st
        none.outbox = 0
        XCTAssertFalse(MailBox.views(none).map(\.id).contains("outbox"), "Scheduled only while something waits")

        let rows = MailBox.outboxRows(try JSONValue.parse("""
        {"items":[{"id":"out1","at":1796155000000,"later":true,"error":"","tries":0,"to":"ana@example.com","subject":"Notes","snippet":"See you","threadId":""},
        {"id":"out2","at":1796155000000,"later":false,"error":"Gmail refused (500).","tries":1,"to":"ben@example.com","subject":"","snippet":"x","threadId":"t1"}]}
        """))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].from, "To ana@example.com")
        XCTAssertEqual(rows[0].until, 1796155000000)
        XCTAssertTrue(rows[0].later)
        XCTAssertEqual(rows[1].subject, "(no subject)")
        XCTAssertEqual(rows[1].snippet, "Not sent yet: Gmail refused (500).")

        let snoozedRows = MailBox.rows(try JSONValue.parse("""
        {"items":[{"id":"t3","subject":"Redox","from":"Ms Rao","snippet":"","at":1,"unread":false,"starred":false,"labels":[],"count":1,"until":1796155000000}],"view":"snoozed"}
        """))
        XCTAssertEqual(snoozedRows[0].until, 1796155000000)

        let back = MailBox.unsent(try JSONValue.parse("""
        {"ok":true,"args":{"to":"ana@example.com","cc":"","subject":"Re: Lab","body":"Yes","threadId":"t9","inReplyTo":"<a@b>"}}
        """))
        XCTAssertEqual(back.kind, .reply)
        XCTAssertEqual(back.threadId, "t9")
        XCTAssertEqual(back.subject, "Re: Lab")
    }
}
