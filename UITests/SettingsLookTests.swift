// covers: Sources/Screens/SettingsView.swift, Sources/Screens/SettingsHead.swift, NC/{SettingsNeeds,SettingsFind}.swift
import XCTest

/// Settings as the laptop's page of Dec 23 2026: what needs him with its press, or one line when all is well, then the sections in
/// their groups (beside the open one on the iPad, each on a page on the iPhone). The facts are made up (`-NexusTestSettings
/// needs|well`). Screenshots are "settings-look-…" (iPad) and "phone-settings-look-…" (iPhone).
class SettingsLookTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-settings-look-" : "settings-look-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ facts: String, dark: Bool = false) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSettings", facts]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up")
        XCTAssertTrue(app.goStraight(to: "settings", until: el("settings-line")), "Settings didn't open on how things stand")
        sleep(1)
    }

    func needs(dark: Bool) {
        let mode = dark ? "dark" : "light"
        open("needs", dark: dark)
        XCTAssertEqual(el("settings-line").label, "3 things need you")
        for id in ["notices", "conflicts", "claude"] {
            XCTAssertTrue(app.buttons["settings-fix-" + id].firstMatch.isHittable, "no press for \(id)")
        }
        XCTAssertTrue(app.buttons["settings-section-sync"].firstMatch.label.contains("Needs you"), "Sync's row doesn't say it needs you")
        shot("needs-\(mode)")
        app.buttons["settings-fix-conflicts"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Hub address")).firstMatch.waitForExistence(timeout: 10), "See them didn't open Sync")
        shot("sync-\(mode)")
    }

    func well(dark: Bool) {
        let mode = dark ? "dark" : "light"
        open("well", dark: dark)
        XCTAssertEqual(el("settings-line").label, "All is well: calendars connected, in sync, reminders on.")
        XCTAssertFalse(app.buttons["settings-fix-claude"].firstMatch.exists, "a press with nothing to fix")
        shot("well-\(mode)")
        app.openSettingsSection("look")
        XCTAssertTrue(app.switches["settings-glass"].firstMatch.waitForExistence(timeout: 8), "Look didn't open")
        shot("look-\(mode)")
        guard phone else { return }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openSettingsSection("about")
        XCTAssertTrue(el("settings-day-start").waitForExistence(timeout: 8), "About didn't open")
    }

    func testNeedsLight() { needs(dark: false) }
    func testNeedsDark() { needs(dark: true) }
    func testWellLight() { well(dark: false) }
    func testWellDark() { well(dark: true) }

    /// The find field shows every section the words find, with a typo forgiven, and nothing else.
    func testFinding() {
        open("needs")
        let field = app.searchFields["Find a setting"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Settings has no find field")
        field.tap()
        field.typeText("glas")
        XCTAssertTrue(app.switches["settings-glass"].firstMatch.waitForExistence(timeout: 8), "“glas” doesn't find Glass")
        XCTAssertFalse(el("settings-day-start").exists, "About shows for “glas”")
        shot("finding")
        field.typeText("zzz")
        XCTAssertTrue(app.staticTexts["settings-none"].firstMatch.waitForExistence(timeout: 5), "nothing said for words no section has")
    }

    /// Held upright the list and a section don't fit beside the sidebar: the rows open pages, as on the iPhone.
    func testUpright() throws {
        try XCTSkipIf(phone, "iPad only")
        open("needs")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(el("settings-line").exists, "the line went on turning")
        shot("upright")
        app.openSettingsSection("look")
        XCTAssertTrue(app.switches["settings-glass"].firstMatch.waitForExistence(timeout: 8), "Look didn't open upright")
        shot("upright-look")
    }
}

final class SettingsLookPhoneTests: SettingsLookTests {
    override class var forPhone: Bool { true }
}
