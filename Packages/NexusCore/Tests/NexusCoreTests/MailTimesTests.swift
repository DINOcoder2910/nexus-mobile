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

    // Remind me if no reply (the laptop's mailNudge): a few days on, at 8; the To line's suggestions and the draft's new fields
    func testRemindChoicesThePeopleOnTheToLineAndWhatADraftSends() throws {
        let now = at(2026, 12, 5, 3, 40)
        let r = MailTimes.remind(now: now, calendar: cal())
        XCTAssertEqual(r.map(\.id), ["2d", "4d", "week"])
        XCTAssertEqual(r[0].at, at(2026, 12, 7, 8))
        XCTAssertEqual(r[2].at, at(2026, 12, 12, 8))
        let rows = MailBox.rows(try JSONValue.parse("""
        {"items": [{"id": "t9", "subject": "Lab", "from": "To Ana", "snippet": "", "at": 1, "until": 99, "nudge": true}]}
        """))
        XCTAssertTrue(rows[0].nudge)
        XCTAssertEqual(rows[0].until, 99)
        let people = MailBox.people(try JSONValue.parse("""
        {"items": [{"name": "Sonia (Theo Fenwick's office)", "addr": "office@fenwick.example"}, {"name": "", "addr": "bo@example.com"}, {"name": "x"}]}
        """))
        XCTAssertEqual(people.count, 2)
        XCTAssertEqual(MailBox.typed("Ms Rao <ms.rao@school.example>,  dos"), "dos")
        XCTAssertEqual(MailBox.typed("ana"), "ana")
        XCTAssertEqual(MailBox.pick("ana", people[1]), "bo@example.com, ")
        XCTAssertEqual(MailBox.pick("Ms Rao <ms.rao@school.example>, fen", people[0]), "Ms Rao <ms.rao@school.example>, \"Sonia (Theo Fenwick's office)\" <office@fenwick.example>, ")
        var d = MailBox.Draft(kind: .new)
        d.to = "ana@example.com"
        d.remind = 1234
        d.files = [MailBox.File(name: "n.txt", type: "text/plain", data: Data("hi".utf8))]
        XCTAssertEqual(d.files[0].size, 2)
        XCTAssertEqual(d.args["remind"]?.number, 1234)
        XCTAssertEqual(d.args["files"]?.array?.first?["data"]?.string, Data("hi".utf8).base64EncodedString())
        // Undo brings them back
        let back = MailBox.draft(d.args)
        XCTAssertEqual(back.files, d.files)
        XCTAssertEqual(back.remind, 1234)
    }

    func testTemplatesTakeTheFirstNameAndSitAboveTheQuote() {
        let one: JSONValue = .object([("name", .string("Absent")), ("subject", .string("Absent today")), ("body", .string("Dear {name},\n\nI am ill today."))])
        let v: JSONValue = .object([("items", .array([one]))])
        let t: [MailBox.Template] = MailBox.templates(v)
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(t[0].subject, "Absent today")
        XCTAssertEqual(MailBox.firstName("\"Ana Lopez\" <ana@example.com>, bo@example.com"), "Ana")
        XCTAssertEqual(MailBox.firstName("ana@example.com"), "")
        XCTAssertEqual(MailBox.useTemplate(t[0], body: "", to: "Ms Rao <rao@school.example>"), "Dear Ms Rao,\n\nI am ill today.")
        XCTAssertEqual(MailBox.useTemplate(t[0], body: "\n\nOn Fri, Ana wrote:\n> hi", to: "ana@example.com"), "Dear there,\n\nI am ill today.\n\nOn Fri, Ana wrote:\n> hi")
        // a template written in the rich text box: markdown escaped its closing brace
        let rich: JSONValue = .object([("items", .array([.object([("name", .string("Late")), ("subject", .string("Late")), ("body", .string("Hi {Name\\},\n\n**Running late**, $5 owed."))])]))])
        XCTAssertEqual(MailBox.useTemplate(MailBox.templates(rich)[0], body: "", to: "Ana Lopez <ana@example.com>"), "Hi Ana,\n\n**Running late**, $5 owed.")
    }

    func testSendWorryAsksAboutAMissingFileOrSubject() {
        XCTAssertEqual(MailBox.sendWorry(kind: .new, subject: "Lab", body: "The notes are attached.", files: 0), "You mention a file, but nothing is attached")
        XCTAssertNil(MailBox.sendWorry(kind: .new, subject: "Lab", body: "The notes are attached.", files: 1))
        XCTAssertNil(MailBox.sendWorry(kind: .reply, subject: "Re: Lab", body: "Thanks!\n\nOn Fri, Ana wrote:\n> the file is attached", files: 0))
        XCTAssertEqual(MailBox.sendWorry(kind: .new, subject: " ", body: "See you at five.", files: 0), "This mail has no subject")
        XCTAssertNil(MailBox.sendWorry(kind: .reply, subject: "", body: "See you at five.", files: 0))
    }
}
