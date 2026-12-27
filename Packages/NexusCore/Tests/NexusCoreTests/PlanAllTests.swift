import XCTest
@testable import NexusCore

/// The Planner's All (Dec 23 2026; the laptop's twin is nexus `desktop/tests/fourviews.mjs`): every open task once, late first, then by
/// date, no day and repeats; a late step of a task shows for itself; a drop moves the task's day instead of adding one.
final class PlanAllTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-planall-\(UUID().uuidString)")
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
          - {id: a1, title: Someday maybe no day}
          - {id: a2, title: Far off, due: 2026-12-20}
          - {id: a3, title: Left behind, plan: ['2026-11-17', '2026-11-18']}
          - {id: a4, title: Due Tuesday, due: 2026-11-24}
          - {id: a5, title: Planned Sunday, plan: ['2026-11-22'], due: 2026-11-30}
          - {id: a6, title: Past due, due: 2026-11-10}
          - {id: a7, title: Flashcards, every: {freq: week, on: [fri]}}
          - {id: a8, title: Finished, done: true}
          - {id: a9, title: Parked, someday: true}
          - id: b1
            title: Lab report
            subtasks:
              - {id: b2, title: Late step, due: 2026-11-19}
              - {id: b3, title: Plain step}

        """)
        try write("inbox.yaml", "tasks: []\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func planning() -> Planning { Planning(DataFolder.load(dir), today: "2026-11-20") }

    func testItsNumberIsTheOneTasksShows() {
        let p = planning()
        XCTAssertEqual(PlanAll.count(p), "\(p.tasks(.all).count) tasks to do and 1 step with its own deadline")
    }

    func testEveryOpenTaskOnceInOrder() {
        let s = PlanAll.sections(planning())
        XCTAssertEqual(s.map(\.id), ["late", "week", "later", "none", "repeats"])
        XCTAssertEqual(s[0].rows.map(\.id), ["a6", "a3", "b2"], "late by date, a late step for itself")
        XCTAssertEqual(s[1].rows.map(\.id), ["a5", "a4"], "its planned day or its deadline, whichever is first")
        XCTAssertEqual(s[2].rows.map(\.id), ["a2"])
        XCTAssertEqual(Set(s[3].rows.map(\.id)), ["a1", "b1"])
        XCTAssertEqual(s[4].rows.map(\.id), ["a7"])
        XCTAssertEqual(s.last?.label, "Repeats")
    }

    func testADropMovesItsDay() {
        let p = planning()
        func from(_ id: String) -> String? { p.s.tasks[id].flatMap { PlanAll.movesFrom($0, today: p.today) } }
        XCTAssertEqual(from("a3"), "2026-11-18", "the last day that went by")
        XCTAssertEqual(from("a5"), "2026-11-22", "its next day")
        XCTAssertNil(from("a4"), "due, never planned")
        XCTAssertNil(from("a7"), "a repeat keeps its days")
    }
}
