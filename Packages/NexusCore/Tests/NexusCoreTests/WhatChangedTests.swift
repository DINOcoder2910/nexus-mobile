import XCTest
@testable import NexusCore

/// What changed on Home (WhatChanged.swift), by the laptop's rules (nexus `desktop/src/screens/Away.tsx`).
final class WhatChangedTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-22T08:00:00Z")!

    func groups() throws -> [WhatChanged.Group] {
        let since = try JSONValue.parse("""
        {"duet": [{"words": "Planned Redox for today", "t": "2026-12-22"}, {"words": ""}],
         "came": [{"id": "t1", "title": "Trip form"}, {"title": "no id"}],
         "replied": [{"id": "w1", "title": "the reference", "from": "Ms Kirby", "open": {"place": "mail", "at": "18ab"}},
                     {"id": "w2", "title": "the key"}, {"id": "w3", "title": "the lift", "from": "Dad", "open": {"place": "whatsapp", "at": "c1"}}]}
        """)
        let ideas = try JSONValue.parse("""
        {"ideas": [{"id": "a", "title": "Home as a sky", "text": "x", "status": "shipped", "edited": "2026-12-22T07:00:00Z"},
                   {"id": "b", "title": null, "text": "Old one", "status": "shipped", "edited": "2026-12-20T07:00:00Z"},
                   {"id": "c", "text": "Time page", "status": "building", "edited": "2026-12-21T20:30:00.123Z"},
                   {"id": "d", "text": "asked", "status": "asked", "edited": "2026-12-22T07:00:00Z"}, {"id": "e", "text": "no time", "status": "shipped"}]}
        """)
        return WhatChanged.read(since: since, ideas: ideas)
    }

    func testReadsTheFourGroups() throws {
        let all = try groups()
        XCTAssertEqual(all.map(\.kind), [.came, .changed, .shipped, .building])
        XCTAssertEqual(all[0].lines.map { $0.who + $0.text }, ["Ms Kirby replied about the reference", "A reply about the key", "Dad replied about the lift", "Trip form"])
        XCTAssertEqual(all[0].lines.map(\.to), [.mail("18ab"), .task("w2"), .place("whatsapp"), .task("t1")])
        XCTAssertEqual(all[1].lines.map(\.id), ["duet:2026-12-22:Planned Redox for today"])
        XCTAssertEqual(all[2].lines.map(\.text), ["Home as a sky", "Old one"])
    }

    func testShowsWhatMovedSinceHeLooked() throws {
        let all = try groups()
        // nothing seen yet: one night
        let fresh = WhatChanged.Seen.start(at: nil, ids: [], now: now)
        let shown = WhatChanged.shown(all, seen: fresh)
        XCTAssertEqual(shown.map(\.kind), [.came, .changed, .shipped, .building])
        XCTAssertEqual(shown[2].lines.map(\.text), ["Home as a sky"])
        XCTAssertTrue(WhatChanged.replied(shown))
        // long away: three days back at most
        let long = WhatChanged.Seen.start(at: now.addingTimeInterval(-30 * 86400), ids: [], now: now)
        XCTAssertEqual(long.at, now.addingTimeInterval(-3 * 86400))
    }

    func testGotItLeavesNothing() throws {
        let all = try groups()
        let seen = WhatChanged.Seen.start(at: nil, ids: ["came:old"], now: now)
        let after = seen.after(WhatChanged.shown(all, seen: seen), now: now)
        XCTAssertEqual(after.ids.last, "came:old")
        XCTAssertFalse(after.ids.contains { $0.hasPrefix("ask:") }, "an ask is seen by when it moved")
        XCTAssertEqual(WhatChanged.shown(all, seen: after), [])
        XCTAssertFalse(WhatChanged.replied([]))
    }

    func testAnOlderCoreSaysNothing() {
        XCTAssertEqual(WhatChanged.shown(WhatChanged.read(since: nil, ideas: nil), seen: .start(at: nil, ids: [], now: now)), [])
    }
}
