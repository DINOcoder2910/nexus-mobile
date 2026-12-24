import XCTest
@testable import NexusCore

/// The Time screen's day line and five weeks of squares (TimeMap.swift).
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
        XCTAssertEqual(TimeMap.hours(startHour: 4), ["4:00", "10:00", "16:00", "22:00", "4:00"])
    }

    func testFiveWeeks() {
        // a Thursday: the squares start on a Monday and end on this week's Sunday
        let today = "2026-12-24"
        let all = [entry(at("2026-12-22", 9), at("2026-12-22", 11)), entry(at("2026-12-22", 14), at("2026-12-22", 15)),
                   entry(at("2026-11-23", 9), at("2026-11-23", 10)), entry(at("2026-11-22", 9), at("2026-11-22", 19)), entry(at(today, 9), nil)]
        let squares = TimeMap.fiveWeeks(all, today: today, goal: 3 * 3600, startHour: 4, now: at(today, 10, 30))
        XCTAssertEqual(squares.count, 35)
        XCTAssertEqual(squares.first?.day, "2026-11-23")
        XCTAssertEqual(squares.last?.day, "2026-12-27")
        XCTAssertEqual(squares[0].seconds, 3600)
        XCTAssertEqual(squares.filter(\.met).map(\.day), ["2026-12-22"])
        XCTAssertEqual(squares[29].shade, 1)
        XCTAssertEqual(squares[31].shade, 0.5)
        XCTAssertEqual(squares.filter(\.ahead).map(\.day), ["2026-12-25", "2026-12-26", "2026-12-27"])
        // without a goal four hours is the darkest, and no day has met one
        let free = TimeMap.fiveWeeks(all, today: today, goal: nil, startHour: 4, now: at(today, 10, 30))
        XCTAssertEqual(free[29].shade, 0.75)
        XCTAssertFalse(free.contains { $0.met })
    }
}
