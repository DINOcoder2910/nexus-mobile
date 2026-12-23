import XCTest
@testable import NexusCore

/// The Tasks screen's lenses (TaskLenses.swift) on the same folder and answers as nexus `desktop/backend/src/tasks.rs`'s `the_lenses`.
final class TaskLensesTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-lenses-\(UUID().uuidString)")
        func write(_ rel: String, _ text: String) throws {
            let u = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: u, atomically: true, encoding: .utf8)
        }
        try write("nexus.yaml", "nexus: 2\n")
        try write("inbox.yaml", "tasks:\n  - id: in1\n    title: Sign the form\n  - id: in2\n    title: Tidy the folder\n    added: 2026-10-01\n")
        try write("classes/group.yaml", "label: Classes\n")
        try write("classes/chemistry/workstream.yaml", "id: chem\nname: Chemistry HL\ncolor: green\n")
        try write("classes/chemistry/tasks.yaml", "tasks:\n  - id: c1\n    title: Lab write-up\n    due: 2026-11-18\n  - id: c2\n    title: Redox set\n    due: 2026-11-25\n    key: true\n    subtasks:\n      - id: c2a\n        title: Q1-5\n        done: 2026-11-19\n  - id: c3\n    title: Ask about the trip\n    waiting:\n      on: Mr Lopez\n      since: 2026-11-15\n  - id: c4\n    title: Read ahead\n    someday: true\n  - id: c5\n    title: Old\n    done: 2026-11-01\n")
        try write("classes/physics/workstream.yaml", "id: phys\nname: Physics HL\ncolor: blue\n")
        // a project Claude's question (Dec 20 2026): no lens shows it
        try write("classes/physics/tasks.yaml", "tasks:\n  - id: q1\n    title: Is the model done, or another round?\n    tags: [question]\n    added: 2026-10-01\n")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testTheLenses() {
        let p = Planning(DataFolder.load(dir), today: "2026-11-20")
        func titles(_ l: Planning.Lens) -> [String] { TaskLenses.rows(p, l).map(\.title) }
        XCTAssertEqual(titles(.all), ["Lab write-up", "Redox set", "Ask about the trip", "Sign the form", "Tidy the folder"])
        XCTAssertEqual(titles(.deadlines), ["Redox set", "Lab write-up"])
        XCTAssertEqual(titles(.waiting), ["Ask about the trip"])
        XCTAssertEqual(titles(.slipped), ["Lab write-up"])
        XCTAssertEqual(titles(.done), ["Q1-5"])
        XCTAssertEqual(titles(.someday), ["Read ahead"])
        XCTAssertEqual(titles(.noDate), ["Sign the form", "Tidy the folder"])
        XCTAssertEqual(titles(.quiet), ["Tidy the folder"])
        XCTAssertEqual(TaskLenses.count(p, .all), 5)
        XCTAssertFalse(p.tasks(.all).contains { $0.isQuestion }, "a question is not a task")
        XCTAssertEqual(TaskLenses.late(TaskLenses.rows(p, .slipped)[0], today: p.today), 2)
    }

    func testLookAlikes() {
        XCTAssertTrue(TaskLenses.alike("Email Ms Rivera about the letter", "Email Ms Rivera about letter"))
        XCTAssertTrue(TaskLenses.alike("Read chapter 9 on equilibrium", "Read chapter 9 equilibrium notes"))
        XCTAssertFalse(TaskLenses.alike("Read chapter 9", "Read chapter 10"))
        XCTAssertFalse(TaskLenses.alike("Physics HW sheet", "Physics lab sheet"))
    }

    func testShortestFirst() {
        let p = Planning(DataFolder.load(dir), today: "2026-11-20")
        let rows = TaskLenses.rows(p, .all)
        let short = TaskLenses.shortestFirst(rows, estimate: { p.estimate($0) })
        XCTAssertEqual(short.count, rows.count)
        var hours: [Double] = []
        for t in short { hours.append(p.estimate(t) ?? 1_000_000) }
        for i in hours.indices.dropFirst() { XCTAssertLessThanOrEqual(hours[i - 1], hours[i]) }
    }
}
