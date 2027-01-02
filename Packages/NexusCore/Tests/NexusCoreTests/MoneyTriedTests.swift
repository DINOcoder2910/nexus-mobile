import XCTest
@testable import NexusCore

/// What works and a conversation (MoneyTried.swift, MoneyWhatWorks.swift), on made-up companies (nexus `desktop/tests/fixtures/money-emails.json`).
final class MoneyTriedTests: XCTestCase {
    private let india = TimeZone(secondsFromGMT: 19800)!
    private let makers = "3d-product-pages-for-machine"

    private func tried(_ entries: String = "[]") throws -> MoneyTried {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("money-emails.json")
        let emails = try String(contentsOf: file, encoding: .utf8)
        return read("{\"emails\": \(emails), \"tried\": \(entries)}")
    }

    private func read(_ text: String) -> MoneyTried { MoneyTried(try? JSONValue.parse(text), streams: [], now: "2026-12-11T10:00", zone: india) }

    private let entries = """
        [{"id": "a", "stream": "guides", "day": "2026-12-10", "kind": "made", "text": "Drew the first page"},
         {"id": "b", "stream": "guides", "day": "2026-12-09", "kind": "talk", "text": "Rang to ask the size", "with": "Lantern Books", "from": "them"},
         {"id": "c", "stream": "guides", "day": "2026-12-11", "kind": "learned", "text": "A5 sells best"}]
        """

    func testReading() throws {
        let t = try tried()
        XCTAssertEqual(t.emails.count, 7)
        XCTAssertEqual(t.totals, ["7 written", "5 sent", "2 wrote back", "1 good reply"])
        let e = try XCTUnwrap(t.emails.first { $0.id == "northvice" })
        XCTAssertEqual(e.sent, "2026-12-07T10:20", "its time is this device's own")
        XCTAssertEqual(MoneyTried.Moment(e.sent).words, "Mon 7 Dec, 10:20")
        XCTAssertEqual(e.talk.map(\.ours), [true, false, true, false])
        XCTAssertEqual(e.agreed.map(\.ours), [false, true])
        XCTAssertEqual(e.outcome, [], "what its state already says isn't said twice")
        let paid = read(#"{"emails":{"emails":[{"id":"p","said":"Won","outcome":{"said":"Said yes","paid":12000,"note":"Half now"}}]}}"#)
        XCTAssertEqual(paid.emails[0].outcome, ["Said yes", "₹12,000 paid", "Half now"])
        XCTAssertEqual(e.about.map(\.name), ["Picture", "Length", "How it ends"])
        XCTAssertNotNil(MoneyTried.web(e.gmail))
        XCTAssertEqual(t.rows.first { $0.id == "northvice" }?.at, "2026-12-08T11:00")
        XCTAssertEqual(t.emails.first { $0.id == "palmpress" }?.talk.last?.info, "Back on 14 December; sales@ for orders.")
        XCTAssertEqual(t.emails.first { $0.id == "ridgeline" }?.talk.last?.why, "price")
        XCTAssertEqual(t.lessons.map(\.day), ["2026-12-08"])
    }

    func testATestNamesItsCompanies() throws {
        let t = try tried()
        let test = try XCTUnwrap(t.tests.first)
        XCTAssertEqual(test.arms.map(\.score), ["1 of 3 good replies", "0 of 1 good reply"])
        XCTAssertEqual(test.arms.last?.rest, "1 not sent yet, 1 bounced")
        XCTAssertEqual(t.rows(of: test.arms[0]).map(\.id), ["northvice", "palmpress", "orbit"])
        XCTAssertEqual(t.rows(of: test.arms[1]).map(\.id), ["summit", "ridgeline", "delta"], "a bounce last")
        XCTAssertEqual(t.compare.map(\.name), ["Price", "Day sent"])
        XCTAssertEqual(t.compare.first?.rows.first?.share ?? 0, 1.0 / 3, accuracy: 0.001)
    }

    func testNextSteps() throws {
        let days = try tried().nextSteps(today: "2026-12-11")
        XCTAssertEqual(days.map(\.id), ["Late", "Today", "Tomorrow", "Tue 15 Dec"])
        XCTAssertEqual(days[1].steps.map(\.what), ["Send the email"], "the same words once")
        XCTAssertEqual(days[1].steps[0].rows.map(\.id), ["summit", "sweethouse"])
        XCTAssertEqual(days[3].steps.count, 2)
        XCTAssertEqual(try tried().nextSteps(today: "2027-01-01").map(\.id), ["Late"], "every late day is one group")
        XCTAssertEqual(MoneyTried.dayWord("", today: "2026-12-11"), "Any time")
    }

    func testTrying() throws {
        let list = [MoneyMap.Stream(id: "guides", title: "Guides", verdict: .watch), MoneyMap.Stream(id: "bet", title: "Bet", verdict: .bet),
                    MoneyMap.Stream(id: makers, title: "Pages", verdict: .check), MoneyMap.Stream(id: "festival-games-for-sweet-and", title: "Games", verdict: .go)]
        let rows = try tried(entries).trying(list)
        XCTAssertEqual(rows.map(\.id), [makers, "festival-games-for-sweet-and", "guides"], "nothing tried, not listed")
        XCTAssertEqual(rows.map(\.line), ["5 sent, 1 good reply", "1 email written, none sent yet", "A5 sells best"])
    }

    /// any key may be missing or be something else, and nothing is lost but that
    func testMissingKeys() throws {
        for text in ["{}", "null", "[]", "{\"emails\": null, \"tried\": null}", "{\"emails\": {\"emails\": 3, \"tests\": \"x\", \"total\": []}, \"tried\": {}}"] {
            let t = read(text)
            XCTAssertTrue(t.rows.isEmpty && t.tests.isEmpty && t.totals.isEmpty && t.checked.isEmpty, text)
        }
        let bare = read("""
            {"emails": {"emails": [{"id": "x", "talk": [{}], "next": {"due": "soon"}, "agreed": [{}], "outcome": {}, "tone": "odd", "sent": "bad"}], "tests": [{"arms": [{}]}],
             "compare": [{}, {"rows": [{}]}], "lessons": [{}], "next": [{}]}, "tried": [{}]}
            """)
        XCTAssertEqual(bare.emails.first?.agreed, [])
        XCTAssertEqual(bare.emails.first?.sent, "bad", "a time that can't be read stays as it is")
        XCTAssertEqual(bare.nextSteps(today: "2026-12-11"), [])
        XCTAssertEqual(bare.tests[0].arms[0].score, "None sent yet")
    }

    func testSmallWords() {
        XCTAssertEqual(MoneyTried.firstSentence("Worth ₹7.5k a month. More tries."), "Worth ₹7.5k a month.")
        XCTAssertEqual(MoneyTried.firstSentence("No stop"), "No stop")
        XCTAssertEqual(MoneyTried.Moment("2026-12-31T20:00:00Z", zone: india), MoneyTried.Moment(day: "2027-01-01", clock: "01:30"))
        XCTAssertEqual(MoneyTried.Moment("2026-12-31T20:00:00+05:30", zone: india).words, "Thu 31 Dec, 20:00")
        XCTAssertEqual(MoneyTried.Moment("2026-12-31").words, "Thu 31 Dec")
        XCTAssertNil(MoneyTried.web("http://sample.example"))
        XCTAssertNil(MoneyTried.web("javascript:alert(1)"))
    }
}
