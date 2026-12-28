// covers: Sources/Applications/{ApplicationsView,SeasonView,SeasonDayDetail,SchoolsList,SchoolSide,EssaysTab,EssayLine,WriteOrder,ResearchView,UniRecord}.swift, Sources/Kit/Panes.swift, NC/{Season,SeasonFit,SchoolGroups,PanesPlan}.swift
import XCTest

/// Applications as redrawn on the iPhone (ApplicationsLayoutTests' twin): the season sliding over the list, a school and a day as pages,
/// the write order as a sheet. Screenshots "apps-phone-…".
final class ApplicationsLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestSeason"] + more)
        app.openPlace("applications", "go-p-applications")
        XCTAssertTrue(app.el("apps-season").waitForExistence(timeout: 15), "the season isn't over the schools")
        sleep(1)
    }

    func testTheListStartsOnTheFirstScreen() {
        open(["-NexusTestDark"])
        let first = app.el("apps-group-send")
        XCTAssertTrue(first.exists, "nothing says what is to send")
        XCTAssertLessThan(first.frame.maxY, app.frame.height * 0.6, "the season pushes the list down")
        // today is where the line starts
        XCTAssertTrue(app.el("season-today").isHittable, "today isn't in sight on the line")
        tableShot("apps-phone-normal-dark")
        app.pickSchool("brindle")
        XCTAssertTrue(app.el("side-left").waitForExistence(timeout: 8), "nothing says what is left")
        sleep(1)
        tableShot("apps-phone-picked-dark")
        // its whole page opens over it, and Back comes back to it
        app.buttons["side-open"].firstMatch.tap()
        XCTAssertTrue(app.el("school-hero").waitForExistence(timeout: 10), "Open didn't open its page")
        sleep(1)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("side-stands").waitForExistence(timeout: 8), "Back didn't show the school")
        sleep(1)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("apps-row-brindle").waitForExistence(timeout: 8), "Back didn't show the list")
    }

    func testADayOfTheSeason() {
        open()
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'season-day-'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "no deadline on the line")
        day.tap()
        XCTAssertTrue(app.el("season-gate").waitForExistence(timeout: 8), "a day doesn't show its work")
        sleep(1)
        tableShot("apps-phone-day-light")
    }

    func testEssays() {
        open(["-NexusTestDark"])
        app.appsTab("Essays")
        let order = app.buttons["apps-order-open"].firstMatch
        XCTAssertTrue(order.waitForExistence(timeout: 8), "no Write order line")
        tableShot("apps-phone-essays-dark")
        order.tap()
        XCTAssertTrue(app.buttons["apps-accept"].firstMatch.waitForExistence(timeout: 8), "the write order didn't open")
        sleep(1)
        tableShot("apps-phone-order-dark")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("apps-phone-compact-dark")
    }

    func testLight() {
        open()
        tableShot("apps-phone-normal-light")
        app.pickSchool("ashcombe")
        sleep(1)
        tableShot("apps-phone-picked-light")
    }
}
