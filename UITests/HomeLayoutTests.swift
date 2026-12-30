// covers: Sources/Screens/{HomeView,HomeSky,HomeNeedsYou,HomeComingUp}.swift, Sources/Claude/DayBriefCard.swift, NC/{HomeSky,HomeNeeds,HomeComing,PanesPlan}.swift
import XCTest

/// Home as redrawn on the iPad (Dec 28 2026): the sky edge to edge, the day brief its two lines open, a row of Needs you opened in
/// place, a thing of Coming up, both spacings, light, and upright. HomeLayoutPhoneTests is its iPhone twin. Screenshots "home-pad-…".
final class HomeLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(HomeLayout.arguments + more)
        let row = app.el("sidebar-Home")
        XCTAssertTrue(row.waitForExistence(timeout: 40), "no Home in the sidebar")
        row.tap()
        XCTAssertTrue(app.el("home-sky").waitForExistence(timeout: 15), "Home has no sky")
        XCTAssertTrue(app.buttons["needs-you-confirm"].firstMatch.waitForExistence(timeout: 20), "Needs you has no To confirm row")
        sleep(2)
    }

    func testBriefRowAndComingUp() {
        open(["-NexusTestDark"])
        tableShot("home-pad-normal-dark")
        // edge to edge, and the two halves side by side
        let sky = app.el("home-sky").frame, window = app.windows.firstMatch.frame
        XCTAssertEqual(sky.maxX, window.maxX, accuracy: 2, "the sky doesn't reach the page's side")
        XCTAssertGreaterThan(app.el("home-coming").frame.minX, app.el("needs-you").frame.midX, "Coming up isn't beside Needs you")

        app.el("home-sum").tap()
        XCTAssertTrue(app.el("day-brief").waitForExistence(timeout: 5), "the two lines don't open the brief")
        sleep(1)
        tableShot("home-pad-brief-dark")
        app.el("home-sum").tap()
        XCTAssertTrue(app.el("day-brief").waitForNonExistence(timeout: 5), "pressed again, the brief stays")

        XCTAssertFalse(app.el("home-radar").exists, "To confirm is open before it is pressed")
        XCTAssertTrue(app.openNeed("confirm", until: app.el("home-radar")), "the row doesn't open its list")
        XCTAssertEqual(app.buttons["needs-go-confirm"].firstMatch.label, "Close")
        sleep(1)
        tableShot("home-pad-open-dark")
        // one at a time
        XCTAssertTrue(app.openNeed("inbox", until: app.el("home-inbox")), "the Inbox's row doesn't open it")
        XCTAssertTrue(app.el("home-radar").waitForNonExistence(timeout: 5), "two rows are open")
        XCTAssertTrue(app.el("home-add").exists, "no Add a task in the opened Inbox")

        let due = app.el("home-coming-task")
        XCTAssertTrue(due.waitForExistence(timeout: 5), "nothing due under Coming up")
        app.slide(to: due)
        due.tap()
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "a tap didn't open the task")
    }

    func testADayOpensTheCalendar() {
        open()
        tableShot("home-pad-normal-light")
        let day = app.el("home-coming-name")
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Coming up has no days")
        app.slide(to: day)
        day.tap()
        XCTAssertTrue(app.el("calendar-view").waitForExistence(timeout: 10), "a day didn't open the Calendar")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("home-pad-compact-dark")
    }

    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        tableShot("home-pad-upright-dark")
        XCTAssertGreaterThan(app.el("home-coming").frame.minY, app.el("needs-you").frame.minY, "Coming up isn't under Needs you")
        app.slide(to: app.el("home-coming-name"))
        tableShot("home-pad-upright-lower-dark")
    }
}

/// A made-up day with something in every part of Home: a morning, lessons, things to confirm, what changed.
enum HomeLayout {
    static var arguments: [String] {
        ["-NexusTestFresh", UUID().uuidString, "-NexusTestHomeDay", "-NexusTestHomeNow", "10:15", "-NexusTestSchoolWeek", "-NexusTestRadar", "-NexusTestAway"]
    }
}
