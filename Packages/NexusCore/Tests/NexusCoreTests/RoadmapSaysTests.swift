import XCTest
@testable import NexusCore

/// What a Roadmap row and its side say (RoadmapSays.swift), in the words of the laptop's roadmap.ts.
final class RoadmapSaysTests: XCTestCase {
    let today = "2026-12-28"
    func idea(_ id: String, _ keys: [String: String] = [:], added: String = "2026-12-26", _ more: (inout Idea) -> Void = { _ in }) -> Idea {
        var x = Idea(id: id, text: "Words of \(id)")
        x.added = added
        x.organised = added
        x.extra = keys.sorted { $0.key < $1.key }.map { .init(key: $0.key, yaml: Ideas.scalar($0.value)) }
        more(&x)
        return x
    }

    func testHowLongAgo() {
        let ago = { (day: String) in Roadmap.touchedAgo(self.idea("a", added: day), today: self.today) }
        XCTAssertEqual(["2026-12-28", "2026-12-29", "2026-12-24", "2026-12-21", "2026-12-07", "2026-10-01", "2024-01-01", ""].map(ago), ["today", "today", "4d", "1w", "3w", "2mo", "2y", ""])
        XCTAssertEqual(Roadmap.touchedAgo(idea("a", added: "2026-01-01") { $0.edited = "2026-12-27T10:00:00Z" }, today: today), "1d", "an edit counts")
        XCTAssertEqual(Roadmap.touchedAgo(idea("a") { $0.done = "2026-12-14"; $0.edited = "2026-12-28T10:00:00Z" }, today: today), "2w", "a done one since it was done")
    }

    func testTheOneFact() {
        func note(_ x: Idea) -> String? { Roadmap.rowNote(x, today: today).map { ($0.asks ? "? " : "") + $0.text } }
        XCTAssertEqual(note(idea("a", ["status": "waiting", "waits": "Which one?"])), "? Which one?")
        XCTAssertEqual(note(idea("a", ["status": "waiting"])), "? Waits on you")
        XCTAssertEqual(note(idea("a", ["status": "building"]) { $0.who = "unclear" }), "? Whose is it, Claude’s or yours?")
        XCTAssertEqual(note(idea("a", ["status": "later", "due": "2027-01-08"])), "Back Fri 8 Jan")
        XCTAssertEqual(note(idea("a", ["status": "later", "due": "2027-01-01"])), "Back Friday")
        XCTAssertEqual(note(idea("a", ["status": "later", "due": "2026-12-29"])), "Back tomorrow")
        XCTAssertEqual(note(idea("a", ["status": "later", "due": "2026-12-20"])), "? You said later. Still want it?")
        XCTAssertEqual(note(idea("a", ["status": "asked"], added: "2026-12-19")), "No change in 9 days")
        XCTAssertNil(note(idea("a", ["status": "asked"], added: "2026-12-21")), "a week isn't quiet yet")
        XCTAssertEqual(note(idea("a") { $0.note = "Dark paper" }), "Dark paper")
        XCTAssertNil(note(idea("a", ["status": "shipped"]) { $0.note = "x"; $0.done = "2026-12-27" }))
    }

    func testItsMark() {
        func mark(_ x: Idea) -> String { Roadmap.mark(x, today: today) }
        XCTAssertEqual(mark(idea("a", ["status": "building", "owner": "A thread"])), "building")
        XCTAssertEqual(mark(idea("a", ["status": "building"])), "asked", "a build nobody owns is nobody's")
        XCTAssertEqual(mark(idea("a", ["status": "later", "due": "2026-12-20"])), "later")
        XCTAssertEqual(mark(idea("a", ["status": "parked"]) { $0.who = "unclear" }), "parked")
        XCTAssertEqual(mark(idea("a")), "asked")
        XCTAssertEqual(mark(idea("a") { $0.done = today }), "done")
    }

    func testBesideTheList() {
        let items = [idea("w1", ["status": "waiting", "waits": "?"]), idea("b", ["status": "building", "owner": "T"]), idea("w2", ["status": "waiting", "waits": "?"]), idea("plain"),
                     idea("s1", ["status": "shipped"]) { $0.done = "2026-12-20" }, idea("s2", ["status": "shipped"]) { $0.done = "2026-12-27" },
                     idea("old", ["status": "shipped"]) { $0.done = "2026-12-01" }]
        XCTAssertEqual(Roadmap.stand(Roadmap.rows(items, today: today)).map { "\($0.name) \($0.count) \($0.first)" }, ["Needs you 2 w1", "Being built 1 b"])
        XCTAssertEqual(Roadmap.shortLine(Roadmap.stand(Roadmap.rows(items, today: today))), "3 open · 2 need you · 1 being built")
        XCTAssertEqual(Roadmap.shippedLately(items, today: today).map(\.id), ["s2", "s1"])
        XCTAssertEqual(Roadmap.addedWords(idea("a", added: "2026-12-23") { $0.from = "iPhone" }, today: today), "By you · Wed 23 Dec · iPhone")
        XCTAssertEqual(Roadmap.addedWords(idea("a", ["ref": "x"], added: today), today: today), "By Claude · today")
    }

    func testKeepOnlyTouchesIt() {
        let items = [idea("a", ["status": "asked"], added: "2026-12-01")]
        let kept = Roadmap.keep(items, "a", now: "2026-12-28T09:00:00Z")
        XCTAssertEqual(Roadmap.staleDays(items[0], today: today), 27)
        XCTAssertEqual(Roadmap.staleDays(kept[0], today: today), 0)
        XCTAssertEqual(kept[0].extra, items[0].extra)
    }
}
