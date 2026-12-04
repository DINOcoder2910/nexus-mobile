// covers: Sources/Screens/SettingsView.swift, Sources/Time/TimeViews.swift, Sources/Recordings/RecordingsView.swift, Sources/Applications/ApplicationsView.swift
import XCTest

/// The Dec 4 2026 improvement rounds on the iPad: Settings has a find field that narrows its sections, the Time screen starts a
/// timer on one of today's tasks when none runs, and the Applications runway (its right edge fades). The screenshots ("rounds-…")
/// are printed in the ui-check log for the thread to show. Skips itself on the iPhone.
final class RoundsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.otherElements["today-list"].waitForExistence(timeout: 15), "Today isn't up after the sample data")
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    /// a sidebar row by its title, scrolling the sidebar until it can be tapped
    func sidebarRow(_ title: String) -> XCUIElement {
        let row = app.buttons[title].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        return row
    }

    func testSettingsFindNarrowsTheSections() {
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
        settings.tap()
        let field = app.searchFields["Find a setting"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Settings has no find field")
        shot("rounds-settings")
        field.tap()
        field.typeText("calendar")
        sleep(1)
        XCTAssertFalse(app.staticTexts["Data folder"].firstMatch.exists, "the data folder section still shows for \"calendar\"")
        shot("rounds-settings-find")
        field.typeText("zzz")
        XCTAssertTrue(app.staticTexts["settings-none"].firstMatch.waitForExistence(timeout: 5), "no \"No setting has that.\" for a word no section has")
    }

    func testTimeScreenStartsATimer() {
        let row = sidebarRow("Time")
        XCTAssertTrue(row.exists, "no Time row")
        row.tap()
        let start = app.buttons["time-start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "the Time screen offers no Start on today's tasks")
        shot("rounds-time")
        start.tap()
        XCTAssertTrue(app.buttons["time-start"].firstMatch.waitForNonExistence(timeout: 5), "the Start list stays while a timer runs")
    }

    func testApplicationsRunway() {
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["apps-tab"].waitForExistence(timeout: 10), "Applications didn't open")
        sleep(2)
        shot("rounds-apps-runway")
    }
}
