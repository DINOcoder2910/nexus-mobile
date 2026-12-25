// covers: Sources/Applications/{SeasonView,SeasonResults,ApplicationsView}.swift, NC/{Season,Apps,AppsModel,AppsResults}.swift, Sources/Common/TestHooks+Season.swift
import XCTest

/// The Tracker's season (Dec 23 2026) on the iPhone, on a full one with invented schools (`-NexusTestSeason`): the line upright, a date a
/// row, the next deadline's work open under it, another opened by a tap. The screenshots are "season-phone-…". Skips itself on the iPad.
final class SeasonPhoneTests: XCTestCase {
    let app = XCUIApplication()

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func tracker(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestSeason"] + more
        app.launch()
        let go = app.tabBars.buttons["Go"]
        XCTAssertTrue(go.waitForExistence(timeout: 40), "no Go tab")
        go.tap()
        // Go's grid makes its tiles as they scroll near
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "sidebar-Applications", "Applications")).firstMatch
        _ = app.buttons["launch-search"].waitForExistence(timeout: 10)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        sleep(1)
        row.tap()
        XCTAssertTrue(el("apps-season").waitForExistence(timeout: 15), "the Tracker has no season")
        sleep(2)
    }

    func testTheSeasonUpright() {
        tracker()
        shot("season-phone")
        XCTAssertTrue(app.buttons.matching(identifier: "season-gate").firstMatch.waitForExistence(timeout: 5), "the next deadline isn't open")
        // another date opens its own work and closes the first
        let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'season-day-'"))
        XCTAssertGreaterThan(days.count, 2, "the deadlines aren't on the line")
        let next = days.element(boundBy: 1)
        var n = 0
        while !next.isHittable && n < 4 { app.swipeUp(); sleep(1); n += 1 }
        next.tap()
        sleep(1)
        XCTAssertEqual(app.buttons.matching(identifier: "season-gate").count, 1, "two deadlines are open at once")
        shot("season-phone-picked")
        app.swipeUp()
        sleep(1)
        shot("season-phone-lower")
        XCTAssertTrue(el("season-reply").exists, "1 May isn't on the line")
        XCTAssertTrue(el("apps-results").exists, "no Results under the season")
    }

    func testDark() {
        tracker(["-NexusTestDark"])
        shot("season-phone-dark")
    }
}
