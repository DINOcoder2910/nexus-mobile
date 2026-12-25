import XCTest
@testable import NexusCore

/// The evening shutdown's deadlines: the due words on a row, the ones due today first, and carrying the rest to tomorrow leaves
/// the ones due today on today and says so.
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

    func testDueTodayFirstAndLeftOnTodayByTheCarry() {
        let rows = [task("a", due: nil), task("b", due: today), task("c", due: "2030-01-08"), task("d", due: today)]
        let open = ShutdownCarry.dueFirst(rows, today: today) { $0.due }
        XCTAssertEqual(open.map(\.id), ["b", "d", "a", "c"])
        XCTAssertEqual(ShutdownCarry.carried(open, today: today).map(\.id), ["a", "c"], "the ones due today aren't moved")
        XCTAssertEqual(ShutdownCarry.stayNote(2), "Due today, so these stay here: tomorrow would be late.")
        XCTAssertEqual(ShutdownCarry.stayNote(1), "Due today, so it stays here: tomorrow would be late.")
        XCTAssertNil(ShutdownCarry.stayNote(0))
        XCTAssertEqual(ShutdownCarry.toggleWords(10, kept: 1), "Move the 10 still open to tomorrow (not the one due today)")
        XCTAssertEqual(ShutdownCarry.toggleWords(1, kept: 0), "Move the one still open to tomorrow")
        var weekly = task("w", due: nil)
        weekly.everyRaw = "week"
        XCTAssertEqual(ShutdownCarry.carried([weekly, rows[0]], today: today).map(\.id), ["a"], "a repeat comes back on its own")
    }

    func testTheClosingWords() {
        XCTAssertEqual(ShutdownCarry.closedMessage(moved: 2, kept: 1), "Day closed. 2 tasks moved to tomorrow; the one due today stays on today.")
        XCTAssertEqual(ShutdownCarry.closedMessage(moved: 1, kept: 0), "Day closed. 1 task moved to tomorrow.")
        XCTAssertEqual(ShutdownCarry.closedMessage(moved: 0, kept: 2), "Day closed. The 2 due today stay on today.")
        XCTAssertEqual(ShutdownCarry.closedMessage(moved: 0, kept: 0), "Day closed. See you tomorrow.")
    }
}
