// covers: Sources/Common/TestHooks+Season.swift, Sources/Applications/{SeasonView,SeasonResults,ApplicationsView}.swift, NC/{Season,Apps,AppsModel,AppsResults}.swift
import XCTest

/// The Tracker's season (Dec 23 2026) on the iPad, on a full one with invented schools (`-NexusTestSeason`): the line across the page
/// with each deadline's work under it, a date tapped, a piece of work opened, a result recorded, upright and in dark. The
/// screenshots are "season-…". Skips itself on the iPhone.
final class SeasonPadTests: XCTestCase {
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
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func tracker(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestSeason"] + more
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 40), "the sidebar isn't up")
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()
        XCTAssertTrue(el("apps-season").waitForExistence(timeout: 15), "the Tracker has no season")
        sleep(2)
    }

    func testTheSeason() {
        tracker()
        shot("season-pad")
        XCTAssertTrue(el("season-reply").exists, "1 May isn't on the line")
        XCTAssertTrue(el("apps-school-aldermoor").exists, "a sent school isn't on the line")
        XCTAssertTrue(el("season-answer-carrow").exists, "the answer day isn't on the line")
        XCTAssertTrue(el("apps-sum").label.contains("next:"), "the sentence doesn't name the next deadline: \(el("apps-sum").label)")

        // the last deadline's date brings its work in
        let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'season-day-'"))
        XCTAssertGreaterThan(days.count, 2, "the deadlines aren't on the line")
        let last = days.element(boundBy: days.count - 1)
        if last.isHittable { last.tap() }
        sleep(1)
        shot("season-pad-picked")

        // the heading opens the whole list, where work is ticked
        let head = app.buttons.matching(identifier: "season-gate").firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 5), "no deadline is open under the line")
        head.tap()
        let done = app.navigationBars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 8), "the deadline's list didn't open")
        sleep(1)
        shot("season-pad-list")
        done.tap()
        sleep(1)

        // a school's mark opens its page
        el("apps-school-brindle").tap()
        XCTAssertTrue(el("school-more").waitForExistence(timeout: 10), "Brindle's page didn't open")
    }

    func testAResult() {
        tracker()
        let result = app.buttons["results-record-aldermoor"].firstMatch
        var n = 0
        // (a drag on the Tracker itself: a swipe on the whole app moved the sidebar)
        let page = app.windows.firstMatch
        while !(result.exists && result.isHittable) && n < 6 {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.75)).press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.3)))
            sleep(1)
            n += 1
        }
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Results has no Aldermoor to record")
        result.tap()
        let admitted = app.buttons["Admitted"].firstMatch
        XCTAssertTrue(admitted.waitForExistence(timeout: 5), "the menu has no Admitted")
        admitted.tap()
        let said = NSPredicate(format: "label CONTAINS 'Admitted'")
        expectation(for: said, evaluatedWith: result)
        waitForExpectations(timeout: 12)
        sleep(1)
        shot("season-pad-result")
    }

    func testDark() {
        tracker(["-NexusTestDark"])
        shot("season-pad-dark")
    }

    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        tracker()
        shot("season-pad-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
    }
}
