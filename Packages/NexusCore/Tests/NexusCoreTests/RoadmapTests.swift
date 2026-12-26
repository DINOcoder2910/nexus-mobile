import XCTest
@testable import NexusCore

/// Roadmap on the iPad and iPhone: the ask keys the laptop and the connector write (ideas.rs, update_idea) read back, the asks by
/// where they stand (roadmap.ts standing), and a change here keeping every other line as written.
final class RoadmapTests: XCTestCase {
    let file = """
    # Ideas: anything you want to do or try. Claude sorts new ones into topics in batches; what you wrote stays in "text".
    # Edit them in Nexus (Customize › Ideas, the iPad's Ideas) or here.
    ideas:
      - id: rq1
        text: Homework radar
        title: Homework radar
        topic: Nexus
        added: 2026-12-02
        status: "waiting"
        waits: "Go for Mail round 3?"
      - id: rq2
        text: Talk to Claude voice mode
        status: asked
        next: Rebase and ship
      - id: rq3
        text: Switch the Google connector
        status: later
        due: 2000-01-01
      - id: rq4
        text: The browser, round 3
        title: Browser round 3
        status: built
        owner: "https://claude.ai/code/project/x?thread=y"
        branch: claude/project-thread-o572q9
      - id: rq5
        text: CAD app
        status: later
        due: 2999-01-01
      - id: rq6
        text: One place for my asks
        status: building
        owner: Stop asks from getting lost
        ref: ledger-66
      - id: rq7
        text: learn to juggle
        topic: Life
        organised: 2026-12-01
      - id: rq8
        text: Old ask
        status: shipped
        done: 2026-12-01

    """

    func testAsksReadAndStandByWhereTheyAre() {
        let items = Ideas.parse(file).items
        XCTAssertEqual(Roadmap.get(items[0], "waits"), "Go for Mail round 3?")
        XCTAssertEqual(Roadmap.status(items[0]), "waiting")
        XCTAssertEqual(Roadmap.get(items[2], "due"), "2000-01-01")
        let s = Roadmap.sections(items, today: "2026-12-06")
        XCTAssertEqual(s.map(\.key), ["waiting", "asked", "building", "built", "later"])
        XCTAssertEqual(s[1].asks.map(\.id), ["rq2", "rq3"], "a later whose day came is nobody's")
        XCTAssertEqual(s[4].asks.map(\.id), ["rq5"])
        XCTAssertFalse(Roadmap.isAsk(items[6]), "a plain idea")
        XCTAssertFalse(Roadmap.isAsk(items[7]), "shipped is done")
        XCTAssertEqual(Roadmap.countLine(items, today: "2026-12-06"), "6 open asks: 1 waits on you, 2 with nobody on them, 1 built, shipping by itself")
    }

    func testOwnerUnclearComesFirstUntilHePicks() {
        // Dec 8: his "an owner unclear thing as well as you or me"
        var items = Ideas.parse(file).items
        items = Ideas.setWho(items, "rq2", "unclear", now: "T")
        let s = Roadmap.sections(items, today: "2026-12-06")
        XCTAssertEqual(s.map(\.key), ["unclear", "waiting", "asked", "building", "built", "later"])
        XCTAssertEqual(s[0].asks.map(\.id), ["rq2"])
        XCTAssertEqual(s[2].asks.map(\.id), ["rq3"], "and only there")
        XCTAssertEqual(Roadmap.countLine(items, today: "2026-12-06"), "6 open asks: 1 owner unclear, 1 waits on you, 1 with nobody on it, 1 built, shipping by itself")
        items = Ideas.setWho(items, "rq2", "claude", now: "T")
        XCTAssertEqual(Roadmap.sections(items, today: "2026-12-06").map(\.key), ["waiting", "asked", "building", "built", "later"])
    }

