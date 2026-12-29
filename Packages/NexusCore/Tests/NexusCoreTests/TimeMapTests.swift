import XCTest
@testable import NexusCore

/// The Time screen's band, squares and goals line (TimeMap.swift).
final class TimeMapTests: XCTestCase {
    private func at(_ day: String, _ h: Int, _ m: Int = 0) -> Date {
        Days.calendar.date(bySettingHour: h, minute: m, second: 0, of: Days.date(day)!)!
    }

    private func entry(_ from: Date, _ to: Date?) -> TimeLog.Entry {
        TimeLog.Entry(task: "a", title: "A", start: TimeLog.stamp(from), end: to.map { TimeLog.stamp($0) }, goal: nil)
    }

    func testTheDaysLine() {
        let day = "2026-12-22"
        let all = [entry(at(day, 16), nil), entry(at(day, 10), at(day, 13)), entry(at(day, 3), at(day, 7)), entry(at("2026-12-21", 9), at("2026-12-21", 10))]
        let line = TimeMap.line(all, day: day, startHour: 4, now: at(day, 22))
        XCTAssertEqual(line.map(\.from), [0, 0.25, 0.5])
        XCTAssertEqual(line.map(\.to), [0.125, 0.375, 0.75])
        XCTAssertEqual(line.map(\.seconds), [10800.0, 10800.0, 21600.0])
        XCTAssertEqual(line.map { $0.entry.running }, [false, false, true])
        XCTAssertEqual(TimeMap.place(at(day, 10), day: day, startHour: 4), 0.25)
        XCTAssertNil(TimeMap.place(at(day, 3), day: day, startHour: 4))
    }

    func testTheSquares() {
        // a Thursday: the squares start on a Monday and end on this week's Sunday
        let today = "2026-12-24"
        let all = [entry(at("2026-12-22", 9), at("2026-12-22", 11)), entry(at("2026-12-22", 14), at("2026-12-22", 15)),
                   entry(at("2026-11-23", 9), at("2026-11-23", 10)), entry(at("2026-11-22", 9), at("2026-11-22", 19)), entry(at(today, 9), nil)]
        let squares = TimeMap.squares(all, from: "2026-11-23", today: today, goal: 3 * 3600, startHour: 4, now: at(today, 10, 30))
        XCTAssertEqual(squares.count, 35)
        XCTAssertEqual(squares.first?.day, "2026-11-23")
        XCTAssertEqual(squares.last?.day, "2026-12-27")
        XCTAssertEqual(squares[0].seconds, 3600)
        XCTAssertEqual(squares.filter(\.met).map(\.day), ["2026-12-22"])
        XCTAssertEqual(squares[29].shade, 1)
        XCTAssertEqual(squares[31].shade, 0.5)
        XCTAssertEqual(squares.filter(\.ahead).map(\.day), ["2026-12-25", "2026-12-26", "2026-12-27"])
        // without a goal four hours is the darkest, and no day has met one
        let free = TimeMap.squares(all, from: "2026-11-23", today: today, goal: nil, startHour: 4, now: at(today, 10, 30))
        XCTAssertEqual(free[29].shade, 0.75)
        XCTAssertFalse(free.contains { $0.met })
    }

    func testWhereTheSquaresBegin() {
        // the week of 1 September (a Tuesday in 2026), before it last year's, and five weeks when September is only just here
        XCTAssertEqual(TimeMap.firstSquare("2026-12-24").day, "2026-08-31")
        XCTAssertTrue(TimeMap.firstSquare("2026-12-24").september)
        XCTAssertEqual(TimeMap.firstSquare("2026-08-31").day, "2025-09-01")
        XCTAssertEqual(TimeMap.firstSquare("2026-09-10").day, "2026-08-10")
        XCTAssertFalse(TimeMap.firstSquare("2026-09-10").september)
    }

    func testASessionOverTheDaysStartAndTheClocksChange() {
        // 25 October 2026 the clocks go back in much of Europe: the days after it still get their own hours
        let all = [entry(at("2026-10-30", 2), at("2026-10-30", 6)), entry(at("2026-10-24", 23), at("2026-10-27", 5))]
        let s = TimeMap.squares(all, from: "2026-08-31", today: "2026-11-01", goal: nil, startHour: 4, now: at("2026-11-01", 12))
        func spent(_ d: String) -> TimeInterval { s.first { $0.day == d }?.seconds ?? -1 }
        for d in s where !d.ahead { XCTAssertEqual(d.seconds, TimeLog.daySeconds(all, d.day, startHour: 4, now: at("2026-11-01", 12)), d.day) }
        XCTAssertEqual(spent("2026-10-29"), 7200)
        XCTAssertEqual(spent("2026-10-30"), 7200)
        XCTAssertEqual(spent("2026-10-28"), 0)
    }

