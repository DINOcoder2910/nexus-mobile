import XCTest
@testable import NexusCore

final class SettingsFindTests: XCTestCase {
    let sections = ["calendar events google outlook", "reminders notifications alerts nudges", "sync hub g14 download upload backup"]

    func testAsWrittenFirst() {
        XCTAssertEqual(SettingsFind.shown("", sections), [true, true, true])
        XCTAssertEqual(SettingsFind.shown("Google calendar", sections), [true, false, false])
        XCTAssertEqual(SettingsFind.shown("the hub's backup", sections), [false, false, true], "small words and 's skipped")
    }

    func testForgivesATypo() {
        XCTAssertEqual(SettingsFind.shown("notifcation", sections), [false, true, false], "one letter off the start of notifications")
        XCTAssertEqual(SettingsFind.shown("calender", sections), [true, false, false])
        XCTAssertEqual(SettingsFind.shown("xyz", sections), [false, false, false])
        XCTAssertEqual(SettingsFind.shown("hab", sections), [false, false, false], "short words aren't guessed at")
    }
}
