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
}
