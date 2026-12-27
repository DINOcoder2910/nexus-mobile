import XCTest
@testable import NexusCore

/// What the G14 runs and his Update presses (G14Parts), the same cases as the laptop's g14parts.rs and desktop/tests/claude.mjs
/// "roadmap ships: the G14 in What you're on".
final class G14PartsTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z")!
    func iso(_ hoursAgo: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-hoursAgo * 3600)) }
    var today: String { Days.iso(now) }

    func parse(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }
    func word(_ parts: [String], waits: String = "", at: Double = 0) throws -> G14Parts.Word {
        let f = try parse(#"{"format":"nexus-parts/1","at":"\#(iso(at))","waits":"\#(waits)","parts":[\#(parts.joined(separator: ","))]}"#)
        return try XCTUnwrap(G14Parts.word(f))
    }
    func part(_ key: String, _ label: String, newer: Int? = nil, newerAt: Double = 1, state: String = "ok", up: Bool = true, note: String = "",
              last: String = "null", sha: String? = "4d1f0c2a9be7") -> String {
        let n = newer.map { #"{"sha":"b","at":"\#(iso(newerAt))","changes":\#($0)}"# } ?? "null"
        let s = sha.map { "\"\($0)\"" } ?? "null", built = sha == nil ? "null" : "\"\(iso(24 * 9))\""
        return #"{"key":"\#(key)","label":"\#(label)","what":"w","sha":\#(s),"built":\#(built),"newer":\#(n),"state":"\#(state)","up":\#(up),"note":"\#(note)","last":\#(last)}"#
    }
    /// the laptop's Rust tests' word
    func small() throws -> G14Parts.Word {
        try word([part("hub", "Sync hub", newer: 4), part("search", "Search by meaning", newer: 1, state: "failed"),
                  part("sync", "Sync agent"), part("queue", "Ship queue", newer: 2, state: "self")])
    }
    /// the laptop's screen test's mixed state
    func mixed(waits: String = "") throws -> G14Parts.Word {
        try word([part("hub", "Sync hub", newer: 4, note: "Goes in when nobody is using the G14"),
                  part("helpers", "Hub helpers", newer: 1, newerAt: 26),
                  part("connector", "Claude connector", newer: 2, state: "building"),
                  part("search", "Search by meaning", newer: 3, state: "failed",
                       last: #"{"at":"\#(iso(1))","ok":false,"sha":"b","back":true,"why":"it didn’t answer within a minute"}"#),
                  part("nexus", "Nexus on the G14"), part("keepalive", "Keep-alive", sha: nil), part("queue", "Ship queue", state: "self")], waits: waits)
    }
    func row(_ key: String, _ w: G14Parts.Word, _ s: G14Parts.Settings = .init()) throws -> G14Parts.Row {
        G14Parts.row(try XCTUnwrap(w.parts.first { $0.key == key }), w, s, today: today)
    }
    func lines(_ r: G14Parts.Row) -> [String] { r.lines.map(\.text) }

    func testNoFileUpdatesByItself() throws {
        for f in [nil, try parse("{}"), try parse(#"{"format":"nexus-parts/1","auto":"no"}"#), try parse(#"{"format":"nexus-parts/9","auto":false}"#)] {
            let s = G14Parts.read(f)
            XCTAssertTrue(s.auto); XCTAssertEqual(s.ask, [:])
        }
        let off = G14Parts.read(try parse(#"{"format":"nexus-parts/1","auto":false,"ask":{"hub":"t","x":3}}"#))
        XCTAssertFalse(off.auto); XCTAssertEqual(off.ask, ["hub": "t"])
    }

    func testAChangeKeepsTheOtherAsksAndAllTakesWhatIsNewer() throws {
        let disk = try parse(#"{"format":"nexus-parts/1","by":"laptop","auto":false,"ask":{"sync":"2026-12-23T10:00:00Z"}}"#)
        let w = try small(), at = "2026-12-24T12:00:00.000Z"
        let a = try G14Parts.set(disk, word: w, update: .part("hub"), by: "iPad", now: now)
        XCTAssertFalse(a.auto); XCTAssertEqual(a.ask, ["sync": "2026-12-23T10:00:00Z", "hub": at]); XCTAssertEqual(a.by, "iPad"); XCTAssertEqual(a.at, at)
        let b = try G14Parts.set(G14Parts.json(a), word: w, auto: true, by: "iPhone", now: now.addingTimeInterval(60))
        XCTAssertTrue(b.auto); XCTAssertEqual(b.ask, a.ask); XCTAssertEqual(b.by, "iPhone")
        XCTAssertEqual(try G14Parts.set(nil, word: w, update: .all, by: "iPad", now: now).ask, ["hub": at, "search": at])
        XCTAssertThrowsError(try G14Parts.set(nil, word: w, update: .part("nothing"), by: "iPad"))
        XCTAssertThrowsError(try G14Parts.set(nil, word: w, update: .part("queue"), by: "iPad")) { e in
            XCTAssertEqual((e as? G14Parts.Refused)?.why, "Ship queue updates itself")
        }
        XCTAssertThrowsError(try G14Parts.set(nil, word: nil, update: .part("hub"), by: "iPad"), "no word from the G14: nothing to ask for")
        XCTAssertEqual(G14Parts.json(a).text, #"{"format":"nexus-parts/1","at":"\#(at)","by":"iPad","auto":false,"ask":{"hub":"\#(at)","sync":"2026-12-23T10:00:00Z"}}"#)
        XCTAssertEqual(G14Parts.read(G14Parts.json(b)), b)
    }

    func testAnUnknownFormatIsNoWord() throws {
        XCTAssertNil(G14Parts.word(nil))
        XCTAssertNil(G14Parts.word(try parse(#"{"format":"nexus-parts/9","parts":[]}"#)))
    }

    func testAllCurrentIsQuiet() throws {
        let w = try word([part("hub", "Sync hub"), part("nexus", "Nexus on the G14"), part("queue", "Ship queue", state: "self")])
        XCTAssertEqual(G14Parts.head(w, .init()), .init(text: "Everything is up to date", more: "", tone: .quiet, all: false))
        let hub = try row("hub", w)
        XCTAssertEqual(hub.version, "\(Days.label(Days.iso(now.addingTimeInterval(-24 * 9 * 3600)))) · 4d1f0c2")
        XCTAssertEqual(hub.lines, []); XCTAssertNil(hub.press)
        XCTAssertEqual(lines(try row("queue", w)), ["Updates itself"])
        XCTAssertEqual(G14Parts.stale(w, now: now), ""); XCTAssertFalse(G14Parts.moving(w, .init()))
    }

    func testTheMixedState() throws {
        let w = try mixed()
        let h = G14Parts.head(w, .init())
        XCTAssertEqual(h.text, "Updating the Claude connector…"); XCTAssertEqual(h.tone, .busy); XCTAssertTrue(h.all)
        XCTAssertEqual(h.more, "Search by meaning couldn’t update: the old version is back and works · 2 updates ready · 1 version not known yet")
        XCTAssertTrue(G14Parts.moving(w, .init()))
        let hub = try row("hub", w), helpers = try row("helpers", w), connector = try row("connector", w), search = try row("search", w)
        XCTAssertEqual(lines(hub).last, "Goes in when nobody is using the G14."); XCTAssertEqual(hub.press, "Update")
        XCTAssertTrue(lines(hub)[0].hasPrefix("4 changes newer, ")); XCTAssertTrue(lines(helpers)[0].hasPrefix("1 change newer, "))
        XCTAssertEqual(lines(connector), ["Building the new version…"]); XCTAssertNil(connector.press)
        XCTAssertEqual(lines(search), ["Couldn’t update: it didn’t answer within a minute.", "The old version is back and works."])
        XCTAssertEqual(search.lines.map(\.bad), [true, false]); XCTAssertEqual(search.press, "Try again"); XCTAssertEqual(search.tone, .bad)
        XCTAssertEqual(try row("keepalive", w).version, "Not known")
    }

    func testAskedForUntilTheNextTry() throws {
        let w = try mixed()
        let s = try G14Parts.set(nil, word: w, update: .part("hub"), by: "iPad", now: now)
        XCTAssertEqual(lines(try row("hub", w, s)), ["Asked for. Goes in when nobody is using the G14."]); XCTAssertNil(try row("hub", w, s).press)
        let busy = try mixed(waits: "a ship is running: updates go in after it")
        let all = try G14Parts.set(G14Parts.json(s), word: busy, update: .all, by: "iPad", now: now)
        XCTAssertEqual(lines(try row("search", busy, all)), ["Asked for. A ship is running: updates go in after it."])
        XCTAssertTrue(G14Parts.head(busy, all).more.hasPrefix("3 updates asked for")); XCTAssertFalse(G14Parts.head(busy, all).all)
        // a press older than the part's last try is answered: the button is back
        let old = try G14Parts.set(nil, word: w, update: .part("search"), by: "iPad", now: now.addingTimeInterval(-2 * 3600))
        XCTAssertEqual(try row("search", w, old).press, "Try again")
        let plain = try word([part("hub", "Sync hub", newer: 0)])
        XCTAssertEqual(lines(try row("hub", plain, s)), ["Asked for. It goes in when the G14 next looks."])
        XCTAssertTrue(lines(try row("hub", plain))[0].hasPrefix("A newer one, "))
    }

    func testStoppedAndStale() throws {
        let w = try word([part("hub", "Sync hub", up: false)], at: 5)
        XCTAssertEqual(G14Parts.head(w, .init()).text, "The Sync hub isn’t running")
        XCTAssertEqual(lines(try row("hub", w)), ["It isn’t running."])
        XCTAssertEqual(G14Parts.stale(w, now: now), "The G14 last answered 5 h ago, so this may have changed.")
        XCTAssertEqual(G14Parts.head(try word([part("helpers", "Hub helpers", up: false)]), .init()).text, "The Hub helpers aren’t running")
        XCTAssertEqual(G14Parts.stale(G14Parts.Word(), now: now), "The G14 last answered a while ago, so this may have changed.")
        XCTAssertEqual(G14Parts.stale(nil, now: now), "")
        XCTAssertEqual(G14Parts.head(try word([part("keepalive", "Keep-alive", sha: nil)]), .init()).text, "No updates ready")
    }
}