    func testTheBand() {
        let day = "2026-12-22"
        let line = TimeMap.line([entry(at(day, 10), at(day, 13)), entry(at(day, 16), at(day, 16, 5))], day: day, startHour: 4, now: at(day, 22))
        let quiet = TimeMap.band(line, [], startHour: 4)
        XCTAssertEqual(quiet, TimeMap.Band(from: 180, to: 1140)) // 7 am to 11 pm
        XCTAssertEqual(TimeMap.hours(quiet, most: 8, startHour: 4).map(\.words), ["8am", "10am", "12pm", "2pm", "4pm", "6pm", "8pm", "10pm"])
        XCTAssertEqual(TimeMap.hours(quiet, most: 6, startHour: 4).map(\.words), ["9am", "12pm", "3pm", "6pm", "9pm"])
        XCTAssertEqual(TimeMap.hours(quiet, most: 8, startHour: 4)[0].at, 1.0 / 16, accuracy: 0.0001)
        // an early start and a plan past midnight make it wider
        let early = TimeMap.line([entry(at(day, 5, 30), at(day, 6))], day: day, startHour: 4, now: at(day, 22))
        let late = TimeMap.Outline(id: "x", title: "X", from: 1230, to: 1290)
        XCTAssertEqual(TimeMap.band(early, [late], startHour: 4), TimeMap.Band(from: 60, to: 1320))
        // a finger on the five minutes, near them, and far from everything
        let at16: Double = quiet.place(722)
        XCTAssertEqual(TimeMap.touched(at16, line, quiet, slack: 0.03)?.seconds, 300)
        XCTAssertEqual(TimeMap.touched(at16 + 0.02, line, quiet, slack: 0.03)?.seconds, 300)
        XCTAssertNil(TimeMap.touched(0.9, line, quiet, slack: 0.03))
    }

    func testTheGoalsLine() {
        XCTAssertNil(TimeMap.goalsLine([]))
        XCTAssertEqual(TimeMap.goalsLine([("Maths", 3600, 3600)]), "1 of 1 weekly goal met")
        XCTAssertEqual(TimeMap.goalsLine([("Maths", 3600, 7200), ("Chemistry", 0, 10800), ("Spanish", 9, 9)]), "1 of 3 weekly goals met; Chemistry has 3h to go")
    }

    func testFocusesAndTenMore() {
        let day = "2026-12-22"
        var e = entry(at(day, 10), at(day, 11))
        XCTAssertEqual(TimeMap.focuses([e], days: [day], startHour: 4).count, 0)
        XCTAssertEqual(TimeDial.underRunning(e, now: at(day, 10)), "since 10am")
        e.goal = 50
        XCTAssertEqual(TimeMap.focuses([e], days: [day], startHour: 4).seconds, 3600)
        e.end = nil
        XCTAssertEqual(TimeDial.tenMore(e, now: at(day, 10, 20)), 60)
        XCTAssertEqual(TimeDial.tenMore(e, now: at(day, 11, 30)), 100)
        XCTAssertEqual(TimeDial.underRunning(e, now: at(day, 10, 20)), "left of 50 minutes")
        XCTAssertEqual(TimeDial.underRunning(e, now: at(day, 11)), "over 50 minutes")
    }

    func testTheDayInWords() {
        let day = "2026-12-22"
        let f = TimeDial.figures([entry(at(day, 8), at(day, 9)), entry(at(day, 10), at(day, 10, 30))], day: day, startHour: 4, now: at(day, 12))
        XCTAssertEqual(TimeDial.dayWords(f, goal: 10800, today: true), "1h 30m of 3h, 2 sessions since 8am, longest 1h")
        XCTAssertEqual(TimeDial.dayWords(f, goal: 10800, today: false), "1h 30m, 2 sessions since 8am, longest 1h")
        XCTAssertEqual(TimeDial.dayWords(TimeDial.Figures(), goal: nil, today: true), "Nothing yet")
        XCTAssertEqual(TimeDial.dayWords(TimeDial.Figures(), goal: 3600, today: false), "Nothing tracked")
    }

    func testTheLayout() {
        // an 11-inch iPad on its side: beside the open sidebar, and without it; upright; an iPhone; an iPhone on its side
        XCTAssertEqual(TimeLayout.at(874, phone: false), TimeLayout(watch: 320, beside: true, dial: 204, columns: 2))
        XCTAssertEqual(TimeLayout.at(1194, phone: false).columns, 3)
        XCTAssertEqual(TimeLayout.at(1194, phone: false).dial, 250)
        XCTAssertEqual(TimeLayout.at(820, phone: false), TimeLayout(watch: nil, beside: true, dial: 250, columns: 2))
        XCTAssertEqual(TimeLayout.at(390, phone: true), TimeLayout(watch: nil, beside: false, dial: 204, columns: 1))
        XCTAssertEqual(TimeLayout.at(750, phone: true).columns, 2)
    }
}
