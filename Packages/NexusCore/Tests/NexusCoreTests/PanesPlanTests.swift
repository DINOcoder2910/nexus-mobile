import XCTest
@testable import NexusCore

final class PanesPlanTests: XCTestCase {
    func testAPhoneAndASlimSplitPush() {
        XCTAssertEqual(PanesPlan.at(402, slim: true), .pushed)
        XCTAssertEqual(PanesPlan.at(956, slim: true), .pushed, "a big iPhone on its side is still an iPhone")
    }

    func testANarrowIPadComesOver() {
        XCTAssertEqual(PanesPlan.at(839, slim: false), .over(420))
        XCTAssertEqual(PanesPlan.at(620, slim: false), .over(420))
        XCTAssertEqual(PanesPlan.at(545, slim: false), .over(545), "no sliver of the list left beside it")
    }

    func testAWideOneHasColumns() {
        XCTAssertEqual(PanesPlan.at(840, slim: false), .columns(left: nil, side: 360), "no room for the left column beside a list that reads well")
        XCTAssertEqual(PanesPlan.at(939, slim: false), .columns(left: nil, side: 360))
        XCTAssertEqual(PanesPlan.at(940, slim: false), .columns(left: 260, side: 360))
        XCTAssertEqual(PanesPlan.at(1200, slim: false), .columns(left: 260, side: 372))
        XCTAssertEqual(PanesPlan.at(1600, slim: false), .columns(left: 260, side: 440))
    }

    /// Mail: the list is the narrow one, and what he reads has the rest
    func testReadingGetsTheMostRoom() {
        XCTAssertEqual(PanesPlan.at(402, slim: true, shape: .reading), .pushed)
        XCTAssertEqual(PanesPlan.at(739, slim: false, shape: .reading), .over(739), "over the list it takes the page")
        XCTAssertEqual(PanesPlan.at(740, slim: false, shape: .reading), .columns(left: nil, side: 420))
        XCTAssertEqual(PanesPlan.at(945, slim: false, shape: .reading), .columns(left: nil, side: 625))
        XCTAssertEqual(PanesPlan.at(946, slim: false, shape: .reading), .columns(left: 206, side: 420))
        XCTAssertEqual(PanesPlan.at(1376, slim: false, shape: .reading), .columns(left: 206, side: 750))
        XCTAssertEqual(PanesPlan.at(1600, slim: false, shape: .reading), .columns(left: 206, side: 974), "the list stops at 420")
    }

    func testCompactIsAStepTighterAndPressesKeepTheirSize() {
        for phone in [false, true] {
            let n = LayoutMode.normal.space(phone: phone), c = LayoutMode.compact.space(phone: phone)
            XCTAssertLessThan(c.row, n.row)
            XCTAssertLessThan(c.row2, n.row2)
            XCTAssertLessThan(c.colPad, n.colPad)
            XCTAssertLessThan(c.partGap, n.partGap)
            XCTAssertEqual(c.tap, n.tap)
            XCTAssertGreaterThanOrEqual(c.row, c.tap)
        }
    }

    func testSettingsFindsTheLayout() {
        for word in ["layout", "compact", "density"] {
            XCTAssertTrue(SettingsFind.found(word).contains { $0.key == "look" }, "\(word) doesn't find it")
        }
    }

    /// The Brain: the list about 40%, never under 380, the map the rest; a narrow iPad has the list alone.
    func testHalves() {
        XCTAssertEqual(PanesPlan.at(1366, slim: false, shape: .halves), .columns(left: nil, side: 820))
        XCTAssertEqual(PanesPlan.at(1000, slim: false, shape: .halves), .columns(left: nil, side: 600))
        XCTAssertEqual(PanesPlan.at(850, slim: false, shape: .halves), .columns(left: nil, side: 470))
        XCTAssertEqual(PanesPlan.at(839, slim: false, shape: .halves), .over(839))
        XCTAssertEqual(PanesPlan.at(1366, slim: true, shape: .halves), .pushed)
    }
}
