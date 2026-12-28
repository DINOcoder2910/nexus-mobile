import XCTest
@testable import NexusCore

/// Settings › About › Day starts at, read at launch.
final class DayStartSettingTests: XCTestCase {
    func testDayStartFromSettings() {
        let was = Days.dayStartHour
        defer { Days.dayStartHour = was }
        let d = UserDefaults(suiteName: "nexus-test-daystart")!
        d.removePersistentDomain(forName: "nexus-test-daystart")
        Days.dayStartHour = 4
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 4, "nothing saved: 4 am")
        d.set(2, forKey: Days.dayStartKey)
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 2)
        d.set(13, forKey: Days.dayStartKey)
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 2, "an hour out of range is ignored")
        d.removePersistentDomain(forName: "nexus-test-daystart")
    }

    /// The Calendar shows real dates: 1 am planned on the 20th is in the 21st's column (the laptop's `cal_tasks`), and dropped at
    /// 1 am there it is planned on the 20th again.
    func testTheCalendarPutsTheSmallHoursOnTheNextDate() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-night-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let chem = dir.appendingPathComponent("classes/chem")
        try FileManager.default.createDirectory(at: chem, withIntermediateDirectories: true)
        try "nexus: 2\n".write(to: dir.appendingPathComponent("nexus.yaml"), atomically: true, encoding: .utf8)
        try "label: Classes\norder: 1\nkind: class\n".write(to: dir.appendingPathComponent("classes/group.yaml"), atomically: true, encoding: .utf8)
        try "id: chem\nname: Chemistry HL\n".write(to: chem.appendingPathComponent("workstream.yaml"), atomically: true, encoding: .utf8)
        try """
        tasks:
          - {id: n1, title: Late one, plan: ['2026-11-20 01:00']}
          - {id: n2, title: Morning, plan: ['2026-11-21 10:00']}
          - {id: n3, title: Any time, plan: ['2026-11-21']}

        """.write(to: chem.appendingPathComponent("tasks.yaml"), atomically: true, encoding: .utf8)
        let p = Planning(DataFolder.load(dir), today: "2026-11-20", dayStart: 4)
        XCTAssertEqual(p.timed(onDate: "2026-11-21").map(\.task.id), ["n1", "n2"])
        XCTAssertEqual(p.timed(onDate: "2026-11-21").map(\.minute), [60, 600])
        XCTAssertTrue(p.timed(onDate: "2026-11-20").isEmpty)
        XCTAssertEqual(p.date(of: PlanEntry(day: "2026-11-20", time: "01:00")), "2026-11-21")
        XCTAssertEqual(p.date(of: PlanEntry(day: "2026-11-20")), "2026-11-20")
        XCTAssertEqual(p.planDay(date: "2026-11-21", minute: 60), "2026-11-20")
        XCTAssertEqual(p.planDay(date: "2026-11-21", minute: 240), "2026-11-21")
    }

    /// New page is named by the day, as on the laptop (board.rs page_day_name).
    func testPageNameIsTheDay() {
        XCTAssertEqual(Days.pageName("2026-12-05"), "Sat 5 Dec")
        XCTAssertEqual(Days.pageName("2027-01-11"), "Mon 11 Jan")
        XCTAssertEqual(Days.pageName("nope"), "Untitled")
    }
}
