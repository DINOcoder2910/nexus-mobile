import XCTest
@testable import NexusCore

/// What is being tried for money (MoneyTried.swift), on made-up companies (nexus `desktop/tests/fixtures/money-emails.json`).
final class MoneyTriedTests: XCTestCase {
    let india = TimeZone(secondsFromGMT: 19800)!
    let makers = "3d-product-pages-for-machine"

    func tried(_ entries: String = "[]") throws -> MoneyTried {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("money-emails.json")
        let emails = try String(contentsOf: file, encoding: .utf8)
        return MoneyTried(try JSONValue.parse("{\"emails\": \(emails), \"tried\": \(entries)}"), zone: india)
    }

    let entries = """
        [{"id": "a", "stream": "guides", "day": "2026-12-10", "kind": "made", "text": "Drew the first page"},
         {"id": "b", "stream": "guides", "day": "2026-12-09", "kind": "talk", "text": "Rang to ask the size", "with": "Lantern Books", "from": "them"},
         {"id": "c", "stream": "guides", "day": "2026-12-11", "kind": "learned", "text": "A5 sells best"}]
        """

    func testReading() throws {
        let t = try tried()
        XCTAssertEqual(t.emails.count, 7)
        XCTAssertEqual(t.totals, ["7 written", "5 sent", "2 wrote back", "1 good reply"])
        let e = try XCTUnwrap(t.email("northvice"))
        XCTAssertEqual(e.sent.words, "Mon 7 Dec, 10:20")
        XCTAssertEqual(e.talk.map(\.ours), [true, false, true, false])
        XCTAssertEqual(e.agreed.map(\.ours), [false, true])
        XCTAssertEqual(e.last.words, "Tue 8 Dec, 11:00")
        XCTAssertEqual(e.unsent, "")
        XCTAssertNotEqual(t.email("summit")?.unsent, "")
        XCTAssertEqual(t.tests.first?.versions.map(\.score), ["1 of 3 good replies", "0 of 1 good reply"])
        XCTAssertEqual(t.tests.first?.versions.last?.rest, "1 still to send, 1 didn't arrive")
        XCTAssertEqual(t.compare.map(\.name), ["Price", "Day sent"])
        XCTAssertEqual(t.compare.first?.rows.first?.share ?? 0, 1.0 / 3, accuracy: 0.001)
    }

    func testNextSteps() throws {
        let days = try tried().nextSteps(today: "2026-12-11")
        XCTAssertEqual(days.map(\.id), ["Late", "Today", "Tomorrow", "Tue 15 Dec"])
        XCTAssertEqual(days[1].steps.map(\.what), ["Send the email"], "the same words once")
        XCTAssertEqual(days[1].steps[0].emails.map(\.id), ["summit", "sweethouse"])
        XCTAssertEqual(days[3].steps.count, 2)
        XCTAssertEqual(try tried().nextSteps(today: "2027-01-01").map(\.id), ["Late"], "every late day is one group")
        XCTAssertEqual(MoneyTried.dayWord("", today: "2026-12-11"), "Any time")
    }

    func testTrying() throws {
        let list = [MoneyMap.Stream(id: "guides", title: "Guides", verdict: .watch), MoneyMap.Stream(id: "bet", title: "Bet", verdict: .bet),
                    MoneyMap.Stream(id: "go", title: "Go", verdict: .go), MoneyMap.Stream(id: "cut", title: "Cut", verdict: .go, state: "cut", open: false),
                    MoneyMap.Stream(id: makers, title: "Pages", verdict: .check), MoneyMap.Stream(id: "festival-games-for-sweet-and", title: "Games", verdict: .go)]
        let rows = try tried(entries).trying(list)
        XCTAssertEqual(rows.map(\.id), [makers, "festival-games-for-sweet-and", "guides"], "nothing tried, not listed")
        XCTAssertEqual(rows.map(\.line), ["5 sent, 1 good reply", "1 email written, none sent yet", "A5 sells best"])
    }

