import XCTest
@testable import NexusCore

/// Money's streams by where each stands, and its words (MoneyMap.swift), by the laptop's rules (nexus `desktop/src/income/Money.tsx`).
final class MoneyMapTests: XCTestCase {
    typealias S = MoneyMap.Stream

    let list: [S] = [
        S(id: "sites", title: "Sites", verdict: .go, rank: 1, next: "List shops", worth: 9000),
        S(id: "ads", title: "Ads", verdict: .go, rank: 2, next: "Pick brands", worth: 8000),
        S(id: "portal", title: "Portal", verdict: .go, who: "other", next: "Hear back", worth: 6000, touched: "2026-12-01", quiet: 20, late: true),
        S(id: "guides", title: "Guides", verdict: .go, who: "claude", next: "Draft", worth: 5000),
        S(id: "packs", title: "Packs", verdict: .go, state: "paused", next: "Pick a topic", worth: 9500, open: false),
        S(id: "app", title: "App", verdict: .check, quiet: 999, late: true),
        S(id: "old", title: "Old", verdict: .bet, state: "cut", next: "x", open: false),
        S(id: "video", title: "Video", verdict: .watch, who: "parent", next: "Ask", worth: 500, quiet: 999),
    ]

    private func ids(_ s: MoneyMap.Stands) -> [[String]] { [s.you, s.claude, s.other, s.quiet, s.ideas, s.paused].map { $0.map(\.id) } }

    /// nexus core/tests/money-cases.json, "where each stands", its streams as the backend's `money` hands them over (quiet, late, open)
    private let standing = #"""
    {"streams":[
        {"id":"bare","title":"Something nobody has thought of a kind for","quiet":999,"late":true,"open":true},
        {"id":"bet","title":"Bet","tier":"bet","next":"a","touched":"2026-12-10","quiet":0,"late":false,"open":true},
        {"id":"begun","title":"Begun bet","tier":"bet","state":"moving","next":"b","touched":"2026-12-10","quiet":0,"late":false,"open":true},
        {"id":"sites","title":"Sites","tier":"check","who":"parent","next":"c","touched":"2026-12-01","quiet":9,"late":false,"open":true},
        {"id":"quiet","title":"Quiet","tier":"go","rank":1,"next":"d","touched":"2026-12-02","quiet":8,"late":true,"open":true},
        {"id":"ads","title":"Ads","tier":"go","rank":2,"who":"claude","next":"e","quiet":999,"late":true,"open":true},
        {"id":"dad","title":"Dad","tier":"go","who":"other","next":"f","touched":"2026-12-09","quiet":1,"late":false,"open":true},
        {"id":"fix","title":"Fix","tier":"go","state":"paused","touched":"2026-12-10","quiet":0,"late":false,"open":false},
        {"id":"cut","title":"Cut","tier":"go","state":"cut","quiet":999,"late":false,"open":false}
    ]}
    """#

    /// a core built before `stands`: the same lists, worked out here
    func testWhereEachStands() throws {
        let v = try JSONValue.parse(standing)
        let s = MoneyMap.stands(v, (v["streams"]?.array ?? []).map { S($0) })
        XCTAssertEqual(ids(s), [["sites", "begun"], ["ads"], ["dad"], ["quiet"], ["bet", "bare"], ["fix"]])
        XCTAssertEqual(s.moving, 4)
        XCTAssertEqual(s.later.map(\.id), ["quiet", "bet", "bare", "fix"])
        XCTAssertEqual(s.laterWords, "1 went quiet, 2 ideas to pick up, 1 paused")
        XCTAssertEqual(MoneyMap.needFirst(s.ideas).map(\.id), ["bare", "bet"])
        XCTAssertEqual(MoneyMap.stands(nil, []), MoneyMap.Stands())
    }

    /// the backend's own lists are taken as they are
    func testStandsFromTheBackend() throws {
        let v = try JSONValue.parse(#"{"stands":{"you":["app","sites"],"claude":[],"other":["portal","nobody"],"quiet":[],"ideas":["video"],"paused":["packs"]}}"#)
        let s = MoneyMap.stands(v, list)
        XCTAssertEqual(ids(s), [["app", "sites"], [], ["portal"], [], ["video"], ["packs"]], "an id with no stream is left out")
        XCTAssertEqual(s.laterWords, "1 idea to pick up, 1 paused")
    }

    func testColours() {
        let c = MoneyMap.colours(list)
        XCTAssertEqual(["sites", "ads", "guides", "packs", "portal", "app", "old", "video"].map { c[$0] }, ["green", "amber", "violet", "coral", "teal", "rose", "olive", "pink"])
    }

    func testWords() {
        XCTAssertEqual([0, 500, 9000, 150000, 12345678].map { MoneyMap.rupees($0) }, ["₹0", "₹500", "₹9,000", "₹1,50,000", "₹1,23,45,678"])
        XCTAssertEqual(MoneyMap.sums([("USD", 14.5), ("EUR", 0), ("INR", 4000)]), "$14.50 + ₹4,000")
        XCTAssertEqual(MoneyMap.sums([("SGD", 1234567.05)]), "1,234,567.05 SGD")
        XCTAssertNil(MoneyMap.sums([]))
        XCTAssertEqual([999, 0, 1, 6].map { MoneyMap.movedWord($0) }, ["Not yet", "Today", "Yesterday", "6 days ago"])
        XCTAssertEqual(MoneyMap.missing(list, needLook: 3).noStep, 1)
        XCTAssertEqual(MoneyMap.missing(list, needLook: 3).quiet, 2)
    }

    func testAStreamFromTheBackend() throws {
        let v = try JSONValue.parse(#"{"id":"a","title":"A","tier":"odd","mins":20,"quiet":3,"open":true,"worth":700}"#)
        XCTAssertEqual(S(v), S(id: "a", title: "A", mins: 20, worth: 700, quiet: 3))
    }
}
