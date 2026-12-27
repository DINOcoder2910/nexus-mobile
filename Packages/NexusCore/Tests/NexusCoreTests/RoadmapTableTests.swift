import XCTest
@testable import NexusCore

/// Roadmap's rows for the one table, as the laptop's roadmaptable.ts makes them.
final class RoadmapTableTests: XCTestCase {
    let today = "2026-12-26"
    func idea(_ id: String, _ keys: [String: String] = [:], added: String = "2026-12-20", organised: Bool = true, _ more: (inout Idea) -> Void = { _ in }) -> Idea {
        var x = Idea(id: id, text: "Words of \(id)")
        x.added = added
        x.organised = organised ? added : nil
        x.extra = keys.sorted { $0.key < $1.key }.map { .init(key: $0.key, yaml: Ideas.scalar($0.value)) }
        more(&x)
        return x
    }

    var items: [Idea] {
        [
            idea("parked", ["status": "parked"]) { $0.who = "unclear" },
            idea("later2", ["status": "later", "due": "2027-02-01"]), idea("later1", ["status": "later", "due": "2027-01-01"]),
            idea("back", ["status": "later", "due": "2026-12-01"]), idea("asked", ["status": "asked"]), idea("quiet", ["status": "asked"], added: "2026-12-01"),
            idea("waiting", ["status": "waiting", "waits": "Which one?"]), idea("unclear", ["status": "building", "owner": "A thread"]) { $0.who = "unclear" },
            idea("built", ["status": "built"]), idea("building", ["status": "building", "owner": "A thread"]), idea("shipped", ["status": "shipped"]) { $0.done = "2026-12-22" },
            idea("suggested", ["status": "suggested"]),
            idea("bug") { $0.topic = "App feedback"; $0.kind = "nexus"; $0.screen = "Today" },
            idea("new", organised: false), idea("plain") { $0.topic = "Health"; $0.who = "me" }, idea("same") { $0.sameAs = "plain" },
        ]
    }

    func testWhereEachStands() {
        let rows = Roadmap.rows(items, today: today)
        XCTAssertEqual(rows.map { "\($0.at) \($0.id)" }, [
            "needs unclear", "needs waiting", "needs back", "needs quiet", "building building", "ship built", "asked asked", "later later1", "later later2", "parked parked",
            "bug bug", "new new", "idea plain", "done shipped",
        ])
        XCTAssertEqual(rows.first { $0.id == "plain" }?.repeats.map(\.id), ["same"])
    }

    func testItsViews() {
        let rows = Roadmap.rows(items, today: today), columns = Roadmap.columns(rows, today: today)
        let ctx = TableRules.ready(columns, rows, today: today) { $0 }
        for v in Roadmap.views(asks: true) {
            // each stands as it is when read as a saved view: every column and way it names is one the table has
            XCTAssertTrue(TableRules.same(TableRules.clean(v.look.json(), columns), TableRules.clean(.object([("filter", v.look.filter.json), ("sort", v.look.json()["sort"]!), ("group", v.look.json()["group"]!)]), columns)), v.name)
            XCTAssertEqual(TableRules.clean(v.look.json(), columns).filter, v.look.filter, v.name)
        }
        let views = Dictionary(uniqueKeysWithValues: Roadmap.views(asks: true).map { ($0.id, TableRules.look(rows, $0.look, ctx)) })
        XCTAssertEqual(views["stands"]?.groups?.map(\.name), ["Needs you", "Being built", "Bugs and app feedback", "New", "Next ship", "Nobody on it", "Later", "Parked", "Ideas"])
        XCTAssertEqual(views["stands"]?.lines.count, 9 + 4 + 1 + 1 + 1, "what he needn't look at today starts closed")
        XCTAssertEqual(views["area"]?.groups?.map(\.name), ["New", "App feedback", "Health", "No area"])
        XCTAssertEqual(views["done"]?.rows.map(\.id), ["shipped"])
        XCTAssertEqual(views["mine"]?.rows.count, rows.count - 1)
        XCTAssertEqual(Roadmap.views(asks: false).first?.id, "area")
    }

    func testDaysWithoutAChange() {
        let rows = Roadmap.rows(items, today: today)
        let quiet = Roadmap.columns(rows, today: today).first { $0.id == "quiet" }
        XCTAssertEqual(rows.first { $0.id == "quiet" }.map { quiet?.get($0) }, .number(25))
        XCTAssertEqual(rows.first { $0.id == "shipped" }.map { quiet?.get($0) }, TableValue.none)
    }
}
