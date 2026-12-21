import XCTest
@testable import NexusCore

/// Days works with whole-day numbers instead of a DateFormatter (Dec 18 2026, the iPad's and iPhone's freezes): the answers must be the
/// formatter's own, and Planning's open tasks are worked out once.
final class DaysFastTests: XCTestCase {
    private func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Days.calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Days.calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    func testSameAnswersAsTheFormatter() {
        let f = formatter()
        func oldDate(_ s: String) -> Date? { Days.isIso(s) ? f.date(from: s) : nil }
        var day = "2019-12-25"
        for i in 0..<3000 {
            let next = Days.add(day, 1)
            XCTAssertEqual(next, f.string(from: Days.calendar.date(byAdding: .day, value: 1, to: oldDate(day)!)!), day)
            day = next
            let d = Days.date(day)
            XCTAssertEqual(d, oldDate(day), day)
            XCTAssertEqual(Days.iso(d!), f.string(from: d!), day)
            XCTAssertEqual(Days.iso(d!.addingTimeInterval(Double(i % 86400))), f.string(from: d!.addingTimeInterval(Double(i % 86400))), day)
            XCTAssertEqual(Days.weekday(day), Days.calendar.component(.weekday, from: d!) - 1, day)
            let k = (i * 37) % 900 - 450
            let other = Days.add(day, k)
            XCTAssertEqual(other, f.string(from: Days.calendar.date(byAdding: .day, value: k, to: d!)!), "\(day) \(k)")
            XCTAssertEqual(Days.between(day, other), k, "\(day) \(other)")
        }
    }

    func testDaysThatAreNotDays() {
        for s in ["2026-02-29", "2026-02-30", "2026-13-01", "2026-00-10", "2026-04-31", "2100-02-29", "2026-1-01", "abcd-ef-gh", ""] {
            XCTAssertNil(Days.date(s), s)
            XCTAssertEqual(Days.add(s, 3), s, s)
            XCTAssertEqual(Days.between(s, "2026-12-18"), 0, s)
            XCTAssertEqual(Days.weekday(s), 0, s)
        }
        XCTAssertNotNil(Days.date("2024-02-29"))
        XCTAssertNotNil(Days.date("2000-02-29"))
        XCTAssertEqual(Days.add("2024-02-28", 1), "2024-02-29")
        XCTAssertEqual(Days.add("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(Days.between("2026-12-18", "2027-05-01"), 134)
        XCTAssertEqual(Days.weekday("2026-12-18"), 5, "a Friday")
        XCTAssertEqual(Days.label("2026-12-18"), "Fri 18 Dec")
    }

    func testPlanningWorksOpenOutOnce() {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
        s.isDataFolder = true
        let p = Planning(s, today: "2026-12-18")
        XCTAssertEqual(p.open.count, 0)
        // a copy shares what was worked out (the snapshot under it never changes)
        let q = p
        XCTAssertEqual(q.open.count, 0)
    }
}
