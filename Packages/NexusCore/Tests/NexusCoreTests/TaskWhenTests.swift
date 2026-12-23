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
        func when(_ id: String) -> TaskWhen? { p.open.first { $0.id == id }.map { TaskWhen.of($0, today: p.today) } }
        XCTAssertEqual(when("w1"), .late, "past its deadline")
        XCTAssertEqual(when("w2"), .late, "planned on a past day and never again: slipped")
        XCTAssertEqual(when("w3"), .today)
        XCTAssertEqual(when("wa"), .today)
        XCTAssertEqual(when("w4"), .tomorrow)
        XCTAssertEqual(when("w5"), .tomorrow, "the plan comes before the deadline")
        XCTAssertEqual(when("w6"), .week)
        XCTAssertEqual(when("w7"), .later)
        XCTAssertEqual(when("w8"), TaskWhen.none)

        let groups = TaskWhen.groups(p.open, today: p.today)
        XCTAssertEqual(groups.map(\.when), [.late, .today, .tomorrow, .week, .later, .none], "in order, empty ones left out")
        XCTAssertEqual(groups.first?.rows.map(\.id), ["w1", "w2"], "each keeps the list's order")
        XCTAssertEqual(groups.map(\.when.label), ["Late", "Today", "Tomorrow", "Next 7 days", "Later", "No day"])
        XCTAssertTrue(TaskWhen.groups([], today: p.today).isEmpty)
    }

    /// The shared cases, nexus dev/shared/task-when/cases.json: the laptop's dev/unit-task-when.mjs runs the same file on taskWhen.ts.
    func testSharedCases() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("task-when").appendingPathComponent("cases.json")
        let c = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
        let all = (c["tasks"]?.array ?? []) + (c["clocks"]?.array ?? [])
        XCTAssertGreaterThan(all.count, 20)
        for v in all {
            let about = v["about"]?.string ?? "", today = v["today"]?.string ?? c["today"]?.string ?? ""
            // `slipped` is Today's own list on the laptop's row: here Today's slipped tasks are the plain rule's
            if v["slipped"]?.bool == true { continue }
            let f = TaskWhen.Facts(done: v["done"]?.bool == true, due: v["due"]?.string, plans: (v["plans"]?.array ?? []).compactMap(\.string),
                                   repeats: v["repeat"]?.bool == true, waiting: v["waiting"]?.bool == true)
            XCTAssertEqual(TaskWhen.of(f, today: today).rawValue, v["when"]?.string, about)
            XCTAssertEqual(f.missedPlan(today), v["missed"]?.bool == true, about)
        }
    }

    /// The line of days: where each task's block stands, what a part and a day keep, their words, and a day gone by let go.
    func testTheLineOfDays() {
        let p = planning(), today = p.today
        func spot(_ id: String) -> TaskSpot? { p.open.first { $0.id == id }.map { TaskSpot.of($0, today: today) } }
        XCTAssertEqual(spot("w1"), .late)
        XCTAssertEqual(spot("w3"), .today)
        XCTAssertEqual(spot("w4"), .day("2026-11-21"))
        XCTAssertEqual(spot("w6"), .day("2026-11-25"))
        XCTAssertEqual(spot("w7"), .stretch(3), "30 days on: after the three weeks")
        XCTAssertEqual(spot("w8"), TaskSpot.none)
        func far(_ n: Int) -> TaskSpot { TaskSpot.of(TaskWhen.Facts(due: Days.add(today, n)), today: today) }
        XCTAssertEqual([7, 8, 14, 15, 21, 22, 28, 29].map(far), [.day("2026-11-27"), .stretch(0), .stretch(0), .stretch(1), .stretch(1), .stretch(2), .stretch(2), .stretch(3)])

        XCTAssertTrue(TaskSpot.ahead.holds(.day("2026-11-21")), "the week ahead has tomorrow too")
        XCTAssertFalse(TaskSpot.ahead.holds(.today))
        XCTAssertTrue(TaskSpot.later.holds(.stretch(3)))
        XCTAssertFalse(TaskSpot.day("2026-11-21").holds(.day("2026-11-22")))

        XCTAssertEqual(TaskSpot.day("2026-11-21").name(today: today), "Tomorrow")
        XCTAssertEqual(TaskSpot.ahead.name(today: today), "The week ahead")
        XCTAssertEqual(TaskSpot.stretch(0).name(today: today), "28 Nov to 4 Dec")
        XCTAssertEqual(TaskSpot.stretch(3).name(today: today), "After 18 Dec")

        XCTAssertNil(TaskSpot.day("2026-11-20").onLine(today: today), "tomorrow, once it is today, is off the line")
        XCTAssertEqual(TaskSpot.day("2026-11-27").onLine(today: today), .day("2026-11-27"))
        XCTAssertEqual(TaskSpot.late.onLine(today: today), .late)
    }

    /// The blocks: taller for a longer estimate while every column has room, smaller when one hasn't, then counted.
    func testTheBlocksFit() {
        XCTAssertEqual([nil, 20, 45, 90, 240].map { TaskBlocks.big.height($0) }, [10, 10, 15, 22, 32])
        // two two-hour blocks and a small one fill a pile of 70
        let p = TaskBlocks.big.pack([240, 240, 90], high: 70, most: 2)
        XCTAssertEqual(p.piles, [[0, 1], [2]])
        XCTAssertEqual(p.over, 0)
        XCTAssertEqual(TaskBlocks.fit([(Array(repeating: 240, count: 4), 32)], high: 70), .big)
        XCTAssertEqual(TaskBlocks.fit([(Array(repeating: 240, count: 9), 32)], high: 70), .even, "nine tall ones don't fit two piles")
        XCTAssertEqual(TaskBlocks.fit([(Array(repeating: nil, count: 24), 32)], high: 70), .small)
        let over = TaskBlocks.small.pack(Array(repeating: nil, count: 40), high: 70, most: 3)
        XCTAssertEqual(over.piles.map(\.count), [9, 9, 9])
        XCTAssertEqual(over.over, 13)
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
