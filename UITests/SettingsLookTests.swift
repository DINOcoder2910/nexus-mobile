// covers: Sources/Screens/{SettingsView,SettingsHead,SyncSettings}.swift, Sources/Calendar/CalendarSettings.swift, Sources/Sync/SyncService.swift, NC/{SettingsNeeds,SettingsFind,StandbyHub}.swift
import XCTest

/// Settings as the laptop's page of Dec 28 2026: Needs you first in the list, only while something does, and what is open beside the
/// list on the iPad, on a page of its own on the iPhone. The facts are made up (`-NexusTestSettings needs|well|stopped`). Screenshots
/// are "settings-look-…" (iPad) and "phone-settings-look-…" (iPhone), "…-compact-…" in Compact.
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

    var needsRow: XCUIElement { app.buttons["settings-section-needs"].firstMatch }

    func open(_ facts: String, dark: Bool = false, compact: Bool = false, standby: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSettings", facts] + (dark ? ["-NexusTestDark"] : []) + (compact ? ["-NexusTestLayoutCompact"] : [])
            + (standby.map { ["-NexusTestStandby", $0] } ?? [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up")
        XCTAssertTrue(app.goStraight(to: "settings", until: app.scrollViews["settings-parts"].firstMatch), "Settings didn't open")
        sleep(1)
    }

    func title(_ name: String, _ why: String) {
        let t = app.staticTexts.matching(NSPredicate(format: "identifier == 'settings-title' AND label == %@", name)).firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 8), why)
    }

    /// Needs you: open already beside the iPad's list, the first row's page on the iPhone.
    func openNeeds() {
        XCTAssertTrue(needsRow.waitForExistence(timeout: 8), "the list has no Needs you")
        XCTAssertEqual(needsRow.value as? String, "3", "the count on Needs you")
        if phone { needsRow.tap() } else { XCTAssertTrue(needsRow.isSelected, "Settings didn't open on Needs you") }
        title("Needs you", "Needs you isn't open")
    }

    func needs(dark: Bool) {
        let mode = dark ? "dark" : "light"
        open("needs", dark: dark)
        XCTAssertTrue(app.buttons["settings-section-sync"].firstMatch.label.contains("Needs you"), "Sync's row doesn't say it needs you")
        if phone { shot("list-\(mode)") }
        openNeeds()
        for id in ["notices", "conflicts", "claude"] {
            XCTAssertTrue(app.buttons["settings-fix-" + id].firstMatch.isHittable, "no press for \(id)")
        }
        shot("needs-\(mode)")
        app.buttons["settings-fix-conflicts"].firstMatch.tap()
        title("Sync", "See them didn't open Sync")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Hub address")).firstMatch.waitForExistence(timeout: 10), "Sync has no settings")
        if !phone { XCTAssertTrue(needsRow.exists && !needsRow.isSelected, "Needs you left the list, or is still lit") }
        shot("sync-\(mode)")
    }

    func well(dark: Bool) {
        let mode = dark ? "dark" : "light"
        open("well", dark: dark)
        XCTAssertFalse(needsRow.exists, "Needs you with nothing to fix")
        if !phone { title("Calendar", "the first section isn't open") }
        shot("well-\(mode)")
        app.openSettingsSection("look")
        XCTAssertTrue(app.switches["settings-glass"].firstMatch.waitForExistence(timeout: 8), "Look didn't open")
        title("Look", "Look doesn't say its name")
        shot("look-\(mode)")
        guard phone else { return }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openSettingsSection("about")
        XCTAssertTrue(el("settings-day-start").waitForExistence(timeout: 8), "About didn't open")
    }

    func testCompact() {
        open("needs", dark: true, compact: true)
        if phone { shot("compact-list-dark") }
        openNeeds()
        shot("compact-needs-dark")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() }
        app.openSettingsSection("look")
        title("Look", "Look didn't open in Compact")
        shot("compact-look-dark")
    }

    /// Calendars and Sync say their own need first, and each only once.
    func testASectionSaysItsNeedFirst() {
        open("stopped", dark: true)
        app.openSettingsSection("calendar")
        title("Calendar", "Calendar didn't open")
        XCTAssertTrue(app.buttons["settings-fix-calendar"].firstMatch.waitForExistence(timeout: 8), "Calendar doesn't say what it needs")
        shot("calendar-stopped-dark")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() }
        app.openSettingsSection("sync")
        title("Sync", "Sync didn't open")
        XCTAssertTrue(app.buttons["settings-fix-sync"].firstMatch.waitForExistence(timeout: 8), "Sync doesn't say what it needs")
        shot("sync-stopped-dark")
    }

    /// If the G14 is away (`-NexusTestStandby`: who answers, no network): one press to the laptop and one back, each only once the
    /// other end answers; back anyway when the G14 doesn't.
    func testSyncThroughTheLaptop() {
        func start(_ who: String) {
            open("well", dark: true, standby: who)
            app.openSettingsSection("sync")
            title("Sync", "Sync didn't open")
            app.slide(to: el("standby-laptop"))
            XCTAssertTrue(app.buttons["standby-laptop"].firstMatch.waitForExistence(timeout: 8), "no Sync through the laptop")
        }
        // the laptop's hub is off: said, and nothing changed
        start("g14")
        app.buttons["standby-laptop"].firstMatch.tap()
        sleep(1)
        app.slide(to: el("standby-said"))
        XCTAssertTrue(el("standby-said").waitForExistence(timeout: 8), "nothing said when the laptop doesn't answer")
        XCTAssertFalse(el("standby-on").exists, "moved to a laptop that doesn't answer")
        shot("standby-laptop-silent-dark")
        app.terminate()
        // the G14 is gone: over to the laptop, and back anyway
        start("laptop")
        shot("standby-offer-dark")
        app.buttons["standby-laptop"].firstMatch.tap()
        XCTAssertTrue(el("standby-on").waitForExistence(timeout: 8), "didn't move to the laptop")
        shot("standby-on-dark")
        app.slide(to: el("standby-back"))
        app.buttons["standby-back"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(el("standby-on").exists, "left the laptop before being told to")
        let anyway = app.buttons["standby-anyway"].firstMatch
        app.slide(to: anyway)
        XCTAssertTrue(anyway.exists, "no way back while the G14 doesn't answer")
        shot("standby-g14-silent-dark")
        anyway.tap()
        XCTAssertTrue(app.buttons["standby-laptop"].firstMatch.waitForExistence(timeout: 8), "didn't go back to the G14")
        XCTAssertFalse(el("standby-on").exists, "still says it syncs through the laptop")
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
        XCTAssertTrue(needsRow.waitForExistence(timeout: 8), "Needs you went on turning")
        shot("upright")
        app.openSettingsSection("look")
        XCTAssertTrue(app.switches["settings-glass"].firstMatch.waitForExistence(timeout: 8), "Look didn't open upright")
        shot("upright-look")
    }
}

final class SettingsLookPhoneTests: SettingsLookTests {
    override class var forPhone: Bool { true }
}
