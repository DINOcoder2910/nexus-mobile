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

    /// ⌘K's settings + Tab lists the sections the find field shows (Dec 19 2026)
    func testSectionsForTheBox() {
        XCTAssertEqual(SettingsFind.found("").count, SettingsFind.sections.count, "no words: every section")
        XCTAssertEqual(SettingsFind.found("widgets").map(\.key), ["widgets"])
        XCTAssertEqual(SettingsFind.found("day starts").map(\.key), ["about"])
        XCTAssertTrue(SettingsFind.found("remindrs").map(\.key).contains("reminders"), "a typo is forgiven")
        XCTAssertTrue(SettingsFind.found("zzqqxx").isEmpty)
        XCTAssertEqual(Set(SettingsFind.sections.map(\.key)).count, SettingsFind.sections.count, "keys differ")
        XCTAssertEqual(Set(SettingsFind.sections.map(\.words)).count, SettingsFind.sections.count, "each section's words differ")
    }
}
