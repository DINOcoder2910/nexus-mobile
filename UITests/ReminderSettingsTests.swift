// covers: Sources/Reminders/ReminderSettingsView.swift, Sources/Reminders/ReminderCenter.swift, NC/Reminders.swift
import XCTest
import UIKit

/// Settings › Reminders on the iPad (the iPhone below): the section says each deadline comes once and a task's own Remind me
/// comes at its time with Done and Snooze. Screenshots "reminders-…" for the ship it.
class ReminderSettingsTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var device: String { Self.forPhone ? "iphone" : "ipad" }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let full = "reminders-\(device)-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func openSettings() {
        if Self.forPhone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
            let row = app.buttons["Settings"].firstMatch
            var n = 0
            while !(row.exists && row.isHittable) && n < 8 { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp(); n += 1 }
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        sleep(2)
    }

    func testTheRemindersSectionSaysEachThingComesOnce() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        openSettings()
        app.openSettingsSection("reminders")
        let footer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "each deadline once")).firstMatch
        var swipes = 0
        while !(footer.exists && footer.isHittable) && swipes < 20 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(footer.isHittable, "Settings › Reminders doesn't say each deadline comes once")
        XCTAssertTrue(footer.label.contains("Remind me"), "it doesn't name a task's own Remind me")
        XCTAssertTrue(footer.label.contains("Start timer when it begins"), "it doesn't say a linked event brings Start timer")
        // the section's switches above its footer, in view for the picture
        app.swipeDown(velocity: .slow)
        XCTAssertTrue(app.switches["Start timer when a linked event begins"].firstMatch.waitForExistence(timeout: 5), "no switch for it")
        shot("settings")
    }
}

final class ReminderSettingsPhoneTests: ReminderSettingsTests {
    override class var forPhone: Bool { true }
}
