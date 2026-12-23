// covers: Sources/Applications/{SchoolPage,SchoolHero,SchoolParts,SeasonView}.swift, NC/{SchoolStretch,Season}.swift
import XCTest

/// A school's page (Dec 23 2026) on the iPhone, on the full season with invented schools (`-NexusTestSeason`): before sending, sent and
/// admitted, each with what matters then, and dark. The screenshots are "school-phone-…". Skips itself on the iPad.
final class SchoolPhoneTests: XCTestCase {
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
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true

    }


    func open(_ id: String, _ more: [String] = []) {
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
        let mark = el("apps-school-\(id)")
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "\(id) isn't on the line")
        swipes = 0
        while !mark.isHittable && swipes < 6 { app.swipeUp(velocity: .slow); sleep(1); swipes += 1 }
        mark.tap()
        XCTAssertTrue(el("school-hero").waitForExistence(timeout: 10), "\(id)'s page has no hero")
        sleep(2)
    }

    func testBeforeSending() {
        open("hollin")
        shot("school-phone-before")
        // the line stands upright: a day under the one before it
        XCTAssertGreaterThan(el("school-stop-gate").frame.minY, el("school-stop-today").frame.maxY - 1, "the line isn't upright")
        XCTAssertFalse(app.buttons["school-result"].exists, "a result is asked for before it is sent")
        app.swipeUp()
        sleep(1)
        shot("school-phone-before-left")
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        shot("school-phone-before-lower")
    }

    func testSent() {
        open("carrow")
        shot("school-phone-sent")
        XCTAssertTrue(app.buttons["school-result"].firstMatch.exists, "a sent school has no Add the result")
        XCTAssertTrue(app.buttons["school-portal"].firstMatch.exists, "the portal isn't there once it is sent")
    }

    func testAdmitted() {
        open("ashcombe")
        shot("school-phone-admitted")
        app.swipeUp()
        sleep(1)
        shot("school-phone-admitted-lower")
        XCTAssertTrue(app.buttons["school-offer"].firstMatch.exists, "the offer can't be changed")
    }

    func testDark() {
        open("ashcombe", ["-NexusTestDark"])
        shot("school-phone-dark")
    }
}
