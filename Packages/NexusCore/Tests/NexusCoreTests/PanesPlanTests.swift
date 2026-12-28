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
}
