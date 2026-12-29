import XCTest
@testable import NexusCore

/// Mail's Needs you (MailNeeds): its time sums on the shared cases (nexus dev/shared/mail-needs, which the laptop's dev/unit-mail-needs.mjs
/// runs on needstime.ts), then what the lists come to, the sentence, the iPhone's one line and the head's tabs.
final class MailNeedsTests: XCTestCase {
    let now = 1_798_000_000_000.0
    let minute = 60_000.0

    func cases() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("mail-needs").appendingPathComponent("cases.json")
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }
    func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
    /// a wall clock without a zone, read in this device's
    func clock(_ s: String) -> Double {
        let p = s.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        let d = Days.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: p[3], minute: p[4]))
        return (d?.timeIntervalSince1970 ?? 0) * 1000
    }

    func testWaitedAndDue() throws {
        let c = try cases()
        for x in c["waited"] as? [[String: Any]] ?? [] {
            let at: Double = num(x["minutes"]).map { now - $0 * minute } ?? 0
            XCTAssertEqual(MailNeeds.waited(at, now: now), x["expect"] as? String, "\(x["minutes"] ?? "")")
        }
        let due = c["due"] as? [[String: Any]] ?? []
        XCTAssertGreaterThan(due.count, 15)
        for x in due {
            let at: Double = (x["at"] as? String).map(clock) ?? 0
            XCTAssertEqual(MailNeeds.dueFrom(x["hint"] as? String, at: at), x["expect"] as? String, x["about"] as? String ?? "")
        }
    }

    func testLineAndClusters() throws {
        let c = try cases()
        for l in c["line"] as? [[String: Any]] ?? [] {
            let about = l["about"] as? String ?? ""
            let at = MailNeeds.Line(past: l["past"] as? Bool ?? false, ahead: l["ahead"] as? Bool ?? false)
            for p in l["x"] as? [[Any]] ?? [] {
                XCTAssertEqual(at.x(num(p[0]) ?? 0), num(p[1]) ?? -1, accuracy: 0.0051, about)
            }
            for p in l["time"] as? [[Any]] ?? [] {
                let ago: Double = (num(p[0]) ?? 0) * 86_400_000
                XCTAssertEqual(at.time(now - ago, now: now), num(p[1]) ?? -1, accuracy: 0.0051, about)
            }
            for p in l["day"] as? [[Any]] ?? [] {
                XCTAssertEqual(at.day(p[0] as? String ?? "", today: p[1] as? String ?? ""), num(p[2]) ?? -1, accuracy: 0.0051, about)
            }
        }
        for x in c["clusters"] as? [[String: Any]] ?? [] {
            let about = x["about"] as? String ?? ""
            let xs: [Double] = (x["x"] as? [Any] ?? []).compactMap { num($0) }
            let all: [(x: Double, item: Int)] = xs.enumerated().map { (x: $0.element, item: $0.offset) }
            let got = MailNeeds.clusters(all, gap: num(x["gap"]) ?? 7)
            let want = x["expect"] as? [[String: Any]] ?? []
            XCTAssertEqual(got.map(\.x), want.compactMap { num($0["x"]) }, about)
            XCTAssertEqual(got.map(\.items), want.map { ($0["items"] as? [Any] ?? []).compactMap { num($0).map { Int($0) } } }, about)
        }
    }

    func row(_ id: String, _ from: String, days: Double, subject: String = "Hello", snippet: String = "", draft: String? = nil) -> MailBox.Row {
        MailBox.Row(id: id, subject: subject, from: from, snippet: snippet, at: now - days * MailNeeds.day, unread: false, starred: false, labels: [], count: 1, draft: draft)
    }
    func task(_ due: String?) -> MailBox.Suggestion {
        MailBox.Suggestion(id: "s", what: "task", title: "Do it", due: due, time: nil, why: "", subject: nil)
    }

    func lists(_ today: String) -> (MailNeeds.Lists, [String: MailBox.Read]) {
        var l = MailNeeds.Lists()
        l.flagged = [row("a", "Ana", days: 1), row("b", "Ben", days: 4)]
        l.due = [row("a", "Ana", days: 1), row("c", "Office", days: 0, snippet: "send it by tomorrow"), row("d", "Desk", days: 3)]
        l.inbox = [row("e", "Ms Rao", days: 0), row("f", "News", days: 0)]
        l.waiting = [row("g", "Me", days: 5)]
        l.drafts = [row("a", "Me", days: 0, draft: "r1")]
        let reads: [String: MailBox.Read] = [
            "a": MailBox.Read(key: "a", summary: "Confirm by \(Days.add(today, 3))."),
            "d": MailBox.Read(key: "d", suggestions: [task(Days.add(today, -2))]),
            "e": MailBox.Read(key: "e", suggestions: [task(Days.add(today, 2))]),
            "f": MailBox.Read(key: "f", suggestions: [task(nil)]),
        ]
        return (l, reads)
    }

    func testGatherAndSay() {
        let today = Days.iso(Date(timeIntervalSince1970: now / 1000))
        let (l, reads) = lists(today)
        let needs = MailNeeds.gather(l, reads: reads, today: today, now: now)
        // the longest wait first; a mail once; deadlines by day, a mail whose words Claude read among them; the draft of a mail beside it
        XCTAssertEqual(needs.map(\.id), ["reply:b", "reply:a", "due:d", "due:c", "due:e", "wait:g", "draft:a"])
        XCTAssertEqual(needs.map(\.due), [nil, Days.add(today, 3), Days.add(today, -2), Days.add(today, 1), Days.add(today, 2), nil, nil])
        let next = Days.label(Days.add(today, 1))
        XCTAssertEqual(MailNeeds.says(needs, today: today, now: now),
                       "2 people are waiting for your reply, the longest for 4 days. 3 deadlines, the next on \(next). One draft to finish.")
        XCTAssertEqual(MailNeeds.brief(needs, today: today), "2 waiting, next due tomorrow")
        XCTAssertEqual(MailNeeds.side(needs[1], today: today, now: now), "1 day, due " + Days.label(Days.add(today, 3)))
        XCTAssertEqual(MailNeeds.taskLine(needs[3]), "Reply to Office: Hello by " + next)
        XCTAssertEqual(MailNeeds.friendly("Confirm by 2026-12-04, please"), "Confirm by Fri 4 Dec, please")
        // few, and none
        let one = [needs[0]], drafts = [needs[6]]
        XCTAssertEqual(MailNeeds.says(one, today: today, now: now), "One person is waiting for your reply, for 4 days.")
        XCTAssertEqual(MailNeeds.brief(one, today: today), "1 waiting")
        XCTAssertEqual(MailNeeds.says(drafts, today: today, now: now), "No one is waiting for you. There is something to finish.")
        XCTAssertEqual(MailNeeds.brief(drafts, today: today), "1 draft to finish")
        XCTAssertEqual(MailNeeds.brief([needs[2]], today: today), "1 deadline")
        XCTAssertEqual(MailNeeds.brief([needs[5]], today: today), "you wait on 1")
        XCTAssertEqual(MailNeeds.brief([], today: today), "")
    }

    func testOldAndEmptyDraftsAreOnlyCounted() {
        let today = Days.iso(Date(timeIntervalSince1970: now / 1000))
        var l = MailNeeds.Lists()
        l.drafts = [row("new", "To Ana", days: 2), row("old", "To Ben", days: 31), row("old", "To Ben", days: 31), row("empty", "(no one yet)", days: 1, subject: "(no subject)", snippet: " "),
                    row("begun", "(no one yet)", days: 1, subject: "(no subject)", snippet: "Dear")]
        XCTAssertEqual(Set(MailNeeds.gather(l, reads: [:], today: today, now: now).map(\.id)), ["draft:new", "draft:begun"])
        XCTAssertEqual(MailNeeds.older(l, now: now), 2)
        XCTAssertEqual(MailNeeds.olderWords(1), "One older or empty draft")
        XCTAssertEqual(MailNeeds.olderWords(2), "2 older or empty drafts")
    }

    func testGmailAskingToSlowDown() throws {
        XCTAssertNil(MailBox.wait(try JSONValue.parse(#"{"items":[],"next":"p2"}"#)))
        XCTAssertEqual(MailBox.wait(try JSONValue.parse(#"{"items":[],"next":"p3","rest":{"page":"p2","in":30000}}"#)), .init(ms: 30000, slow: false, page: "p2"))
        XCTAssertEqual(MailBox.wait(try JSONValue.parse(#"{"items":[],"next":null,"error":"x","slow":1000}"#)), .init(ms: 1000, slow: true, page: ""))
        XCTAssertTrue(MailBox.isSlow("Quota exceeded for quota metric 'Total Query Cost'"))
        XCTAssertTrue(MailBox.isSlow("User-rate limit exceeded.  Retry after 2026-12-28T03:00:00Z"))
        XCTAssertFalse(MailBox.isSlow("The hub answered with an error (500)."))
    }

    func testWhoseTurn() {
        func m(_ from: String, mine: Bool, to: String, days: Double, draft: Bool = false) -> MailBox.Message {
            MailBox.Message(id: from + "\(days)", from: from, fromAddr: "", mine: mine, to: to, cc: "", replyTo: "", subject: "", messageId: "", references: "",
                            at: now - days * MailNeeds.day, text: "", draft: draft, attachments: [])
        }
        let c = MailBox.Conversation(id: "g", subject: "", labels: [], starred: false, messages: [
            m("Ben", mine: false, to: "me@x.example", days: 6), m("Me", mine: true, to: "Ben Lee <ben@x.example>, Ana <ana@x.example>", days: 5), m("Me", mine: true, to: "", days: 0, draft: true)], link: "")
        let wait = MailNeeds.turn(.init(kind: .wait, row: row("g", "Me", days: 0)), in: c)
        XCTAssertEqual(wait.row.from, "Ben Lee")
        XCTAssertEqual(wait.row.at, now - 5 * MailNeeds.day)
        let reply = MailNeeds.turn(.init(kind: .reply, row: row("g", "Ben", days: 0)), in: c)
        XCTAssertEqual(reply.row.from, "Ben")
        XCTAssertEqual(reply.row.at, now - 6 * MailNeeds.day)
    }

    func testHeadTabs() {
        let ids = MailBox.tabs.map(\.id)
        let unread = { (id: String) in id == "github" ? 3 : 0 }
        XCTAssertEqual(MailNeeds.headTabs(ids, on: "important", unread: unread, count: 3), ["important", "all", "github"])
        XCTAssertEqual(MailNeeds.headTabs(ids, on: "updates", unread: unread, count: 2), ["important", "updates"])
        XCTAssertEqual(MailNeeds.headTabs(ids, on: "all", unread: unread, count: 1), ["all"])
        XCTAssertEqual(MailNeeds.headTabs(ids, on: "all", unread: unread, count: ids.count), ids)
    }
}
