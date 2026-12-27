import XCTest
@testable import NexusCore

/// The Coach in Live help: the plan it picks, what it sends, which answers count and what folds.
final class CallCoachTests: XCTestCase {
    private let today = "2026-12-24"
    private let yesterday = "2026-12-23"

    private func said(_ n: Int) -> [CallCoach.Line] { (0..<n).map { CallCoach.Line(i: $0, who: "Room", text: "line \($0)") } }
    private func ids(_ q: CallCoach.Question?, _ key: String) -> [Double] { (q?.args[key]?.array ?? []).compactMap { $0["i"]?.number } }
    private func tip(_ say: String = "", answer: String = "", watch: String = "", done: [String] = []) -> JSONValue {
        .object([("say", .string(say)), ("why", .string("")), ("answer", .string(answer)), ("about", .string(answer.isEmpty ? "" : "the price")),
                 ("watch", .string(watch)), ("done", .array(done.map { .string($0) }))])
    }

    func testThePlanForTheEventComesFirstThenAFreshUnusedOne() {
        let fresh = CallCoach.Plan(path: "calls/a.md", title: "Rent", made: yesterday)
        let used = CallCoach.Plan(path: "calls/b.md", title: "Old", made: today, used: true)
        let old = CallCoach.Plan(path: "calls/c.md", title: "Site", made: "2026-12-01", forWhat: "Call with Ann")
        func pick(_ p: [CallCoach.Plan], _ e: String?) -> String? { CallCoach.pick(p, event: e, today: today, yesterday: yesterday)?.path }
        XCTAssertEqual(pick([used, fresh, old], "Call with Ann, 17:00–17:30"), "calls/c.md")
        XCTAssertEqual(pick([used, fresh, old], nil), "calls/a.md")
        XCTAssertEqual(pick([used, fresh, old], "Planning, 17:00"), "calls/a.md")
        XCTAssertNil(pick([used, old], nil))
        // "Ann" isn't "Planning"
        XCTAssertNil(pick([CallCoach.Plan(path: "calls/d.md", title: "x", made: "2026-12-01", forWhat: "Ann")], "Planning"))
    }

    func testHisOwnPickStays() {
        var c = CallCoach()
        let p = [CallCoach.Plan(path: "calls/a.md", title: "Rent", made: today, want: "20k")]
        c.setPlans(p, event: nil, today: today, yesterday: yesterday)
        XCTAssertEqual(c.picked, "calls/a.md")
        XCTAssertEqual(c.wants.map(\.text), ["20k"])
        c.choose(nil)
        c.setPlans(p, event: nil, today: today, yesterday: yesterday)
        XCTAssertNil(c.picked)
        XCTAssertTrue(c.wants.isEmpty)
        var d = CallCoach()
        d.setPlans(p, event: nil, today: today, yesterday: yesterday, usedHere: ["calls/a.md"])
        XCTAssertNil(d.picked, "used on this device already")
    }

    func testAQuestionHoldsTheNewLinesTheOnesBeforeAndWhatIsKnown() {
        var c = CallCoach()
        XCTAssertNil(c.next(said(3), notes: []), "off")
        c.turnOn(lines: 40)
        c.choose("calls/a.md")
        c.setGoal("  a lower price ")
        let q = c.next(said(40), notes: [.init(at: 3, text: "they have two offers")])
        XCTAssertEqual(ids(q, "lines"), [36, 37, 38, 39])
        XCTAssertEqual(ids(q, "before"), (16..<36).map(Double.init))
        XCTAssertEqual(q?.args["plan"]?.string, "calls/a.md")
        XCTAssertEqual(q?.args["goal"]?.string, "a lower price")
        XCTAssertEqual(q?.args["notes"]?.array?.first?["text"]?.string, "they have two offers")
        XCTAssertNil(q?.args["told"])
        XCTAssertNil(c.next(said(41), notes: []), "one question at a time")
        c.answered(q!.number, tip("Say this."))
        XCTAssertNil(c.next(said(40), notes: []), "nothing new")
        let r = c.next(said(42), notes: [])
        XCTAssertEqual(ids(r, "lines"), [40, 41])
        XCTAssertEqual(r?.args["told"]?.array?.compactMap(\.string), ["Say this."])
    }

