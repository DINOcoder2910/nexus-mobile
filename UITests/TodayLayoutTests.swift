// covers: @today, Sources/Screens/{TodayView,TodayParts,TodayAlso,TodayDay,NowBandView,AlsoUpNext}.swift, Sources/Common/{TaskRow,TaskOpen}.swift, Sources/Kit/Panes.swift, NC/{TodayAlso,PanesPlan}.swift
import XCTest

/// Today as redrawn on the iPad (Dec 28 2026): the bar with its key dates, calm rows by time, Slipped, Also today, the day at the side,
/// and the opened task in its place. On sample data. TodayLayoutPhoneTests is its iPhone twin. Screenshots "today-pad-…".
final class TodayLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-taskOpen", "side", "-NexusTestSchoolDay", "-NexusTestClassEnded", "-NexusTestAlsoUpNext"] + more)
        XCTAssertTrue(app.goStraight(to: "today", until: app.el("today-bar")), "Today didn't open")
        XCTAssertTrue(app.el("today-list").waitForExistence(timeout: 15), "no list")
        _ = app.el("also-today").waitForExistence(timeout: 15)
        sleep(1)
    }
    private func pick() {
        let words = app.staticTexts["Redox worksheet"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8) && slideToday(to: words, in: app), "the Redox worksheet isn't on today")
        words.tap()
        XCTAssertTrue(app.el("task-side").waitForExistence(timeout: 8), "a tap didn't open it at the side")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "task-side").count, 1, "it is beside the page as well")
    }

    func testMainAndPicked() {
        open(["-NexusTestDark"])
        for id in ["today-date", "today-keys", "plan-with-claude", "today-add", "today-more", "today-add-task"] { XCTAssertTrue(app.el(id).exists, "Today has no \(id)") }
        XCTAssertTrue(app.el("today-side").exists && app.el("day-card").exists, "the day isn't at the side")
        XCTAssertFalse(app.el("today-day").exists, "the bar offers a day that is there already")
        XCTAssertLessThanOrEqual(app.el("today-list").frame.maxX, app.el("today-side").frame.minX + 1, "the list runs under the day")
        tableShot("today-pad-normal-dark")
        pick()
        XCTAssertTrue(app.el("today-side").waitForNonExistence(timeout: 5), "the day is still there with the task")
        tableShot("today-pad-normal-dark-picked")
        closePanel(in: app)
        XCTAssertTrue(app.el("today-side").waitForExistence(timeout: 8), "closing the task didn't bring the day back")
    }

    func testAlsoToday() {
        open(["-NexusTestDark"])
        openAlso("learn", in: app)
        XCTAssertTrue(app.el("next-up-learn").waitForExistence(timeout: 5), "no lesson to carry on")
        tableShot("today-pad-also-dark")
        // one list at a time, and a second press folds it
        let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'also-' AND NOT identifier IN {'also-learn', 'also-today', 'also-open'}")).firstMatch
        if other.exists {
            other.tap()
            XCTAssertTrue(app.el("next-up-learn").waitForNonExistence(timeout: 5), "two lists are open")
            other.tap()
        } else {
            app.buttons["also-learn"].firstMatch.tap()
        }
        XCTAssertTrue(app.el("also-open").waitForNonExistence(timeout: 5), "a second press didn't fold it")
    }

    func testLight() {
        open()
        tableShot("today-pad-normal-light")
        pick()
        tableShot("today-pad-normal-light-picked")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("today-pad-compact-dark")
    }

    /// Accept gives a suggested time; the day says one less.
    func testAccept() throws {
        open(["-NexusTestDark"])
        let ask = app.descendants(matching: .any).matching(identifier: "day-accept")
        let n = ask.count
        try XCTSkipIf(n == 0, "nothing is suggested at this hour")
        // (the next one that fits is suggested in its place, so how many there are says nothing)
        let title = app.descendants(matching: .any).matching(identifier: "day-sugg").firstMatch.staticTexts.element(boundBy: 0).label
        XCTAssertNotEqual(title, "Accept")
        XCTAssertFalse(title.isEmpty, "the suggestion has no name")
        let taken = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'day-task' AND label BEGINSWITH %@", title)).firstMatch
        XCTAssertFalse(taken.exists, "“\(title)” has a time before Accept")
        ask.firstMatch.tap()
        XCTAssertTrue(taken.waitForExistence(timeout: 10), "Accept didn't give “\(title)” its time")
    }

    func testNarrow() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        // (with the sidebar put away a 13-inch one still has the columns)
        tableShot("today-pad-portrait-dark")
        guard app.buttons["today-day"].firstMatch.exists else { XCTAssertTrue(app.el("today-side").exists, "neither the day nor its button"); return }
        openTheDay(in: app)
        sleep(1)
        tableShot("today-pad-portrait-dark-day")
        closeTheDay(in: app)
        XCTAssertTrue(app.el("today-side").waitForNonExistence(timeout: 5), "Done didn't put the day away")
        pick()
        tableShot("today-pad-portrait-dark-picked")
    }
}
