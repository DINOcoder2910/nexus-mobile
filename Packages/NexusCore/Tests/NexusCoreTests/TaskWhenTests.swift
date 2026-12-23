import XCTest
@testable import NexusCore

/// The four planning views' "each thing once" rules and Tasks' By day (Dec 20 2026; the laptop's twin is nexus
/// `desktop/tests/fourviews.mjs`): the sections in order, a deadline left out of the Planner's Deadlines row on the day its task is
/// planned, the plan chip left out when it says the deadline's day, and repeats told apart.
final class TaskWhenTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-when-\(UUID().uuidString)")
        func write(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("nexus.yaml", "nexus: 2\n")
        try write("classes/group.yaml", "label: Classes\norder: 1\nkind: class\n")
        try write("classes/chem/workstream.yaml", "id: chem\nname: Chemistry HL\ncolor: green\n")
        // today is Friday 2026-11-20
        try write("classes/chem/tasks.yaml", """
        tasks:
          - {id: w1, title: Past due, due: 2026-11-18}
          - {id: w2, title: Left behind, plan: ['2026-11-18']}
          - {id: w3, title: Planned on its deadline, plan: ['2026-11-20'], due: 2026-11-20}
          - {id: w4, title: Due tomorrow, due: 2026-11-21}
          - {id: w5, title: Planned before its deadline, plan: ['2026-11-21'], due: 2026-11-25}
          - {id: w6, title: In five days, plan: ['2026-11-25']}
          - {id: w7, title: Far off, due: 2026-12-20}
          - {id: w8, title: Someday maybe}
          - {id: w9, title: Flashcards, every: {freq: week, on: [fri]}}
          - {id: wa, title: Due today alone, due: 2026-11-20}
          - {id: wb, title: Planned at a time on its deadline, plan: ['2026-11-22 16:00'], due: 2026-11-22}

        """)
        try write("inbox.yaml", "tasks: []\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func planning() -> Planning { Planning(DataFolder.load(dir), today: "2026-11-20") }

    /// By day, as the laptop's whenOf: late (past its deadline or slipped), else the earlier of its next plan and its deadline.
    func testByDaySections() {
        let p = planning()
        let slipped = Set(TodayPlan.slipped(p).map(\.task.id))
        func when(_ id: String) -> TaskWhen? { p.open.first { $0.id == id }.map { TaskWhen.of($0, today: p.today, slipped: slipped) } }
        XCTAssertEqual(when("w1"), .late, "past its deadline")
        XCTAssertEqual(when("w2"), .late, "planned on a past day and never again: slipped")
        XCTAssertEqual(when("w3"), .today)
        XCTAssertEqual(when("wa"), .today)
        XCTAssertEqual(when("w4"), .tomorrow)
        XCTAssertEqual(when("w5"), .tomorrow, "the plan comes before the deadline")
        XCTAssertEqual(when("w6"), .week)
        XCTAssertEqual(when("w7"), .later)
        XCTAssertEqual(when("w8"), TaskWhen.none)

        let groups = TaskWhen.groups(p.open, today: p.today, slipped: slipped)
        XCTAssertEqual(groups.map(\.when), [.late, .today, .tomorrow, .week, .later, .none], "in order, empty ones left out")
        XCTAssertEqual(groups.first?.rows.map(\.id), ["w1", "w2"], "each keeps the list's order")
        XCTAssertEqual(groups.map(\.when.label), ["Late", "Today", "Tomorrow", "Next 7 days", "Later", "No day"])
        XCTAssertTrue(TaskWhen.groups([], today: p.today).isEmpty)
    }

    /// The Planner's Deadlines row leaves out a deadline whose task is planned that same day; hiding planned work brings it back.
    func testADeadlineShowsOnceOnItsPlannedDay() {
        let p = planning()
        let w = WeekPlan.week(p, start: "2026-11-20", now: 10 * 60, events: { _ in [] })
        let fri = w.days[0], sun = w.days[2]
        XCTAssertEqual(Set(fri.deadlines.map(\.id)), ["w3", "wa"])
        XCTAssertEqual(fri.loneDeadlines.map(\.id), ["wa"], "w3 is planned on Friday: its card carries the deadline")
        XCTAssertEqual(sun.loneDeadlines.map(\.id), [], "planned at a time on its deadline's day counts too")
        var show = PlannerShow()
        show.flip(.plan)
        let hidden = show.apply(w)
        XCTAssertEqual(Set(hidden.days[0].loneDeadlines.map(\.id)), ["w3", "wa"], "planned work hidden: the deadline is back")
    }

    /// A task's row: the plan chip goes when it would say the deadline's day again; repeats are told apart.
    func testPlannedOnItsDeadlineAndRepeats() {
        XCTAssertTrue(TaskWhen.plannedOnItsDeadline(next: "2026-11-20", due: "2026-11-20"))
        XCTAssertFalse(TaskWhen.plannedOnItsDeadline(next: "2026-11-21", due: "2026-11-25"))
        XCTAssertFalse(TaskWhen.plannedOnItsDeadline(next: nil, due: "2026-11-20"))
        XCTAssertFalse(TaskWhen.plannedOnItsDeadline(next: "2026-11-20", due: nil))
        let p = planning()
        XCTAssertEqual(p.open.filter(\.isRepeat).map(\.id), ["w9"])
    }
}
