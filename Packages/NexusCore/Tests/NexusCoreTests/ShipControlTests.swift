import XCTest
@testable import NexusCore

/// Shipping settings and the ship line (ShipControl), the same as the laptop's shipctl.rs and shipwords.ts (nexus
/// dev/unit-shipping-control.mjs, desktop/tests/claude.mjs "roadmap ships: Shipping").
final class ShipControlTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-12T14:00:00Z")!
    func iso(_ secondsAgo: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo)) }

    func testNoFileReadsAsNormalAndLight() throws {
        let c = ShipControl.read(nil)
        XCTAssertEqual(c.g14Mode, "normal"); XCTAssertEqual(c.high, 90); XCTAssertEqual(c.low, 20)
        XCTAssertEqual(c.duoMode, "on"); XCTAssertEqual(c.level, 2); XCTAssertTrue(c.sleepAllIn)
        XCTAssertEqual(ShipControl.read(try JSONValue.parse(#"{"format":"x/1","g14":{"mode":"paused"}}"#)).g14Mode, "normal")
        let junk = ShipControl.read(try JSONValue.parse(#"{"format":"nexus-shipping/1","g14":{"mode":"turbo","high":50,"low":40},"duo":{"mode":"max","level":9}}"#))
        XCTAssertEqual(junk.g14Mode, "normal"); XCTAssertEqual(junk.high, 90); XCTAssertEqual(junk.level, 2)
    }

    func testAChangeKeepsTheRestAndAllInRemembersWhen() throws {
        let disk = try JSONValue.parse(#"{"format":"nexus-shipping/1","g14":{"mode":"cycle","high":85,"low":25},"duo":{"mode":"on","level":3}}"#)
        let a = ShipControl.set(disk, duoMode: "all", by: "iPad", now: now)
        XCTAssertEqual(a.g14Mode, "cycle"); XCTAssertEqual(a.high, 85); XCTAssertEqual(a.level, 3); XCTAssertEqual(a.duoAt, iso(0)); XCTAssertEqual(a.by, "iPad")
        let b = ShipControl.set(ShipControl.json(a), level: 8, by: "iPad", now: now.addingTimeInterval(300))
        XCTAssertEqual(b.duoAt, iso(0)); XCTAssertEqual(b.level, 8)
        XCTAssertEqual(ShipControl.set(ShipControl.json(a), level: 9, by: "iPad").level, 3)
        XCTAssertEqual(ShipControl.levels.map(\.name).first, "1 lane"); XCTAssertEqual(ShipControl.levels[6].what, "about 8.5 GB, for when you barely use it"); XCTAssertEqual(ShipControl.levels[3].what, "about 5 GB, low priority, fewer if memory runs short")
        XCTAssertEqual(ShipControl.read(ShipControl.json(b)), b)
        XCTAssertEqual(ShipControl.set(nil, g14Mode: "turbo", by: "iPad").g14Mode, "normal")
    }

    func queue() throws -> JSONValue {
        try JSONValue.parse("""
        { "running": true, "paused": false, "now": { "title": "Show what runs on the G14", "started": "\(iso(660))" },
          "branches": [
            { "name": "c8ghjr", "title": "Show what runs on the G14", "state": "running", "since": "\(iso(2400))", "first": false },
            { "name": "w9dmk1", "title": "GitHub on project pages", "state": "queued", "since": "\(iso(5700))", "first": false },
            { "name": "s7gu6k", "title": "Every action you took, with Undo", "state": "requeued", "since": "\(iso(900))", "first": false },
            { "name": "mhig79", "title": "Econ examples open to full explanations", "state": "queued", "since": "\(iso(1500))", "first": true },
            { "name": "a6qrvt", "title": "Screens live without a restart", "state": "failed", "since": "\(iso(12000))", "first": false }
          ],
          "last": [{ "name": "x1+x2", "ok": true, "at": "\(iso(3600))" }, { "name": "old", "ok": true, "at": "\(iso(90000))" }, { "name": "bad", "ok": false, "at": "\(iso(60))" }] }
        """)
    }

    func testTheShipLine() throws {
        let duo = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(30))","mode":"light","lanes":2,"testing":{"name":"w9dmk1","title":"GitHub on project pages","started":"\#(iso(120))"}}"#)
        let l = ShipControl.line(try queue(), duo: duo, now: now)
        XCTAssertEqual(l.testing.map(\.name), ["c8ghjr", "w9dmk1"])
        XCTAssertEqual(l.testing.map { $0.whereAt ?? "" }, ["G14", "Duo"])
        XCTAssertEqual(l.waiting.map(\.name), ["mhig79", "s7gu6k"], "urgent first, then oldest")
        XCTAssertEqual(l.failed.map(\.name), ["a6qrvt"])
        XCTAssertEqual(l.landed.map(\.name), ["x1", "x2"], "a train's branches, only from the last day, only passes")
    }

    func testEachCardSaysHowManyTimesItFailedAndHowLongItHasBeenTrying() throws {
        let g14 = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(30))","tries":{"s7gu6k":{"since":"\#(iso(27 * 3600))","fails":2,"last":"\#(iso(3600))"},"a6qrvt":{"since":"\#(iso(53 * 3600))","fails":1},"w9dmk1":{"since":"\#(iso(5 * 3600))"}}}"#)
        let l = ShipControl.line(try queue(), duo: nil, g14: g14, now: now)
        let s = try XCTUnwrap(l.waiting.first { $0.name == "s7gu6k" })
        XCTAssertEqual(s.fails, 2)
        XCTAssertEqual(ShipControl.triesWords(s, now: now)?.fails, "failed 2 times")
        XCTAssertEqual(ShipControl.triesWords(s, now: now)?.trying, "trying for 1 d 3 h")
        let f = try XCTUnwrap(l.failed.first)
        XCTAssertEqual(ShipControl.triesWords(f, now: now)?.fails, "failed once")
        XCTAssertEqual(ShipControl.triesWords(f, now: now)?.trying, "trying for 2 d 5 h")
        let w = try XCTUnwrap(l.waiting.first { $0.name == "w9dmk1" })
        XCTAssertNil(ShipControl.triesWords(w, now: now), "never failed: no tries")
        XCTAssertEqual(w.trying, now.addingTimeInterval(-5 * 3600), "waiting from when its name came in, not its newest tip")
        XCTAssertEqual(l.waiting.map(\.name), ["mhig79", "s7gu6k", "w9dmk1"], "urgent first, then by how long each has been trying")
        XCTAssertEqual(ShipControl.span(40 * 60), "40 min"); XCTAssertEqual(ShipControl.span(5 * 3600 + 600), "5 h 10 min"); XCTAssertEqual(ShipControl.span(48 * 3600), "2 d")
    }

    func testWhatAMachineTestsIsACardEvenWhenTheHubDoesNotListIt() throws {
        let duo = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(30))","mode":"light","lanes":2,"testing":{"name":"zz91kq","title":"Spanish verbs drill","started":"\#(iso(120))"}}"#)
        let g14 = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(30))","running":{"names":["c8ghjr"],"title":"Show what runs on the G14","started":"\#(iso(600))"}}"#)
        let l = ShipControl.line(nil, duo: duo, g14: g14, now: now)
        XCTAssertEqual(l.testing.map(\.title), ["Spanish verbs drill", "Show what runs on the G14"])
        XCTAssertEqual(l.testing.map { $0.whereAt ?? "" }, ["Duo", "G14"])
        let line = ShipControl.duoLine(ShipControl.read(nil), word: duo, now: now)
        XCTAssertEqual(line.state, "Testing")
        XCTAssertFalse(line.detail.contains("Spanish"), "the branch is a card, not repeated under the Duo: \(line.detail)")
    }

    func testTheCycleTopsOutUnderTheChargeLimit() throws {
        var c = ShipControl.read(nil)
        c.g14Mode = "cycle"
        let capped = try JSONValue.parse(#"{"phase":"charge","battery":{"percent":55,"ac":true,"cap":60}}"#)
        XCTAssertEqual(ShipControl.cycleTop(c, word: capped), 57)
        XCTAssertEqual(ShipControl.g14Words(c, word: capped), "Gentle (1 lane) until it’s back at 57%")
        XCTAssertEqual(ShipControl.cycleTop(c, word: try JSONValue.parse(#"{"battery":{"percent":55,"ac":true}}"#)), 90, "no limit: the set top")
        XCTAssertEqual(ShipControl.cycleTop(c, word: try JSONValue.parse(#"{"battery":{"percent":20,"ac":true,"cap":22}}"#)), 25, "never under the bottom + 5")
    }

    func testTheLanesReallyRunning() throws {
        let c = ShipControl.read(nil)
        let g14 = try JSONValue.parse(#"{"at":"\#(iso(60))","lanes":4,"running":{"names":["c8ghjr"]},"live":{"here":3,"shared":12,"at":"\#(iso(60))"}}"#)
        let duo = try JSONValue.parse(#"{"at":"\#(iso(30))","mode":"full","testing":{"name":"w9dmk1"},"live":{"here":5,"shared":0,"at":"\#(iso(30))"}}"#)
        let r = ShipControl.runningNow(c, g14: g14, duo: duo, queue: try queue(), now: now)
        XCTAssertEqual(r.lead, "8 lanes running now")
        XCTAssertEqual(r.each, "G14 3 · Duo 5 · plus 12 shared machines, up to 4 lanes each")
        XCTAssertTrue(ShipControl.g14Line(c, word: g14, queue: try queue(), now: now).detail.hasPrefix("3 of 4 lanes and 12 shared machines running"))
        XCTAssertEqual(ShipControl.duoLine(c, word: duo, now: now).detail, "5 lanes running")
        // a count that stopped coming is said, not shown as if it stood
        let old = try JSONValue.parse(#"{"at":"\#(iso(30))","testing":{"name":"w9dmk1"},"live":{"here":5,"shared":0,"at":"\#(iso(1200))"}}"#)
        let o = ShipControl.runningNow(c, g14: g14, duo: old, queue: try queue(), now: now)
        XCTAssertEqual(o.lead, "At least 3 lanes running now")
        XCTAssertTrue(o.each.contains("Duo no count yet"))
        // a machine that tests nothing has none
        XCTAssertEqual(ShipControl.runningNow(c, g14: nil, duo: nil, queue: nil, now: now), .init(total: 0, g14: 0, duo: 0, shared: 0))
    }

    func testTheMachinesInALine() throws {
        var c = ShipControl.read(nil)
        let g14 = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(60))","mode":"normal","lanes":4,"battery":{"percent":72,"ac":true}}"#)
        XCTAssertEqual(ShipControl.g14Line(c, word: g14, queue: try queue(), now: now).state, "Testing")
        XCTAssertTrue(ShipControl.g14Line(c, word: g14, queue: try queue(), now: now).detail.hasPrefix("up to 4 lanes (no count yet)"))
        let waits = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(60))","waits":"the battery is at 22% and falling on its charger"}"#)
        XCTAssertEqual(ShipControl.g14Line(c, word: waits, queue: try JSONValue.parse(#"{"running":true,"branches":[]}"#), now: now), .init(state: "Waiting", tone: .warn, detail: "The battery is at 22% and falling on its charger"))
        c.g14Mode = "paused"
        XCTAssertEqual(ShipControl.g14Line(c, word: g14, queue: try queue(), now: now).state, "Paused")
        c.g14Mode = "cycle"
        XCTAssertEqual(ShipControl.g14Words(c, word: try JSONValue.parse(#"{"phase":"full"}"#)), "Flat out until 20%, then gentle")
        c.duoMode = "off"
        XCTAssertEqual(ShipControl.duoLine(c, word: nil, now: now).state, "Off")
        c.duoMode = "on"
        XCTAssertEqual(ShipControl.duoLine(c, word: nil, now: now).state, "Not heard from")
        let duo = try JSONValue.parse(#"{"format":"nexus-shipping/1","at":"\#(iso(30))","mode":"full","lanes":5,"testing":{"name":"w9dmk1","title":"GitHub on project pages","started":"\#(iso(120))"}}"#)
        XCTAssertEqual(ShipControl.duoLine(c, word: duo, now: now).state, "Testing, all in")
    }
}