    func testMessages() throws {
        let t = try tried(entries)
        XCTAssertEqual(t.messages().map(\.id), ["email-orbit", "talk-b", "email-ridgeline", "email-northvice", "email-delta", "email-palmpress", "email-summit", "email-sweethouse"],
                       "newest first, the unsent last")
        XCTAssertEqual(Set(t.messages(.back).map(\.id)), ["email-northvice", "email-ridgeline", "talk-b"], "an automatic reply isn't somebody writing back")
        XCTAssertEqual(Set(t.messages(.waiting).map(\.id)), ["email-orbit", "email-palmpress"])
        XCTAssertEqual(t.messages(.unsent).map(\.id), ["email-summit", "email-sweethouse"])
        XCTAssertEqual(t.messages(find: "tablet stall").map(\.id), ["email-northvice"], "what they wrote is searched too")
        XCTAssertEqual(t.messages(find: "lantern").map(\.id), ["talk-b"])
    }

    func testOneStream() throws {
        let t = try tried(entries)
        XCTAssertEqual(t.of(makers).emails.count, 6)
        XCTAssertEqual(t.of(makers).tests.count, 1)
        XCTAssertEqual(t.of("guides").newest.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(t.learned.map(\.says).first, "A5 sells best")
        XCTAssertTrue(t.of("nothing").isEmpty)
    }

    /// any key may be missing or be something else, and nothing is lost but that
    func testMissingKeys() throws {
        for text in ["{}", "null", "[]", "{\"emails\": null, \"tried\": null}", "{\"emails\": {\"emails\": 3, \"tests\": \"x\", \"total\": []}, \"tried\": {}}"] {
            XCTAssertTrue(MoneyTried(try JSONValue.parse(text)).isEmpty, text)
        }
        let bare = MoneyTried(try JSONValue.parse("""
            {"emails": {"emails": [{}, {}, 4, {"id": "x", "talk": [{}], "next": {"due": "soon"}, "agreed": [{}], "tone": "odd", "sent": "bad"}], "tests": [{"arms": [{}]}],
             "compare": [{}, {"rows": [{}]}], "lessons": [{}], "next": [{}]}, "tried": [{}, {"kind": "talk"}], "broken": {"tried": "line 3"}}
            """))
        XCTAssertEqual(bare.emails.count, 3)
        XCTAssertEqual(Set(bare.emails.map(\.id)).count, 3, "rows without an id don't share one")
        XCTAssertEqual(bare.messages().count, 4)
        XCTAssertEqual(bare.nextSteps(today: "2026-12-11"), [])
        XCTAssertEqual(bare.tests[0].versions[0].score, "Nothing sent yet")
        XCTAssertEqual(bare.broken, ["What was tried could not be read: line 3"])
    }

    func testSmallWords() {
        XCTAssertEqual(MoneyTried.firstSentence("Worth ₹7.5k a month. More tries."), "Worth ₹7.5k a month.")
        XCTAssertEqual(MoneyTried.firstSentence("No stop"), "No stop")
        XCTAssertEqual(MoneyTried.Moment("2026-12-31T20:00:00Z", zone: india), MoneyTried.Moment(day: "2027-01-01", clock: "01:30"))
        XCTAssertEqual(MoneyTried.Moment("2026-12-31T20:00:00+05:30", zone: india).words, "Thu 31 Dec, 20:00")
        XCTAssertEqual(MoneyTried.Moment("2026-12-31").words, "Thu 31 Dec")
        XCTAssertNil(MoneyTried.https("http://sample.example"))
        XCTAssertNil(MoneyTried.https("javascript:alert(1)"))
        XCTAssertNotNil(MoneyTried.https("https://sample.example/a"))
        XCTAssertEqual(MoneyMap.Stream(.object([("id", .string("a")), ("think", .string("Good.")), ("thought", .string("2026-12-10"))])).think, "Good.")
    }
}
