import XCTest
@testable import NexusCore

/// Task lists read through the shared Rust core (stage 4, Dec 5 2026): the laptop's reader, mapped onto the iPad's tasks.
final class TaskFileCoreTests: XCTestCase {
    func testATaskListReadsAsOnTheLaptop() throws {
        let yaml = """
        # mine
        tasks:
          - id: a1
            title: Physics sheet
            due: 2026-12-08T09:00
            est: 45m
            key: true
            plan: [2026-12-06, 2026-12-07 16:00]
            tags: [physics, sheet]
            waiting: Mr Rao
            source: {url: https://example.com/x, label: Mail}
            added: 2026-12-01
            subtasks:
              - id: a2
                title: Q1
                done: 2026-12-04
              - title: Q2 without an id
          - id: b1
            title: Run
            every: week on mon, thu until 2027-01-31
            ticked: [2026-12-01]
            someday: true
            subtasks:
              - {id: b2, title: Shoes}
          - id: c1
            title: Wait on form
            waiting: {on: Office, since: 2026-12-02}
        """ + "\n"
        let p = try TaskFile.parse(yaml, file: "school/physics/tasks.yaml", workstream: "physics")
        XCTAssertEqual(p.tasks.map(\.id), ["a1", "a2", "?school/physics/tasks.yaml#1", "b1", "b2", "c1"])
        XCTAssertEqual(p.top, ["a1", "b1", "c1"])
        let a1 = p.tasks[0]
        XCTAssertEqual(a1.due, "2026-12-08")
        XCTAssertEqual(a1.est, "45m")
        XCTAssertTrue(a1.key)
        XCTAssertEqual(a1.plan.map(\.day), ["2026-12-06", "2026-12-07"])
        XCTAssertEqual(a1.tags, ["physics", "sheet"])
        XCTAssertEqual(a1.waitingOn, "Mr Rao")
        XCTAssertEqual(a1.sourceURL, "https://example.com/x")
        XCTAssertEqual(a1.sourceLabel, "Mail")
        XCTAssertEqual(a1.added, "2026-12-01")
        XCTAssertEqual(a1.children, ["a2", "?school/physics/tasks.yaml#1"])
        XCTAssertEqual(a1.workstream, "physics")
        let a2 = p.tasks[1]
        XCTAssertTrue(a2.done)
        XCTAssertEqual(a2.doneOn, "2026-12-04")
        XCTAssertEqual(a2.parent, "a1")
        XCTAssertEqual(a2.depth, 1)
        XCTAssertFalse(p.tasks[2].hasId)
        XCTAssertEqual(p.tasks[2].title, "Q2 without an id")
        let b1 = p.tasks[3]
        // its days on one line are no rule to the core, so none to a tick either; the words are shown as written
        XCTAssertEqual(b1.every?.freq, "week on mon, thu until 2027-01-31")
        XCTAssertEqual(b1.every?.on, [])
        XCTAssertNil(b1.every?.until)
        XCTAssertNil(b1.every?.days(anchor: "2026-12-01"))
        XCTAssertEqual(b1.everyRaw, "week on mon, thu until 2027-01-31")
        XCTAssertEqual(b1.tickedDays, ["2026-12-01"])
        XCTAssertTrue(b1.someday && b1.ownSomeday)
        XCTAssertTrue(p.tasks[4].someday, "a subtask of a Someday task is Someday too")
        XCTAssertFalse(p.tasks[4].ownSomeday)
        XCTAssertEqual(p.tasks[5].waitingOn, "Office")
        XCTAssertEqual(p.tasks[5].waitingSince, "2026-12-02")
        XCTAssertEqual(p.tasks.map(\.order), [0, 1, 2, 3, 4, 5])
    }

    /// A repeat as the apps write it, and one of the core's own one-line shapes.
    func testRepeats() throws {
        let p = try TaskFile.parse("tasks:\n  - title: A\n    every: {freq: Week, on: [mon, thu], until: 2027-01-31}\n  - title: B\n    every: week until 2027-01-31\n  - title: C\n    every: {freq: week, on: \"tue, fri\"}\n  - title: D\n", file: "inbox.yaml", workstream: nil)
        XCTAssertEqual(p.tasks.map(\.every), [Repeat(freq: "week", on: ["mon", "thu"], until: "2027-01-31"), Repeat(freq: "week", until: "2027-01-31"), Repeat(freq: "week", on: ["tue", "fri"]), nil])
        XCTAssertEqual(p.tasks.map(\.everyRaw), ["Week on mon, thu until 2027-01-31", "week until 2027-01-31", "week on tue, fri", nil])
    }

    func testWhatDoesNotReadSaysWhy() {
        XCTAssertThrowsError(try TaskFile.parse("tasks: [a, b\n", file: "inbox.yaml", workstream: nil))
        XCTAssertThrowsError(try TaskFile.parse("- just a list\n", file: "inbox.yaml", workstream: nil)) { e in
            XCTAssertEqual("\(e)", "not a task list (expected tasks:)")
        }
        XCTAssertThrowsError(try TaskFile.parse("tasks: hello\n", file: "inbox.yaml", workstream: nil)) { e in
            XCTAssertEqual("\(e)", "tasks: is not a list")
        }
        XCTAssertEqual(try TaskFile.parse("", file: "inbox.yaml", workstream: nil).tasks.count, 0)
        XCTAssertEqual(try TaskFile.parse("tasks:\n", file: "inbox.yaml", workstream: nil).tasks.count, 0)
    }
}
