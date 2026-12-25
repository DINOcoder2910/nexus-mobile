import XCTest
@testable import NexusCore

/// Money's picture and table (MoneyMap.swift), by the laptop's rules (nexus `desktop/src/income/Money.tsx`).
final class MoneyMapTests: XCTestCase {
    typealias S = MoneyMap.Stream

    let list: [S] = [
        S(id: "sites", title: "Sites", verdict: .go, rank: 1, next: "List shops", worth: 9000),
        S(id: "ads", title: "Ads", verdict: .go, rank: 2, next: "Pick brands", worth: 8000),
        S(id: "portal", title: "Portal", verdict: .go, who: "other", next: "Hear back", worth: 6000, quiet: 20),
        S(id: "guides", title: "Guides", verdict: .go, who: "claude", next: "Draft", worth: 5000),
        S(id: "packs", title: "Packs", verdict: .go, state: "paused", next: "Pick a topic", worth: 9500, open: false),
        S(id: "app", title: "App", verdict: .check),
        S(id: "old", title: "Old", verdict: .bet, state: "cut", next: "x", open: false),
        S(id: "video", title: "Video", verdict: .watch, who: "parent", next: "Ask", worth: 500, quiet: 999),
    ]

    func testLanes() {
        let lanes = MoneyMap.lanes(list)
        XCTAssertEqual(lanes.map(\.verdict), [.watch, .bet, .check, .go])
        XCTAssertEqual(lanes.map(\.count), [1, 0, 1, 5])
        XCTAssertEqual(lanes[3].named.map(\.id), ["sites", "ads", "portal"], "a crowded verdict names its biggest three")
        XCTAssertEqual(lanes[3].pile.map(\.id), ["guides", "packs"], "a paused one comes after the open ones, whatever it could bring")
        XCTAssertEqual(MoneyMap.lanes(Array(list.prefix(4)))[3].named.count, 4, "four fit with their names")
    }

    func testSizes() {
        XCTAssertEqual(MoneyMap.most(list), 9500)
        XCTAssertEqual([9000, 8000, 6000, 500, 0].map { MoneyMap.size($0, most: 9000) }, [48, 46, 42, 25, 14])
        XCTAssertEqual(MoneyMap.size(nil, most: 9000), 14)
    }

    func testColours() {
        let c = MoneyMap.colours(list)
        XCTAssertEqual(["sites", "ads", "guides", "packs", "portal", "app", "old", "video"].map { c[$0] }, ["green", "amber", "violet", "coral", "teal", "rose", "olive", "pink"])
    }

    func testRows() {
        XCTAssertEqual(MoneyMap.rows(list, .all).map(\.id), ["app", "sites", "ads", "portal", "guides", "packs", "video"])
        XCTAssertEqual(MoneyMap.rows(list, .you).map(\.id), ["app", "sites", "ads", "video"])
        XCTAssertEqual(MoneyMap.Whose.allCases.map { MoneyMap.count(list, $0) }, [7, 4, 1, 1])
        XCTAssertEqual(MoneyMap.gone(list).map(\.id), ["old"])
        XCTAssertEqual(MoneyMap.filter(.claude, showing: "sites", in: list), .all)
        XCTAssertEqual(MoneyMap.filter(.you, showing: "sites", in: list), .you)
    }

    func testWords() {
        XCTAssertEqual([0, 500, 9000, 150000, 12345678].map { MoneyMap.rupees($0) }, ["₹0", "₹500", "₹9,000", "₹1,50,000", "₹1,23,45,678"])
        XCTAssertEqual(MoneyMap.sums([("USD", 14.5), ("EUR", 0), ("INR", 4000)]), "$14.50 + ₹4,000")
        XCTAssertEqual(MoneyMap.sums([("SGD", 1234567.05)]), "1,234,567.05 SGD")
        XCTAssertNil(MoneyMap.sums([]))
        XCTAssertEqual(MoneyMap.says(list[2]), "Portal, ₹6,000 a month if it works, Waiting, quiet 20 days")
        XCTAssertEqual(MoneyMap.says(list[5]), "App, no amount yet, You, no next step")
        XCTAssertEqual([999, 0, 1, 6].map { MoneyMap.movedWord($0) }, ["Not yet", "Today", "Yesterday", "6 days ago"])
        XCTAssertEqual(MoneyMap.missing(list, needLook: 3).noStep, 1)
        XCTAssertEqual(MoneyMap.missing(list, needLook: 3).quiet, 2)
    }

    func testAStreamFromTheBackend() throws {
        let v = try JSONValue.parse(#"{"id":"a","title":"A","tier":"odd","mins":20,"quiet":3,"open":true,"worth":700}"#)
        XCTAssertEqual(S(v), S(id: "a", title: "A", mins: 20, worth: 700, quiet: 3))
    }
}
