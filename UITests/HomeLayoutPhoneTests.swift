// covers: Sources/Screens/{HomeView,HomeSky,HomeNeedsYou,HomeComingUp}.swift, Sources/Claude/DayBriefCard.swift, NC/{HomeSky,HomeNeeds,HomeComing,PanesPlan}.swift
import XCTest

/// Home as redrawn on the iPhone (HomeLayoutTests' twin): the sky with its figures and buttons under the greeting, then Needs you and
/// Coming up one under the other. Screenshots "home-phone-…".
final class HomeLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(HomeLayout.arguments + ["-NexusTestFresh", UUID().uuidString] + more)
        XCTAssertTrue(app.goStraight(to: "home", until: app.el("home-sky")), "Home didn't open")
        sleep(2)
    }

    func testBriefRowAndComingUp() {
        open(["-NexusTestDark"])
        tableShot("home-phone-normal-dark")
        app.el("home-sum").tap()
        XCTAssertTrue(app.el("day-brief").waitForExistence(timeout: 5), "the two lines don't open the brief")
        sleep(1)
        tableShot("home-phone-brief-dark")
        app.el("home-sum").tap()
        XCTAssertTrue(app.el("day-brief").waitForNonExistence(timeout: 5), "pressed again, the brief stays")
        // Plan the week, which has no room beside the others
        app.buttons["home-more"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Plan the week"].firstMatch.waitForExistence(timeout: 5), "More has no Plan the week")
        // (beside the name in the bar: lower down the tap that closes the menu shut "Needs you", whose heading stands there now)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.1)).tap()
        XCTAssertTrue(app.buttons["Plan the week"].firstMatch.waitForNonExistence(timeout: 5))

        XCTAssertTrue(app.openNeed("confirm", until: app.el("home-radar")), "the row doesn't open its list")
        sleep(1)
        tableShot("home-phone-open-dark")
        app.slide(to: app.buttons["needs-go-confirm"].firstMatch)
        app.buttons["needs-go-confirm"].firstMatch.tap()
        XCTAssertTrue(app.el("home-radar").waitForNonExistence(timeout: 5), "Close leaves the list open")

        let due = app.el("home-coming-task")
        app.slide(to: due)
        XCTAssertTrue(due.exists, "nothing due under Coming up")
        tableShot("home-phone-coming-dark")
        due.tap()
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "a tap didn't open the task")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("home-phone-compact-dark")
        app.slide(to: app.buttons["needs-you-confirm"].firstMatch)
        tableShot("home-phone-compact-lower-dark")
    }

    func testLight() {
        open()
        tableShot("home-phone-normal-light")
        app.slide(to: app.buttons["needs-you-confirm"].firstMatch)
        tableShot("home-phone-normal-lower-light")
    }
}
