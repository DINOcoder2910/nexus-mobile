// covers: Sources/Screens/HomeView.swift, Sources/Claude/DayBriefCard.swift
import XCTest

/// Home's look on the iPad (Dec 1 2026, "Make the Nexus UI wow"): the day brief lit beside Where things stand, the key dates, the
/// Inbox. The screenshots ("home-look-…") are printed in the UI check log, light and dark. Skips itself on the iPhone.
final class HomeLookTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestNestedNotebooks"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        let home = app.buttons["Home"].firstMatch.exists ? app.buttons["Home"].firstMatch : app.staticTexts["Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "the sidebar has no Home")
        home.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home-fig-slipped"].waitForExistence(timeout: 15), "Home has no figures")
        sleep(2)
        shot("home-look-\(mode)")
        XCTAssertTrue(app.descendants(matching: .any)["day-brief"].firstMatch.isHittable, "the day brief is on screen")
    }

    func testHomeLight() { run(dark: false) }
    func testHomeDark() { run(dark: true) }
}
