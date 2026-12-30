// covers: @today, Sources/Screens/{TodayView,TodayParts,TodayAlso,TodayDay,NowBandView,AlsoUpNext}.swift, Sources/Common/{TaskRow,TaskOpen}.swift, Sources/Kit/Panes.swift, NC/{TodayAlso,PanesPlan}.swift
import XCTest

/// Today as redrawn on the iPhone (TodayLayoutTests' twin): the list under the class's card, the time and the place under a row's words,
/// and The day behind its button. Screenshots "today-phone-…".
final class TodayLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-taskOpen", "side", "-NexusTestSchoolDay", "-NexusTestClassEnded", "-NexusTestAlsoUpNext"] + more)
        XCTAssertTrue(app.goStraight(to: "today", until: app.el("today-date")), "Today didn't open")
        XCTAssertTrue(app.el("today-list").waitForExistence(timeout: 15), "no list")
        _ = app.el("fold-also").waitForExistence(timeout: 15)
        sleep(1)
    }

    func testListDayAndTask() {
        open(["-NexusTestDark"])
        for id in ["today-day", "today-more"] {
            XCTAssertTrue(app.el(id).isHittable, "the bar has no \(id)")
            XCTAssertGreaterThanOrEqual(app.el(id).frame.height, 33, "\(id) is too low to press")
        }
        // one green +, the floating one
        XCTAssertTrue(app.buttons["phone-add"].firstMatch.isHittable, "no way to add a task")
        XCTAssertFalse(app.el("today-add").exists, "a second + in the bar")
        XCTAssertFalse(app.el("today-side").exists, "the iPhone has a side column")
        tableShot("today-phone-normal-dark")
        openTheDay(in: app)
        sleep(1)
        tableShot("today-phone-day-dark")
        closeTheDay(in: app)
        let words = app.staticTexts["Redox worksheet"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8) && slideToday(to: words, in: app), "the Redox worksheet isn't on today")
        tableShot("today-phone-list-dark")
        words.tap()
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "the task didn't open")
    }

    func testAlsoToday() {
        open(["-NexusTestDark"])
        openAlso("learn", in: app)
        XCTAssertTrue(app.el("next-up-learn").waitForExistence(timeout: 5), "no lesson to carry on")
        tableShot("today-phone-also-dark")
    }

    func testLight() {
        open()
        tableShot("today-phone-normal-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("today-phone-compact-dark")
    }
}
