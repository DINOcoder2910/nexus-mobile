import XCTest
@testable import NexusCore

/// The board's name keeps its room on the top row whatever he puts on the bar: what doesn't fit goes to the menu. Widths are about
/// what the iPad draws: a button 40, Close 30, the page arrows 108, the switch 205.
final class BoardBarFitTests: XCTestCase {
    let close = 72.0, arrows = 108.0, modes = 205.0, button = 40.0, zoom = 54.0

    /// How many of `widths` show on a board `board` wide, and what that leaves the name.
    func bar(_ board: Double, lead: Double, _ widths: [Double]) -> (shown: Int, name: Double) {
        let room = BarLayout.room(row: board - 16, lead: lead, name: true, modes: modes)
        let n = BarLayout.fitting(widths, room: room)
        return (n, BarLayout.nameRoom + room - widths.prefix(n).reduce(0, +))
    }

    func testNotebookBoardBesideTheSidebar() {
        // zoom, Undo, Redo, Record, Tutor
        let b = bar(904, lead: close + arrows, [zoom] + Array(repeating: button, count: 4))
        XCTAssertEqual(b.shown, 5)
        XCTAssertGreaterThan(b.name, 200)
    }

    func testPaperBesideTheSidebar() {
        // the page and zoom, Undo, Redo, Record, Sit it, Markscheme, Data booklet, Tutor; no page arrows on a paper
        let few: [Double] = Array(repeating: button, count: 7)
        let b = bar(904, lead: close, [96, zoom] + few)
        XCTAssertEqual(b.shown, 9)
        XCTAssertGreaterThanOrEqual(b.name, BarLayout.nameRoom)
    }

    func testAPrintoutsNameInThePagePillTakesNothingFromTheBoards() {
        // "9702_s21_qp_22 · p. 3 of 24": the last buttons go to the menu instead
        let few: [Double] = Array(repeating: button, count: 7)
        let b = bar(904, lead: close, [210, zoom] + few)
        XCTAssertEqual(b.shown, 6)
        XCTAssertGreaterThanOrEqual(b.name, BarLayout.nameRoom)
    }

    func testTheNameKeepsItsRoomHoweverManyButtons() {
        for board in [820.0, 834, 904, 1194] {
            for count in 0...20 {
                let b = bar(board, lead: close + arrows, [zoom] + Array(repeating: button, count: count))
                XCTAssertGreaterThanOrEqual(b.name, BarLayout.nameRoom, "\(count) buttons at \(board)")
            }
        }
    }

    func testNoNameAndNoSwitch() {
        XCTAssertEqual(BarLayout.room(row: 700, lead: 72), 584)
        XCTAssertEqual(BarLayout.room(row: 700, lead: 72, modes: 84), 484)
    }
}
