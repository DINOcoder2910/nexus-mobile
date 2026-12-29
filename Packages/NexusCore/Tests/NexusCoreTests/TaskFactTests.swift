import XCTest
@testable import NexusCore

/// The calm task row's one fact (the laptop's TaskLine.tsx `factOf` and `chipsOf`): which one, and in which words.
final class TaskFactTests: XCTestCase {
    let today = "2026-11-20" // a Friday

    func task(_ change: (inout NexusTask) -> Void) -> NexusTask {
        var t = NexusTask(id: "f1", title: "Redox worksheet", file: "inbox.yaml", workstream: nil)
        change(&t)
        return t
    }
    func plan(_ day: String, _ time: String? = nil) -> PlanEntry { PlanEntry(day: day, time: time) }

    func testDeadlineFirst() {
        let t = task { $0.due = "2026-11-22"; $0.waitingOn = "Ms K"; $0.plan = [plan("2026-11-21")] }
        XCTAssertEqual(TaskFact.of(t, today: today), TaskFact(.due, "due Sun", .near))
        XCTAssertEqual(TaskFact.of(t, today: today, waits: true), TaskFact(.wait, "waiting on Ms K", .wait), "under Waiting on the wait comes first")
    }

    func testDeadlineWords() {
        func due(_ d: String) -> TaskFact? { TaskFact.of(task { $0.due = d }, today: today) }
        XCTAssertEqual(due("2026-11-18"), TaskFact(.due, "2 days late", .late))
        XCTAssertEqual(due("2026-11-19"), TaskFact(.due, "1 day late", .late))
        XCTAssertEqual(due("2026-11-20"), TaskFact(.due, "due today", .near))
        XCTAssertEqual(due("2026-11-21"), TaskFact(.due, "due tomorrow", .near))
        XCTAssertEqual(due("2026-11-24"), TaskFact(.due, "due Tue"))
        XCTAssertEqual(due("2026-12-20"), TaskFact(.due, "due Sun 20 Dec"))
    }

    func testDayUnlessTheListSaysIt() {
        let t = task { $0.plan = [plan("2026-11-18"), plan("2026-11-21", "16:30")] }
        XCTAssertEqual(TaskFact.of(t, today: today), TaskFact(.plan, "tomorrow 4:30pm"))
        XCTAssertNil(TaskFact.of(t, today: today, byDay: true))
        XCTAssertNil(TaskFact.of(task { $0.plan = [plan("2026-11-18")] }, today: today), "a day gone by is no plan")
        let waiting = task { $0.plan = [plan("2026-11-21")]; $0.waitingOn = "the office" }
        XCTAssertEqual(TaskFact.of(waiting, today: today, byDay: true)?.text, "waiting on the office")
    }

    func testWeekOrMonth() {
        XCTAssertEqual(TaskFact.of(task { $0.sometime = "week 2026-11-16" }, today: today), TaskFact(.plan, "this week"))
        XCTAssertEqual(TaskFact.of(task { $0.sometime = "week 2026-11-02" }, today: today)?.tone, .near)
    }

    func testDone() {
        let t = task { $0.done = true; $0.doneOn = "2026-11-20"; $0.due = "2026-11-18" }
        XCTAssertEqual(TaskFact.of(t, today: today, doneLens: true), TaskFact(.done, "done today"))
        XCTAssertNil(TaskFact.of(t, today: today), "a ticked task's deadline is over")
        XCTAssertEqual(TaskFact.of(task { $0.done = true; $0.doneOn = "2026-11-17T09:00" }, today: today, doneLens: true)?.text, "done Tue 17 Nov")
    }

    func testNothing() { XCTAssertNil(TaskFact.of(task { _ in }, today: today)) }
}
