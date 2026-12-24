import XCTest
@testable import NexusCore

/// Even out the week, the week's goals and Compare offers, on a folder of its own each.
final class EvenOutTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-even-\(UUID().uuidString)")
        try write("nexus.yaml", "nexus: 2\n")
        try write("classes/group.yaml", "label: Classes\norder: 1\nkind: class\n")
        try write("classes/chem/workstream.yaml", "id: chem\nname: Chemistry HL\ncolor: green\n")
        try write("inbox.yaml", "tasks: []\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func write(_ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }

    func read(_ rel: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)) ?? "" }

    /// today is Fri 20 Nov 2026; every day is free from 8 am to 10 pm (14 hours)
    func moves(_ days: [String]) -> [WeekPlan.Move] {
        let s = DataFolder.load(dir)
        guard let span = WeekPlan.evenSpan(days) else { return [] }
        let w = WeekPlan.week(Planning(s, today: "2026-11-20"), start: span.start, now: 7 * 60, days: span.count) { _ in [] }
        return WeekPlan.evenOut(w, days: days, off: s.daysOff)
    }

    func words(_ m: [WeekPlan.Move]) -> [String] { m.map { "\($0.task.id) \($0.from.suffix(2)) \($0.to.suffix(2))" } }

    func testOnlyWhatIsOverMovesTheLatestDeadlineFirst() throws {
        try write("classes/chem/tasks.yaml", """
        tasks:
          - {id: t1, title: At a time, plan: ['2026-11-21 09:00'], est: 6h}
          - {id: t2, title: Due Monday, plan: ['2026-11-21'], est: 5h, due: 2026-11-23}
          - {id: t3, title: Due late, plan: ['2026-11-21'], est: 4h, due: 2026-11-30}
          - {id: t4, title: No deadline, plan: ['2026-11-21'], est: 1h}
          - {id: t5, title: Every day, every: {freq: day}, est: 10m}
          - {id: t6, title: No estimate, plan: ['2026-11-21']}

        """)
        // 16h10m planned against the 8 hours the timed task leaves: No deadline, then Due late, then Due Monday (Sunday 22nd only)
        XCTAssertEqual(words(moves(["2026-11-21"])), ["t4 21 22", "t3 21 23", "t2 21 22"])
        XCTAssertEqual(words(moves(["2026-11-22"])), [], "a day that fits keeps its work")
    }

    func testADayOffAndADayItAlreadyHasTakeNothing() throws {
        try write("nexus.yaml", "nexus: 2\ndays_off:\n  - 2026-11-22\n")
        try write("classes/chem/tasks.yaml", """
        tasks:
          - {id: t1, title: Two sittings, plan: ['2026-11-21', '2026-11-23'], est: 8h}
          - {id: t2, title: Long, plan: ['2026-11-21'], est: 9h, due: 2026-11-22}

        """)
        XCTAssertEqual(words(moves(["2026-11-21"])), ["t1 21 24"])
    }

    func testTheWeekIsOneStepWithOneUndo() throws {
        let chem = """
        tasks:
          - {id: t1, title: Long, plan: ['2026-11-21'], est: 10h}
          - {id: t2, title: Longer, plan: ['2026-11-21'], est: 11h, due: 2026-12-20}
          # his own words stay
          - {id: t3, title: Sunday, plan: ['2026-11-22'], est: 8h}

        """
        let inbox = "tasks:\n  - {id: i1, title: Also Sunday, plan: ['2026-11-22'], est: 8h}\n"
        try write("classes/chem/tasks.yaml", chem)
        try write("inbox.yaml", inbox)
        let m = moves(["2026-11-22", "2026-11-21"])
        XCTAssertEqual(words(m).first, "t1 21 23", "Saturday first, to the day with room")
        XCTAssertEqual(m.count, 2)
        XCTAssertEqual(m.last?.from, "2026-11-22")
        XCTAssertEqual(moves(m.map(\.from)), m, "the same answer again until it is written")
        let ed = TaskEditor(root: dir)
        let c = try ed.setPlans(WeekPlan.plans(after: m), in: DataFolder.load(dir), message: "Moved 2 tasks")
        XCTAssertEqual(moves(["2026-11-21", "2026-11-22"]), [], "every day fits now")
        XCTAssertTrue(read("classes/chem/tasks.yaml").contains("# his own words stay"))
        try ed.undo(c)
        XCTAssertEqual(read("classes/chem/tasks.yaml"), chem)
        XCTAssertEqual(read("inbox.yaml"), inbox)
    }

    func testATaskThatMovesOnKeepsItsOtherDays() {
        var t = NexusTask(id: "x", title: "x", file: "inbox.yaml", workstream: nil)
        t.plan = [PlanEntry(day: "2026-11-21", time: nil), PlanEntry(day: "2026-11-28", time: "09:00")]
        let p = WeekPlan.plans(after: [.init(task: t, from: "2026-11-21", to: "2026-11-22", minutes: 60), .init(task: t, from: "2026-11-22", to: "2026-11-24", minutes: 60)])
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.plan.map(\.raw), ["2026-11-28 09:00", "2026-11-24"])
    }

    // MARK: the week's goals

    func testGoalsReadAndWriteAsTheLaptopDoes() {
        let file = "# Goals for the week\n\n- [x] Finish the draft\n- [ ] Run twice\n- plain words\nnot a goal\n- [ ]\n"
        let g = WeekGoals.parse(file)
        XCTAssertEqual(g, [.init(text: "Finish the draft", done: true), .init(text: "Run twice"), .init(text: "plain words"), .init(text: "[ ]")])
        XCTAssertEqual(WeekGoals.text(Array(g.prefix(2)) + [.init(text: "  ")]), "# Goals for the week\n\n- [x] Finish the draft\n- [ ] Run twice\n")
        XCTAssertEqual(WeekGoals.path("2026-11-16"), "reviews/2026-11-16.goals.md")
    }

    func testWhoseWeekTheDaysAre() {
        let run = { (a: String, n: Int) in WeekGoals.monday(of: (0..<n).map { Days.add(a, $0) }) }
        XCTAssertEqual(run("2026-11-18", 7), "2026-11-16", "Wednesday's week ahead: five days of this one")
        XCTAssertEqual(run("2026-11-22", 7), "2026-11-23", "Sunday's week ahead is next week's")
        XCTAssertEqual(run("2026-11-22", 2), "2026-11-23", "a tie goes to the later week")
        XCTAssertEqual(run("2026-11-18", 35), "2026-11-16", "the Month, its first week")
        XCTAssertNil(run("2026-11-18", 0))
    }

    func testAnAmountAsTyped() {
        XCTAssertEqual(["4.50", "$1,200", "4,50", "1,000", "12", " ₹450 "].map(MoneyMap.typedAmount), [4.5, 1200, 4.5, 1000, 12, 450])
        XCTAssertEqual(["", "0", "-4", "4.5.1", "four", "inf"].map(MoneyMap.typedAmount), Array(repeating: nil, count: 6))
    }

    // MARK: Compare offers

    func testOffersSideBySide() throws {
        try write("applications/group.yaml", "label: Applications\norder: 2\nkind: school\n")
        let head = { (id: String) in "id: \(id)\nname: \(id.capitalized)\nstatus: active\napplying: true\nround: rd\napplied: 2026-11-01\n" }
        try write("applications/oak/workstream.yaml", head("oak") + "decision: {result: admitted, at: 2026-11-10}\noffer: {cost: 90000, need: 30000, merit: 10000, deposit: 500, reply: 2026-11-25}\n")
        try write("applications/elm/workstream.yaml", head("elm") + "decision: {result: admitted, at: 2026-11-10}\noffer: {cost: 60000, merit: 20000, loans: 5500}\n")
        try write("applications/ash/workstream.yaml", head("ash") + "decision: {result: admitted, at: 2026-11-10}\n")
        try write("applications/fir/workstream.yaml", head("fir") + "decision: {result: denied, at: 2026-11-10}\n")
        for s in ["oak", "elm", "ash", "fir"] { try write("applications/\(s)/tasks.yaml", "tasks: []\n") }
        let m = AppsModel(DataFolder.load(dir), read: { self.read($0) }, today: "2026-11-20")
        let a = OfferTable.admits(m.schools)
        XCTAssertEqual(a.map(\.id), ["elm", "oak", "ash"], "the cheapest first, no offer yet last")
        let rows = OfferTable.rows(a, today: "2026-11-20", uni: { UniRow(key: $0.id, u: nil, s: $0, dropped: nil, t: nil) }, notes: { $0.id == "oak" ? "Good labs\n" : "" })
        XCTAssertEqual(rows.map(\.id), ["net", "four", "cost", "grants", "loans", "reply", "notes"], "a row nobody has anything for stays away")
        let cell = { (r: String) in rows.first { $0.id == r }?.cells ?? [] }
        XCTAssertEqual(cell("net").map(\.text), ["$40,000", "$50,000", "·"])
        XCTAssertEqual(cell("net").map(\.tone), [.best, .plain, .none])
        XCTAssertEqual(cell("four").first?.text, "$160,000")
        XCTAssertEqual(cell("grants").map(\.note), [nil, "need-based $30,000, merit $10,000", nil])
        XCTAssertEqual(cell("reply")[1].tone, .near)
        XCTAssertEqual(cell("reply")[1].note, "5 days left, $500 deposit")
        XCTAssertTrue(cell("reply")[0].text.hasSuffix("(usual)"))
        XCTAssertEqual(cell("notes")[1].text, "Good labs")
    }
}
