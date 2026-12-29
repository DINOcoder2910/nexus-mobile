import XCTest
@testable import NexusCore

final class CalendarDaysTests: XCTestCase {
    private func day(_ date: String, load: Int, free: Int, past: Bool = false) -> WeekPlan.Day {
        WeekPlan.Day(date: date, planned: [], deadlines: [], load: load, free: free, past: past)
    }

    func testTheWeekWithAndWithoutItsWeekend() {
        XCTAssertEqual(CalendarDays.week(of: "2026-12-30", weekends: true).first, "2026-12-28")
        XCTAssertEqual(CalendarDays.week(of: "2026-12-30", weekends: true).last, "2027-01-03")
        // a Sunday still belongs to the week before it, so a step of seven days always lands on the next one
        XCTAssertEqual(CalendarDays.week(of: "2027-01-03", weekends: false), ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01"])
    }

    func testTheWeeksNumber() {
        XCTAssertEqual(CalendarDays.weekNumber("2026-12-27"), 52)
        XCTAssertEqual(CalendarDays.weekNumber("2026-12-28"), 53)
        XCTAssertEqual(CalendarDays.weekNumber("2027-01-03"), 53)
        XCTAssertEqual(CalendarDays.weekNumber("2027-01-04"), 1)
        XCTAssertEqual(CalendarDays.weekNumber("2024-12-30"), 1)
    }

    func testTheRoomLeft() throws {
        let week = [day("2026-12-28", load: 0, free: 600, past: true), day("2026-12-29", load: 550, free: 360),
                    day("2026-12-30", load: 60, free: 180), day("2027-01-02", load: 120, free: 360)]
        let room = try XCTUnwrap(CalendarDays.room(week))
        XCTAssertEqual(room, CalendarDays.Room(minutes: 360, most: "2027-01-02", mostMinutes: 240))
        func said(_ r: CalendarDays.Room, _ today: String) -> String { let w = r.words(today: today); return w.lead + w.much + w.rest }
        XCTAssertEqual(said(room, "2026-12-29"), "About 6h unplanned this week, most on Sat (4h).")
        XCTAssertEqual(said(room, "2027-01-02"), "About 6h unplanned this week, most today (4h).")
        XCTAssertEqual(said(try XCTUnwrap(CalendarDays.room([day("2026-12-29", load: 0, free: 45)])), "2026-12-29"), "About 45m unplanned this week.")
        XCTAssertEqual(said(try XCTUnwrap(CalendarDays.room([day("2026-12-29", load: 90, free: 60)])), "2026-12-29"), "The week's free time is all planned.")
        XCTAssertNil(CalendarDays.room([day("2026-12-28", load: 0, free: 600, past: true)]))
    }

    func testTheAllDayRowsFirstLines() {
        XCTAssertEqual(OpenDay.firstLines(["a", "b"]).more, 0)
        XCTAssertEqual(OpenDay.firstLines(["a", "b", "c"]).more, 1)
        // an empty line kept for a longer event's sake is not something more
        XCTAssertEqual(OpenDay.firstLines([nil, "b", nil, "d"]).more, 1)
        XCTAssertEqual(OpenDay.firstLines([nil, "b", nil, "d"]).lines, 2)
    }
}
