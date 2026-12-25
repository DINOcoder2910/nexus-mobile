// covers: Sources/Applications/{SchoolPage,SchoolHero,SchoolParts,SeasonView}.swift, NC/{SchoolStretch,Season}.swift
import XCTest

/// A school's page (Dec 23 2026) on the iPad, on the full season with invented schools (`-NexusTestSeason`): before sending, sent and
/// admitted, each with what matters then, and dark. The screenshots are "school-pad-…". Skips itself on the iPhone.
final class SchoolPadTests: XCTestCase {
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

    func open(_ id: String, _ more: [String] = []) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestSeason"] + more
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 40), "the sidebar isn't up")
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()
        XCTAssertTrue(el("apps-season").waitForExistence(timeout: 15), "the Tracker has no season")
        sleep(1)
        page(id)
    }

    func page(_ id: String) {
        let mark = el("apps-school-\(id)")
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "\(id) isn't on the line")
        mark.tap()
        XCTAssertTrue(el("school-hero").waitForExistence(timeout: 10), "\(id)'s page has no hero")
        sleep(2)
    }

    func testAsItStands() {
        // before sending: what is left comes first, a result isn't asked for
        open("hollin")
        shot("school-pad-before")
        XCTAssertTrue(el("school-left").exists, "nothing says what is left")
        XCTAssertTrue(el("school-stop-gate").exists, "the deadline isn't on the line")
        XCTAssertTrue(el("school-stop-soft").exists, "the school's own deadline isn't on the line")
        XCTAssertFalse(app.buttons["school-result"].exists, "a result is asked for before it is sent")
        XCTAssertTrue(app.buttons["school-round-rd"].firstMatch.exists, "his round has no row")
        XCTAssertFalse(app.buttons["school-round-ed"].exists, "a round with nothing known takes a row")
        app.buttons["school-claude"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Check the school's site"].firstMatch.waitForExistence(timeout: 5), "Ask Claude has no site check")
        shot("school-pad-claude")
    }

    func testSent() {
        open("carrow")
        shot("school-pad-sent")
        XCTAssertTrue(el("school-stop-answer").exists, "the day of the answer isn't on the line")
        XCTAssertTrue(app.buttons["school-portal"].firstMatch.exists, "the portal isn't there once it is sent")
        let sent = app.buttons["school-sent"].firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5), "what he sent isn't there")
        var n = 0
        while !sent.isHittable && n < 4 { app.swipeUp(); n += 1 }
        sent.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Part 1"].firstMatch.exists, "what he sent didn't open")
        shot("school-pad-sent-open")
    }

    func testAdmitted() {
        open("ashcombe")
        shot("school-pad-admitted")
        XCTAssertTrue(el("school-net").exists, "the offer doesn't say what a year costs")
        XCTAssertTrue(app.buttons["school-offer"].firstMatch.exists, "the offer can't be changed")
    }

    func testDark() {
        open("hollin", ["-NexusTestDark"])
        shot("school-pad-dark")
    }

    func testPortrait() {
        XCUIDevice.shared.orientation = .portrait
        open("hollin")
        shot("school-pad-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
    }
}