    func testNeitherAPlanNorASentenceIsNeeded() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        let q = c.next(said(1), notes: [])
        XCTAssertEqual(q?.args.object?.map(\.0), ["lines"])
    }

    func testAnEmptyAnswerChangesNothingAndAWarningKeepsTheLine() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        c.answered(c.next(said(1), notes: [])!.number, tip("First."))
        c.answered(c.next(said(2), notes: [])!.number, tip())
        XCTAssertEqual(c.tip?.say, "First.")
        XCTAssertTrue(c.earlier.isEmpty)
        c.answered(c.next(said(3), notes: [])!.number, tip(watch: "Below your limit."))
        XCTAssertEqual(c.tip?.say, "First.")
        XCTAssertEqual(c.tip?.watch, "Below your limit.")
        c.answered(c.next(said(4), notes: [])!.number, tip(answer: "Ninety."))
        XCTAssertEqual(c.tip?.answer, "Ninety.")
        XCTAssertEqual(c.tip?.watch, "")
        XCTAssertEqual(c.earlier.map(\.say), ["First."])
    }

    func testALateAnswerNeverCounts() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        let old = c.next(said(1), notes: [])!
        c.choose("calls/a.md")
        let new = c.next(said(1), notes: [])!
        XCTAssertTrue(c.answered(new.number, tip("New.")))
        XCTAssertFalse(c.answered(old.number, tip("Old.")))
        XCTAssertFalse(c.failed(old.number))
        XCTAssertEqual(c.tip?.say, "New.")
        let off = c.next(said(2), notes: [])!
        c.turnOff()
        XCTAssertFalse(c.answered(off.number, tip("Off.")))
        c.turnOn(lines: 2)
        XCTAssertFalse(c.answered(off.number, tip("Off.")))
        XCTAssertEqual(c.tip?.say, "New.")
    }

    func testLinesThatGotNoAnswerGoAgainWithTheNextOne() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        c.failed(c.next(said(2), notes: [])!.number)
        XCTAssertNil(c.next(said(2), notes: []), "no asking over and over")
        XCTAssertEqual(ids(c.next(said(3), notes: []), "lines"), [0, 1, 2])
    }

    func testWantsTick() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        c.setWants(["Rs 80,000 or more for the website", "Half now"])
        c.answered(c.next(said(1), notes: [])!.number, tip(done: ["rs 80,000 or more for the website.", "A call on Monday"]))
        XCTAssertEqual(c.wants.map(\.done), [true, false, true])
        XCTAssertEqual(c.wants.last?.text, "A call on Monday")
        XCTAssertNil(c.tip)
    }

    func testAPlanTheLaptopCannotRead() {
        var c = CallCoach()
        c.turnOn(lines: 0)
        c.choose("calls/gone.md")
        c.answered(c.next(said(1), notes: [])!.number, tip("Hi.").setting("noPlan", .bool(true)))
        XCTAssertTrue(c.planUnread)
        XCTAssertFalse(c.planUsed)
        c.answered(c.next(said(2), notes: [])!.number, tip())
        XCTAssertFalse(c.planUnread)
        XCTAssertTrue(c.planUsed)
    }

    func testTheWantsInAPlansFile() {
        let t = "---\r\ntitle: Site\r\n---\r\n# Site\r\n## What I want\r\n- **Rs 90,000** for the site\r\n* [ ] Half now\r\n\r\n## My limit\r\n- 80,000\r\n"
        XCTAssertEqual(CallCoach.wants(in: t), ["Rs 90,000 for the site", "Half now"])
        XCTAssertEqual(CallCoach.wants(in: "no headings"), [])
    }

    func testPlainWordsWhenNoComputerAnswers() {
        XCTAssertEqual(CallCoach.problem(["Nexus doesn't answer meetingCoach for live help.", "The G14 is off."]),
                       "Nexus on the laptop needs its update before Coach can answer.")
        XCTAssertEqual(CallCoach.problem(["The Duo is closed.", "It took too long."]), "It took too long.")
    }

    func testPlansAreReadAsTheLaptopListsThem() throws {
        let v = try JSONValue.parse(#"{"path":"calls/2026-12-24 Site.md","title":"Site","made":"2026-12-24","for":"Mr K","want":"90k","used":["recordings/a"]}"#)
        XCTAssertEqual(CallCoach.Plan(json: v), CallCoach.Plan(path: "calls/2026-12-24 Site.md", title: "Site", made: "2026-12-24", forWhat: "Mr K", want: "90k", used: true))
        XCTAssertNil(CallCoach.Plan(json: .object([])))
    }
}
