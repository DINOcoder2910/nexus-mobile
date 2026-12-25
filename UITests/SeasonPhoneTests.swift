// covers: Sources/Applications/{SeasonView,SeasonResults,CompareOffers,ApplicationsView}.swift, NC/{Season,Apps,AppsModel,AppsResults,OfferTable}.swift, Sources/Common/TestHooks+Season.swift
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

    /// Compare offers: two schools said yes, side by side with the cheapest marked, and "I'm going here" with its Undo
    func testCompareOffers() {
        tracker()
        let open = app.buttons["results-compare"].firstMatch
        var n = 0
        while !(open.exists && open.isHittable) && n < 6 { app.swipeUp(); sleep(1); n += 1 }
        XCTAssertTrue(open.waitForExistence(timeout: 5), "two offers and no Compare offers")
        open.tap()
        XCTAssertTrue(el("compare-net").waitForExistence(timeout: 10), "the comparison didn't open")
        XCTAssertTrue(el("compare-reply").exists, "no reply day")
        // its top near the top of the page, for the picture
        let head = app.buttons["compare-school-wexcombe"].firstMatch
        n = 0
        while head.frame.minY > app.windows.firstMatch.frame.height * 0.4 && n < 5 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
            sleep(1)
            n += 1
        }
        shot("season-phone-offers")
        let commit = app.buttons["commit-wexcombe"].firstMatch
        n = 0
        while !(commit.exists && commit.isHittable) && n < 6 { app.swipeUp(velocity: .slow); sleep(1); n += 1 }
        XCTAssertTrue(commit.exists, "no I'm going here")
        commit.tap()
        XCTAssertTrue(el("going-wexcombe").waitForExistence(timeout: 15), "it doesn't say he is going there")
        XCTAssertFalse(app.buttons["commit-ashcombe"].firstMatch.isEnabled, "he can go to two schools")
        shot("season-phone-going")
        app.buttons["commit-undo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["commit-wexcombe"].firstMatch.waitForExistence(timeout: 15), "Undo left it")
    }

    func testDark() {
        tracker(["-NexusTestDark"])
        shot("season-phone-dark")
    }
}
