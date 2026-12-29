// covers: Sources/Calendar/{CalendarSettings,EventSheets,CalendarStore}.swift, NC/{CalendarPick,PlaceLink}.swift
import XCTest

/// Where an event made on the iPad (this class) or the iPhone (NewEventsCalendarPhoneTests) goes: Settings › Calendars › New events
/// go to (Automatic = his Google calendar, the one the laptop adds to) with a line saying where they go now, and the Calendar's
/// New event form opening on that calendar. The simulator has no Google account, so its line warns that the laptop won't see them.
/// Screenshots "new-events-…".
class NewEventsCalendarTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-" : "") + "new-events-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func openSettings() {
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            go.tap()
            let row = app.buttons["sidebar-Settings"].firstMatch
            var n = 0
            while !(row.exists && row.isHittable && row.frame.maxY < app.frame.height * 0.8) && n < 8 { app.swipeUp(velocity: .slow); n += 1 }
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        sleep(2)
    }

    func testNewEventsGoToTheLaptopsCalendarAndSettingsSaysWhere() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")

        // the Calendar's New event form
        if phone {
            let tab = app.tabBars.buttons["Calendar"]
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Calendar tab")
            tab.tap()
        } else {
            let row = app.staticTexts["Calendar"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "the sidebar has no Calendar")
            row.tap()
        }
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 15), "the Calendar didn't open")
        let add = app.buttons["New event"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no New event button")
        add.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the New event form didn't open")
        sleep(1)
        shot("form")
        cancel.tap()
        sleep(1)

        // Settings › Calendars › New events go to
        openSettings()
        app.openSettingsSection("calendar")
        let ask = app.buttons["settings-fix-calendar"].firstMatch
        if ask.exists { ask.tap(); sleep(2) }
        let note = el("cal-new-events-note")
        var swipes = 0
        while !(note.exists && note.isHittable) && swipes < 20 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(note.isHittable, "Settings › Calendars doesn't say where new events go")
        XCTAssertTrue(note.label.contains("Google") || note.label.contains("go to"), "the line doesn't say where: \(note.label)")
        XCTAssertTrue(el("cal-new-events-to").exists, "no New events go to picker")
        shot("settings")
    }
}

final class NewEventsCalendarPhoneTests: NewEventsCalendarTests {
    override class var forPhone: Bool { true }
}
