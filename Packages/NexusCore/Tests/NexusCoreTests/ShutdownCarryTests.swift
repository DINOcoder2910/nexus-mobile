import XCTest
@testable import NexusCore

/// The evening shutdown's deadlines: the due words on a row, and the ones due today first.
final class ShutdownCarryTests: XCTestCase {
    let today = "2030-01-07"

    private func task(_ id: String, due: String?) -> NexusTask {
        var t = NexusTask(id: id, title: id.uppercased(), file: "inbox.yaml", workstream: nil)
        t.due = due
        t.plan = [PlanEntry(day: today)]
        return t
    }

    func testDueWords() {
        XCTAssertEqual(ShutdownCarry.dueWords(today, today: today), "due today")
        XCTAssertEqual(ShutdownCarry.dueWords("2030-01-08", today: today), "due tomorrow")
        XCTAssertNil(ShutdownCarry.dueWords("2030-01-09", today: today))
        XCTAssertNil(ShutdownCarry.dueWords("2030-01-06", today: today))
        XCTAssertNil(ShutdownCarry.dueWords(nil, today: today))
        XCTAssertNil(ShutdownCarry.dueWords("soon", today: today))
    }

    func testDueTodayFirst() {
        let rows = [task("a", due: nil), task("b", due: today), task("c", due: "2030-01-08"), task("d", due: today)]
        XCTAssertEqual(ShutdownCarry.dueFirst(rows, today: today) { $0.due }.map(\.id), ["b", "d", "a", "c"])
    }
}
