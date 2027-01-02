// covers: Sources/Calendar/{SecondZone,CalendarGrids,CalendarView,CalendarSettings,EventSheets,CalendarStore}.swift, Sources/Applications/{SchoolSide,SchoolHero,SchoolPage}.swift, Sources/Common/TestHooks+CallEvent.swift, NC/{Zones,SchoolStretch}.swift
import XCTest

/// A second time zone on the iPad (this class) and the iPhone (SecondZonePhoneTests): picked from the Calendar's menu and found in
/// Settings, its hours beside his own, an event's time there under its sheet, and when a school's deadline closes here. `-calZone`
/// starts with a place picked. The Macs' clock is UTC, so New York and India are both elsewhere. Screenshots "second-zone-…", dark.
class SecondZoneTests: XCTestCase {
    var app = XCUIApplication()
    private var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func shot(_ name: String) { sleep(1); tableShot((phone ? "phone-" : "") + "second-zone-" + name) }

    private func launch(_ more: [String]) {
        app = XCUIApplication()
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestDark"] + more)
    }

    private func calendar(_ mode: String, _ more: [String] = []) {
        // none picked unless a test says so: a place an earlier test chose stays in the app's settings
        launch(["-calMode", mode] + (more.contains("-calZone") ? more : ["-calZone", ""] + more))
        app.openPlace("calendar", "go-p-calendar")
        XCTAssertTrue(app.el("calendar-view").waitForExistence(timeout: 15), "the Calendar didn't open")
        sleep(1)
    }

    private func openPicker() {
        let menu = app.buttons["cal-more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the Calendar has no three dots")
        menu.tap()
        let item = app.buttons["cal-second-zone"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "its menu has no Second time zone")
        sleep(1)
        item.tap()
        XCTAssertTrue(app.el("zone-pick-none").waitForExistence(timeout: 8), "the places didn't open")
    }

    /// Off at first; a place found by name puts its hours beside his, and None takes them away again.
    func testPickAPlace() {
        calendar("day")
        XCTAssertFalse(app.el("cal-second-hours").exists, "a second place's hours show with none picked")
        openPicker()
        shot("places")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search over the places")
        field.tap()
        field.typeText("kolkata")
        let india = app.buttons["zone-pick-Asia/Kolkata"].firstMatch
        XCTAssertTrue(india.waitForExistence(timeout: 5), "India isn't found by its zone")
        XCTAssertTrue(app.buttons["zone-pick-Asia/Tokyo"].firstMatch.waitForNonExistence(timeout: 5), "the search leaves the others")
        india.tap()
        let hours = app.el("cal-second-hours")
        XCTAssertTrue(hours.waitForExistence(timeout: 8), "India's hours aren't beside his")
        XCTAssertEqual(hours.label, "Hours in India")
        XCTAssertTrue((hours.value as? String ?? "").contains(":30"), "the half hour is lost: \(hours.value ?? "")")
        XCTAssertEqual(app.el("cal-second-name").label, "India")
        shot("day")
        // (remembered on this device, so it is put back as it was)
        openPicker()
        app.buttons["zone-pick-none"].firstMatch.tap()
        XCTAssertTrue(hours.waitForNonExistence(timeout: 8), "None left its hours")
    }

    /// The days together: all on one line with the heads; the upright iPhone's Week has no room for them.
    func testSeveralDays() {
        calendar("three", ["-calZone", "America/New_York"])
        XCTAssertTrue(app.el("cal-second-hours").waitForExistence(timeout: 8), "no second hours beside three days")
        XCTAssertEqual(app.el("cal-second-name").label, "New York")
        shot("three-days")
        calendar("week", ["-calZone", "America/New_York"])
        XCTAssertEqual(app.el("cal-second-hours").waitForExistence(timeout: 5), !phone, "the Week's second hours")
        shot("week")
    }

    func testAnEventAndSettings() {
        calendar("day", ["-calZone", "America/New_York", "-NexusTestCallEvent"])
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Maths help call'")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 10), "the call isn't on today")
        let hours = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH 'Maths help call'")).firstMatch
        for _ in 0..<4 where !event.isHittable && hours.exists { hours.swipeUp(velocity: .slow) }
        event.tap()
        let line = app.el("event-second-zone")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "the event doesn't say its time in New York")
        XCTAssertTrue(line.label.hasSuffix("in New York") && line.label.contains(" to "), "not its start to end: \(line.label)")
        sleep(1)
        shot("event")
        app.navigationBars["Event Details"].buttons["Done"].tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 8), "Done left the event")

        app.openPlace("settings", "go-p-settings")
        app.openSettingsSection("calendar")
        let row = app.el("settings-second-zone")
        for _ in 0..<12 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.isHittable, "Settings has no Second time zone")
        XCTAssertTrue(row.label.contains("New York"), "it doesn't say the place: \(row.label)")
        shot("settings")
        row.tap()
        XCTAssertTrue(app.el("zone-pick-none").waitForExistence(timeout: 8), "the same places didn't open from Settings")
    }

    /// Under a deadline still ahead, beside the list and on the school's page; nothing with no place to go by.
    func testASchoolsDeadline() {
        launch(["-NexusTestSeason", "-calZone", "America/New_York"])
        app.openPlace("applications", "go-p-applications")
        app.pickSchool("brindle")
        let closes = app.el("school-closes")
        XCTAssertTrue(closes.waitForExistence(timeout: 8), "the school doesn't say when it closes here")
        XCTAssertTrue(closes.label.hasPrefix("11:59pm in ") && closes.label.hasSuffix(" here"), closes.label)
        shot("school-side")
        sleep(1)
        app.buttons["side-open"].firstMatch.tap()
        let hero = app.el("school-hero")
        XCTAssertTrue(hero.waitForExistence(timeout: 10), "its page didn't open")
        XCTAssertTrue(hero.descendants(matching: .any).matching(identifier: "school-closes").firstMatch.waitForExistence(timeout: 8), "its page doesn't say it")
        shot("school-page")
    }
}

/// The same on the iPhone.
final class SecondZonePhoneTests: SecondZoneTests {
    override class var forPhone: Bool { true }
}
