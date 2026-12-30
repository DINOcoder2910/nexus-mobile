import XCTest
@testable import NexusCore

final class PhonePageTests: XCTestCase {
    private func after(_ ys: [Double], end: Double = 1000) -> Bool {
        var f = FootScroll()
        for y in ys { f.moved(to: y, end: end) }
        return f.low
    }

    func testTheFootGoesOnTheWayDownAndComesBackOnTheWayUp() {
        XCTAssertFalse(after([0, 10, 20]), "a little way down is not yet a scroll")
        XCTAssertTrue(after([0, 20, 40]))
        XCTAssertTrue(after([0, 100, 90, 95]), "a tremble doesn't bring it back")
        XCTAssertFalse(after([0, 100, 200, 180]))
        XCTAssertTrue(after([0, 200, 180, 190, 205]), "down again")
    }

    func testTheEndsOfThePage() {
        XCTAssertFalse(after([0, 200, 195, 191, 8]), "always back at the top")
        XCTAssertTrue(after([0, 900, 1060, 1000]), "the bounce at the end is not a scroll up")
        XCTAssertFalse(after([0, 30, 40], end: 40), "a page that hardly scrolls keeps its foot")
        var f = FootScroll()
        f.moved(to: 0, end: 900); f.moved(to: 300, end: 900)
        f.reset()
        XCTAssertFalse(f.low)
        f.moved(to: 300, end: 900); f.moved(to: 310, end: 900)
        XCTAssertFalse(f.low, "it counts from where the page was left")
        f.moved(to: 330, end: 900)
        XCTAssertTrue(f.low)
    }

    func testTheLinesWords() {
        XCTAssertNil(AllDayLine(due: [], events: [], projects: []))
        XCTAssertEqual(AllDayLine(due: [], events: ["Winter Holiday"], projects: ["a", "b", "c", "d"])?.words, "Winter Holiday · 4 projects on")
        XCTAssertEqual(AllDayLine(due: ["Physics lab"], events: ["Winter Holiday", "Trip"], projects: [])?.words, "Physics lab +2 · 1 due")
        XCTAssertEqual(AllDayLine(due: ["Physics lab"], events: [], projects: ["a"])?.words, "Physics lab · 1 due · 1 project on")
        XCTAssertEqual(AllDayLine(due: [], events: [], projects: ["Paper sorter"])?.words, "Paper sorter · working on")
        XCTAssertEqual(AllDayLine(due: [], events: [], projects: ["a", "b"])?.words, "2 projects on")
    }

    func testTheDaysToCount() {
        let week = CalendarDays.week(of: "2026-12-30", weekends: true)
        XCTAssertEqual(PhonePage.reach(["2026-12-30"], week), week)
        XCTAssertEqual(PhonePage.reach(["2027-01-02", "2027-01-03", "2027-01-04"], week), week + ["2027-01-04"])
        XCTAssertEqual(PhonePage.foldKey("calendar", "allday"), "fold.calendar.allday")
    }
}
