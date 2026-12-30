// covers: Sources/Applications/{SeasonView,SeasonDayDetail,SeasonResults,CompareOffers,ApplicationsView}.swift, NC/{Season,SeasonFit,Apps,AppsModel,AppsResults,OfferTable}.swift, Sources/Common/TestHooks+Season.swift
import XCTest

/// The season over Applications (Dec 23 2026) on the iPhone, on a full one with invented schools (`-NexusTestSeason`): one short line
/// that slides sideways and starts at today, and the offers side by side. The screenshots are "season-phone-…". Skips itself on the iPad.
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
        XCTAssertTrue(el("apps-season").waitForExistence(timeout: 15), "Applications has no season")
        sleep(2)
    }

    func testTheSeasonSlides() {
        tracker()
        shot("season-phone")
        XCTAssertTrue(el("season-today").isHittable, "the line doesn't start at today")
        let line = el("apps-season")
        XCTAssertLessThan(line.frame.height, 190, "the line isn't short")
        // it slides sideways to 1 May
        var n = 0
        // (by where it stands: XCTest fails the test when asked whether a point off the screen can be pressed)
        let screen = app.windows.firstMatch.frame, reply = el("season-reply")
        func inSight() -> Bool { reply.exists && reply.frame.width > 0 && reply.frame.minX >= 0 && reply.frame.maxX <= screen.maxX }
        while !inSight() && n < 8 { line.swipeLeft(); sleep(1); n += 1 }
        XCTAssertTrue(inSight(), "1 May isn't on the line")
        shot("season-phone-slid")
    }

    /// the results and offers, from the three dots
    func results() {
        app.buttons["apps-more"].firstMatch.tap()
        let row = app.buttons["Results and offers"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the menu has no Results and offers")
        row.tap()
        XCTAssertTrue(el("apps-results").waitForExistence(timeout: 10), "the results didn't open")
        sleep(1)
    }

    /// Compare offers: two schools said yes, side by side with the cheapest marked, and "I'm going here" with its Undo
    func testCompareOffers() {
        tracker()
        // two said yes: Answered opens them side by side
        results()
        var n = 0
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
