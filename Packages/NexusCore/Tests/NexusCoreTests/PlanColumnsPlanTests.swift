import XCTest
@testable import NexusCore

final class PlanColumnsPlanTests: XCTestCase {
    func testAWideIPadHasBothBesideTheDays() {
        let p = PlanColumnsPlan.at(1180, left: true, side: true)
        XCTAssertTrue(p.leftBeside)
        XCTAssertTrue(p.sideBeside)
    }

    func testTheListKeepsItsPlaceFirst() {
        let both = PlanColumnsPlan.at(1000, left: true, side: true)
        XCTAssertTrue(both.sideBeside)
        XCTAssertFalse(both.leftBeside)
        XCTAssertTrue(PlanColumnsPlan.at(1000, left: true, side: false).leftBeside)
    }

    func testANarrowIPadHasThemOverTheDays() {
        let p = PlanColumnsPlan.at(744, left: true, side: true)
        XCTAssertFalse(p.leftBeside)
        XCTAssertFalse(p.sideBeside)
    }

    func testALaneAsksForItsOwnBarsOnly() {
        let chem = Stretch(id: "a", title: "Lab report", place: .init(id: "chem", name: "Chemistry"), from: "2026-12-28", to: "2026-12-30")
        let loose = Stretch(id: "b", title: "Sort the photos", place: nil, from: "2026-12-28", to: "2026-12-30")
        var show = PlannerShow()
        XCTAssertTrue(show.shows(chem) && show.shows(loose))
        show.only = "chem"
        XCTAssertTrue(show.shows(chem))
        XCTAssertFalse(show.shows(loose))
        show.only = PlannerShow.inbox
        XCTAssertTrue(show.shows(loose))
        XCTAssertEqual(show.text, "", "a lane's own bars are kept as if he had hidden the rest")
        XCTAssertFalse(show.any)
    }

    func testTheDaysKeepTheirRoom() {
        for w in stride(from: CGFloat(600), through: 1400, by: 20) {
            let p = PlanColumnsPlan.at(w, left: true, side: true)
            let taken = (p.leftBeside ? PlanColumnsPlan.leftWidth : 0) + (p.sideBeside ? PlanColumnsPlan.sideWidth : 0)
            if taken > 0 { XCTAssertGreaterThanOrEqual(w - taken, PlanColumnsPlan.leastDays) }
        }
    }
}
