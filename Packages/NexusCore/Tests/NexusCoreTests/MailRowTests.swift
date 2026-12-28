import XCTest
@testable import NexusCore

/// The one label on a mail's row (the laptop's rowMark), and the left column's groups.
final class MailRowTests: XCTestCase {
    private let today = "2026-12-28" // a Monday

    private func status() throws -> MailBox.Status {
        MailBox.status(try JSONValue.parse("""
        {"connected":true,"flagLabel":"Needs reply","labels":[{"id":"F","name":"Duet/Needs reply"},{"id":"B","name":"Duet"},{"id":"W","name":"Duet/Waiting on them"},
        {"id":"C","name":"School/Chemistry"},{"id":"X","name":"Clubs"}],
        "duetLabels":[{"id":"W","name":"Waiting on them","count":1},{"id":"D","name":"Deadline","count":1}]}
        """))
    }
    private func row(_ labels: [String]) -> MailBox.Row {
        MailBox.Row(id: "t", subject: "Redox", from: "Ms Rao", snippet: "", at: 0, unread: false, starred: false, labels: labels, count: 1, draft: nil)
    }
    private func read(_ sugs: [(String, String?)]) -> MailBox.Read {
        MailBox.Read(key: "t", suggestions: sugs.enumerated().map { i, s in
            MailBox.Suggestion(id: "s\(i)", what: s.0, title: "Do it", due: s.1, time: nil, why: "", subject: nil)
        })
    }

    /// everything at once: each one off lets the next say its word
    func testTheOrder() throws {
        let s = try status()
        let dated = read([("task", "2026-12-31"), ("save", nil)]), plain = read([("save", nil), ("event", "2026-12-29")])
        func mark(_ labels: [String], _ r: MailBox.Read?) -> MailBox.Mark? { MailBox.mark(row(labels), s, here: "inbox", today: today, read: r) }
        XCTAssertEqual(mark(["INBOX", "C", "W", "D", "F"], dated), .init(.reply, "Needs reply"))
        XCTAssertEqual(mark(["INBOX", "C", "W", "D"], dated), .init(.due, "Due Thu"))
        XCTAssertEqual(mark(["INBOX", "C", "W", "D"], plain), .init(.due, "Deadline"))
        XCTAssertEqual(mark(["INBOX", "C", "W"], plain), .init(.wait, "Waiting"))
        XCTAssertEqual(mark(["INBOX", "C"], plain), .init(.add, "2 to add"))
        XCTAssertEqual(mark(["INBOX", "X", "C"], nil), .init(.own, "Chemistry"), "the last part of its name")
        XCTAssertNil(mark(["INBOX", "UNREAD", "B", "CATEGORY_UPDATES"], nil), "Gmail's own and the bare Duet are no labels of his")
    }

    /// the list being shown says it already
    func testNotTheListsOwnLabel() throws {
        let s = try status()
        func mark(_ labels: [String], _ here: String) -> MailBox.Mark? { MailBox.mark(row(labels), s, here: here, today: today, read: nil) }
        XCTAssertNil(mark(["F"], "flagged"))
        XCTAssertEqual(mark(["F", "D"], "flagged"), .init(.due, "Deadline"))
        XCTAssertNil(mark(["D"], "label:D"))
        XCTAssertNil(mark(["W"], "label:W"))
        XCTAssertNil(mark(["C"], "label:C"))
        XCTAssertEqual(mark(["C", "X"], "label:C"), .init(.own, "Clubs"))
        XCTAssertEqual(mark(["C"], ""), .init(.own, "Chemistry"), "a search says them all")
    }

    func testDueWords() throws {
        let s = try status()
        func due(_ days: [String?]) -> String? { MailBox.mark(row([]), s, here: "inbox", today: today, read: read(days.map { ("date", $0) }))?.word }
        XCTAssertEqual(due(["2026-12-28"]), "Due today")
        XCTAssertEqual(due(["2027-01-14", "2026-12-29"]), "Due tomorrow", "the nearest")
        XCTAssertEqual(due(["2027-01-03"]), "Due Sun")
        XCTAssertEqual(due(["2027-01-04"]), "Due 4 Jan")
        XCTAssertEqual(due(["2026-12-20"]), "1 to add", "a day gone by is no deadline")
    }

    func testGroups() throws {
        let g = MailBox.groups(MailBox.views(try status()))
        XCTAssertEqual(g.map { $0.map(\.id) }, [["inbox", "flagged", "label:W", "label:D"], ["starred", "snoozed", "drafts", "sent", "all"], ["people"], ["label:C", "label:X"]])
    }

    func testDayBands() throws {
        func ms(_ day: Int) -> Double { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 9))!.timeIntervalSince1970 * 1000 }
        XCTAssertEqual([28, 29, 27, 26, 22, 21].map { MailBox.band(ms($0), today: "2026-12-28") },
                       ["Today", "Today", "Yesterday", "This week", "This week", "Earlier"])
        XCTAssertEqual(MailBox.band(0, today: "2026-12-28"), "")
    }

    func testReplyAllOnlyWhereItReachesMore() {
        func to(_ to: String, _ cc: String = "", mine: Bool = false) -> Bool {
            let m = MailBox.Message(id: "m", from: "Ms Rao", fromAddr: mine ? "me@example.com" : "rao@school.example", mine: mine, to: to, cc: cc, replyTo: "",
                                    subject: "", messageId: "", references: "", at: 0, text: "", draft: false, attachments: [])
            return MailBox.reachesMore(m, me: "me@example.com")
        }
        XCTAssertFalse(to("Me <me@example.com>"))
        XCTAssertFalse(to("Me <ME@example.com>", "Ms Rao <rao@school.example>"))
        XCTAssertTrue(to("me@example.com", "Ben <ben@example.com>"))
        XCTAssertFalse(to("Ben <ben@example.com>", mine: true))
        XCTAssertTrue(to("Ben <ben@example.com>, ana@example.com", mine: true))
    }

    func testADraftsFirstWords() {
        XCTAssertEqual(MailBox.firstWords("Hi,\n\nThat time works.\n> On Tuesday you wrote\nold"), "Hi, That time works.")
        XCTAssertEqual(MailBox.firstWords(""), "")
    }
}
