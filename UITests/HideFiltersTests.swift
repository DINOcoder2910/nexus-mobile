// covers: Sources/Screens/TasksView.swift, Sources/Screens/TaskViewsMenu.swift, NC/TaskViews.swift
import XCTest
import UIKit

/// Tasks' filters hide, not only show (his ask Dec 21 2026: "let me be able to hide certain projects or filters or views instead of
/// only showing some"; the laptop's twin is nexus `desktop/tests/hidefilters.mjs`), on sample data: Hide… leaves a place's tasks
/// out and keeps a struck-through chip that brings them back; a tab pressed and held hides, and ⋯ › Tabs to show brings it back.
/// Screenshots "hide-…" (light and dark) for his ship it; `HideFiltersPhoneTests` runs it on the iPhone.
class HideFiltersTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func starts(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = dark ? ["-NexusTestDark"] : []
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func goTasks() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Tasks"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
            // the first tap of a launch is dropped on a slow Mac (Dec 22: still on Today after it)
            if !el("tasks").waitForExistence(timeout: 8) { app.buttons["sidebar-Tasks"].firstMatch.tap() }
        }
        sleep(2)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        goTasks()
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        // the filters are one panel (Dec 23 2026): the places, the tags, the order
        XCTAssertTrue(el("tasks-filter").waitForExistence(timeout: 8), "no View")
        el("tasks-filter").tap()
        XCTAssertTrue(el("subject-chips").waitForExistence(timeout: 8), "no subject chips")

        // Hide… a place: its tasks leave the list, a struck-through chip stays
        let hideMenu = el("hide-ws")
        XCTAssertTrue(hideMenu.waitForExistence(timeout: 5), "no Hide… beside the subject chips")
        hideMenu.tap()
        let first = starts("hide-ws-")
        XCTAssertTrue(first.waitForExistence(timeout: 4), "Hide… lists no places")
        first.tap()
        sleep(1)
        shot("hide-panel-\(mode)")
        el("filter-done").tap()
        sleep(1)
        let hidden = starts("chip-hidden-ws-")
        XCTAssertTrue(hidden.waitForExistence(timeout: 4), "no struck-through chip for the hidden place")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "hidden")).firstMatch.exists, "the count doesn't say some are hidden")
        shot("hide-place-\(mode)")

        // a tab he doesn't use: press and hold, Hide; ⋯ › Tabs to show brings it back
        let done = el("lens-Done")
        if done.waitForExistence(timeout: 4) {
            done.press(forDuration: 1.2)
            let hideTab = app.buttons["Hide the Done tab"].firstMatch
            XCTAssertTrue(hideTab.waitForExistence(timeout: 4), "no Hide the Done tab")
            hideTab.tap()
            sleep(1)
            XCTAssertFalse(el("lens-Done").exists, "the Done tab is still in the row")
            XCTAssertTrue(el("tasks-more").exists, "no ⋯")
            el("tasks-more").tap()
            let tabs = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tabs to show'")).firstMatch
            XCTAssertTrue(tabs.waitForExistence(timeout: 4), "⋯ has no Tabs to show")
            tabs.tap()
            sleep(1)
            shot("hide-tabs-menu-\(mode)")
            // (a menu's rows often lose the ids given in SwiftUI: fall back to the row's label, as the PDF tests' menuItem does)
            var back = el("lens-shown-done")
            if !back.waitForExistence(timeout: 4) { back = app.buttons["Done"].firstMatch }
            XCTAssertTrue(back.waitForExistence(timeout: 4), "the tabs menu has no Done")
            back.tap()
            sleep(1)
            XCTAssertTrue(el("lens-Done").waitForExistence(timeout: 4), "the Done tab didn't come back")
        }

        // the struck chip shows the place again
        hidden.tap()
        sleep(1)
        XCTAssertFalse(starts("chip-hidden-ws-").exists, "still hidden after a tap on its chip")
    }

    func testHideFiltersLight() { run(dark: false) }
    func testHideFiltersDark() { run(dark: true) }
}

final class HideFiltersPhoneTests: HideFiltersTests {
    override class var forPhone: Bool { true }
}
