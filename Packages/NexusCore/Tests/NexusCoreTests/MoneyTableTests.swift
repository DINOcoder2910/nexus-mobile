import XCTest
@testable import NexusCore

/// Money's streams in the one table: the laptop's columns, choices and views (nexus `desktop/src/income/streamtable.tsx`).
final class MoneyTableTests: XCTestCase {
    typealias S = MoneyMap.Stream

    private let list: [S] = [
        S(id: "sites", title: "Sites", verdict: .go, rank: 1, next: "List shops", worth: 9000, touched: "2026-12-24"),
        S(id: "portal", title: "Portal", verdict: .go, who: "other", next: "Hear back", worth: 6000, quiet: 20),
        S(id: "guides", title: "Guides", verdict: .go, who: "claude", next: "Draft", worth: 0),
        S(id: "packs", title: "Packs", verdict: .go, state: "paused", next: "Pick a topic", worth: 145000, open: false),
        S(id: "app", title: "App", verdict: .check),
        S(id: "old", title: "Old", verdict: .bet, state: "cut", next: "x", open: false),
        S(id: "video", title: "Video", verdict: .watch, who: "parent", next: "Ask", quiet: 999),
    ]
    private let states = ["moving", "paused", "done", "cut"]
    private var rows: [MoneyTable.Row] {
        MoneyTable.rows(list, brands: ["sites": [.init(slug: "ember", name: "Ember"), .init(slug: "acre", name: "acre")]], look: ["app", "portal"])
    }
    private func ready() -> TableContext<MoneyTable.Row> { TableRules.ready(MoneyTable.columns(rows, states: states), rows, today: "2026-12-26") { $0 } }

    func testColumns() throws {
        let ctx = ready()
        XCTAssertEqual(MoneyTable.columns(rows, states: states).map(\.id),
                       ["title", "tier", "next", "who", "worth", "touched", "state", "mins", "brands", "look", "waits", "kill", "note", "think", "rank"])
        XCTAssertEqual(try XCTUnwrap(ctx.by["tier"]).options?.map(\.id), ["go", "check", "bet", "watch"])
        XCTAssertEqual(try XCTUnwrap(ctx.by["who"]).options?.map(\.id), ["you", "parent", "claude", "other"])
        XCTAssertEqual(try XCTUnwrap(ctx.by["brands"]).options?.map(\.id), ["acre", "ember"])
        let sites = try XCTUnwrap(rows.first { $0.stream.id == "sites" }), guides = try XCTUnwrap(rows.first { $0.stream.id == "guides" })
        let worth = try XCTUnwrap(ctx.by["worth"])
        XCTAssertEqual(TableRules.text(sites, worth, ctx), "₹9,000")
        XCTAssertEqual(worth.col.get(guides), .none, "nothing known isn't ₹0")
        XCTAssertEqual(TableRules.text(sites, try XCTUnwrap(ctx.by["touched"]), ctx), "2026-12-24")
    }

    func testViews() throws {
        let ctx = ready()
        func shown(_ id: String) throws -> TableShown<MoneyTable.Row> { TableRules.look(rows, try XCTUnwrap(MoneyTable.views.first { $0.id == id }).look, ctx) }
        func ids(_ id: String) throws -> [String] { try shown(id).rows.map(\.stream.id) }
        XCTAssertEqual(MoneyTable.views.map(\.id), ["open", "you", "claude", "other", "gone"])
        XCTAssertEqual(try ids("open"), ["app", "sites", "portal", "guides", "packs", "video"], "the one without a next step first, a paused one stays")
        XCTAssertEqual(try ids("you"), ["app", "sites", "video"], "a parent's step is his to ask")
        XCTAssertEqual(try ids("claude"), ["guides"])
        XCTAssertEqual(try ids("other"), ["portal"])
        XCTAssertEqual(try ids("gone"), ["old"])
        let sum = TableRules.calculate(try shown("open").rows, try XCTUnwrap(ctx.by["worth"]), "sum", ctx)
        XCTAssertEqual(sum?.value, "₹1,60,000", "the sum is said as an amount too")
    }
}