    func testAChangeKeepsTheRestAndShippedTicksItDone() {
        let items = Ideas.parse(file).items
        var next = Roadmap.set(items, "rq6", ["status": "built", "next": "Waits on ship it"], today: "2026-12-06", now: "2026-12-06T10:00:00Z")
        let x = next.first { $0.id == "rq6" }!
        XCTAssertEqual(Roadmap.status(x), "built")
        XCTAssertEqual(Roadmap.get(x, "next"), "Waits on ship it")
        XCTAssertEqual(Roadmap.get(x, "ref"), "ledger-66", "kept")
        XCTAssertEqual(x.extra.map(\.key), ["status", "owner", "next", "ref"], "in the laptop's order")
        XCTAssertEqual(x.edited, "2026-12-06T10:00:00Z")
        // the other ideas' lines exactly as they were
        let out = Ideas.serialize(next)
        XCTAssertEqual(Roadmap.get(Ideas.parse(out).items.first { $0.id == "rq4" }!, "owner"), "https://claude.ai/code/project/x?thread=y", out)
        XCTAssertTrue(out.contains("  - id: rq7\n    text: learn to juggle\n    topic: Life\n    organised: 2026-12-01\n"), out)
        XCTAssertEqual(Roadmap.status(Ideas.parse(out).items.first { $0.id == "rq6" }!), "built", "reads back")
        // shipped ticks it done; the same again changes nothing
        next = Roadmap.set(next, "rq4", ["status": "shipped"], today: "2026-12-06", now: nil)
        XCTAssertEqual(next.first { $0.id == "rq4" }!.done, "2026-12-06")
        XCTAssertEqual(Roadmap.set(next, "rq4", ["status": "shipped"], today: "2026-12-06", now: nil), next)
        // back from shipped: not done any more
        next = Roadmap.set(next, "rq4", ["status": "built"], today: "2026-12-06", now: nil)
        XCTAssertNil(next.first { $0.id == "rq4" }!.done)
        // a key taken away, an unknown status refused
        next = Roadmap.set(next, "rq4", ["branch": nil, "status": "nonsense"], today: "2026-12-06", now: nil)
        XCTAssertNil(Roadmap.get(next.first { $0.id == "rq4" }!, "branch"))
        XCTAssertEqual(Roadmap.status(next.first { $0.id == "rq4" }!), "built")
    }

    func testHisAnswerStaysOnTheAsk() {
        let items = Ideas.parse(file).items
        let next = Roadmap.answer(items, "rq1", "Yes, go", today: "2026-12-06", now: nil)
        let x = next.first { $0.id == "rq1" }!
        XCTAssertEqual(Roadmap.get(x, "answer"), "Yes, go")
        XCTAssertEqual(Roadmap.get(x, "answered"), "2026-12-06")
        XCTAssertEqual(Roadmap.answer(items, "rq1", "  ", today: "2026-12-06", now: nil), items, "nothing typed: nothing")
    }

    /// who added each ask (roadmap.ts addedByClaude): a thread's ref or `from` a Claude is Claude's, the rest his own
    func testEachAskSaysWhoAddedIt() {
        let items = Ideas.parse(file).items
        let by = { (id: String) in items.first { $0.id == id }! }
        XCTAssertEqual(Roadmap.addedLine(by("rq1")), "Added by you 2026-12-02")
        XCTAssertTrue(Roadmap.addedByClaude(by("rq6")), "a thread's ref")
        var duet = by("rq2"); duet.from = "Claude Duet"
        XCTAssertTrue(Roadmap.addedByClaude(duet))
        var phone = by("rq2"); phone.from = "iPhone"
        XCTAssertEqual(Roadmap.addedLine(phone), "Added by you")
    }

    /// a suggestion from the daily run (Dec 10): not an ask until he accepts it; its reason and rule kept; Not now parks it
    func testASuggestionIsNotAnAskUntilAccepted() {
        let text = "ideas:\n  - id: sg1\n    text: Build the iPad half in the same thread\n    status: suggested\n    why: \"two iPad halves were missed\"\n    rule: memory\n"
        let items = Ideas.parse(text).items
        XCTAssertTrue(Roadmap.isSuggested(items[0]))
        XCTAssertFalse(Roadmap.isAsk(items[0]))
        XCTAssertEqual(Roadmap.get(items[0], "why"), "two iPad halves were missed")
        XCTAssertEqual(Roadmap.ruleWord(Roadmap.get(items[0], "rule")!), "Project memory")
        let taken = Roadmap.set(items, "sg1", ["status": "asked"], today: "2026-12-10", now: nil)
        XCTAssertTrue(Roadmap.isAsk(taken[0]))
        XCTAssertFalse(Roadmap.isSuggested(taken[0]))
        XCTAssertEqual(Roadmap.get(taken[0], "why"), "two iPad halves were missed", "the reason stays")
        let parked = Roadmap.set(items, "sg1", ["status": "parked"], today: "2026-12-10", now: nil)
        XCTAssertEqual(Roadmap.status(parked[0]), "parked")
    }

    /// An answer over more lines reads whole and is written back as it was; a key left empty is not there.
    func testAnAnswerOverLinesAndAnEmptyKey() {
        let file = "ideas:\n  - id: a\n    text: ask\n    status: building\n    owner: null\n    answer: |-\n      Yes, do it\n      then ship\n    due: 2026-12-30\n"
        let x = Ideas.parse(file).items
        XCTAssertEqual(Roadmap.get(x[0], "answer"), "Yes, do it\nthen ship")
        XCTAssertEqual(Roadmap.get(x[0], "due"), "2026-12-30")
        XCTAssertNil(Roadmap.get(x[0], "owner"))
        XCTAssertNil(Roadmap.get(Ideas.parse(file.replacingOccurrences(of: "owner: null", with: "owner:")).items[0], "owner"))
        XCTAssertEqual(Roadmap.standing(x[0], today: "2026-12-26"), "asked")
        XCTAssertTrue(Ideas.serialize(x).hasSuffix(file))
    }
}
