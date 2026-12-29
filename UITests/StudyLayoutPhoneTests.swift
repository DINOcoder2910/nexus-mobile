// covers: Sources/Study/{StudyPage,StudyUnitPage,StudyUnitsList,StudyWays,StudyWeekCards,StudyParts,StudyShelf,PractiseNow}.swift, NC/{StudyUnitPlan,CardStand}.swift, UITests/Support/StudyMoves.swift
import XCTest

/// A class's Study tab as redrawn on the iPhone (StudyLayoutTests' twin): a list that opens with the unit he is on, and each unit as a
/// page. Screenshots "study-layout-phone-…".
final class StudyLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestBank"] + more)
        XCTAssertTrue(app.goStraight(to: "studyPage?class=chemistry-hl", until: app.el("study-list")), "Chemistry's Study didn't open")
        XCTAssertTrue(app.buttons["study-now"].firstMatch.waitForExistence(timeout: 10), "the list doesn't open with the unit he is on")
        sleep(2)
    }

    func testTheListThenAUnit() {
        open(["-NexusTestDark"])
        tableShot("study-layout-phone-normal-dark")
        XCTAssertTrue(app.studyTap("study-unit-R1.2"), "no R1.2 in the list")
        XCTAssertTrue(app.navigationBars["R1.2"].firstMatch.waitForExistence(timeout: 10), "R1.2 didn't open as a page")
        XCTAssertTrue(app.staticTexts["way-practise"].firstMatch.waitForExistence(timeout: 20), "R1.2's page has no Practise card")
        sleep(1)
        let lit = ["way-learn", "way-practise", "way-remember"].map { app.staticTexts[$0].firstMatch }.filter { $0.exists && $0.isSelected }
        XCTAssertEqual(lit.count, 1, "R1.2 has not exactly one main button")
        tableShot("study-layout-phone-normal-dark-unit")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("study-list").waitForExistence(timeout: 8), "Back isn't the list")
    }

    func testLight() {
        open()
        tableShot("study-layout-phone-normal-light")
        app.buttons["study-now"].firstMatch.tap()
        XCTAssertTrue(app.el("unit-title").waitForExistence(timeout: 10), "the unit he is on didn't open")
        sleep(2)
        tableShot("study-layout-phone-normal-light-unit")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("study-layout-phone-compact-dark")
        app.terminate()
        open(["-NexusTestLayoutCompact"])
        tableShot("study-layout-phone-compact-light")
    }
}
