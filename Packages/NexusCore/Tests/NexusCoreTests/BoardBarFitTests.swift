import XCTest
@testable import NexusCore

/// Which bar a board gets: by whether its name has room beside the buttons.
final class BoardBarFitTests: XCTestCase {
    /// about what a notebook board's bar takes: ten buttons, Close and Sidebar, the switch; the arrows and the zoom
    let page = BoardBarFit.Needs(fixed: 705, movable: 165, name: 180)

    func pick(_ width: Double, _ n: BoardBarFit.Needs?) -> BoardBarFit { BoardBarFit.pick(board: width, row: width - 16, needs: n) }

    func testSidebarBesideTheBoardGivesTheNameRoom() {
        XCTAssertEqual(pick(1194, page), .wide)
        XCTAssertEqual(pick(1194 - 290, page), .snug)
    }

    func testUprightStaysWhenTheNameFits() {
        XCTAssertEqual(pick(820, .init(fixed: 560, movable: 100, name: 180)), .wide)
        XCTAssertEqual(pick(820, .init(fixed: 600, movable: 160, name: 40)), .wide, "a short name needs only its own width")
        XCTAssertEqual(pick(820, page), .snug)
    }

    func testNoRoomEvenWithoutThePills() {
        XCTAssertEqual(pick(820, .init(fixed: 790, movable: 130, name: 180)), .tight)
        XCTAssertEqual(pick(820, .init(fixed: 790, movable: 130, name: 180, nameStays: true)), .snug)
    }

    func testAPaneBesideIsAlwaysTight() {
        XCTAssertEqual(pick(700, .init(fixed: 100, movable: 0, name: 50)), .tight)
        XCTAssertEqual(pick(700, nil), .tight)
    }

    func testNothingMeasured() {
        XCTAssertEqual(pick(904, nil), .wide)
        XCTAssertEqual(BoardBarFit.pick(board: 0, row: 0, needs: page), .wide)
    }
}
