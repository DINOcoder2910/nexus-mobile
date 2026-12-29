// covers: Sources/Study/{StudyPage,StudyUnitPage,StudyUnitsList,StudyWays,StudyWeekCards,StudyParts,StudyShelf,PractiseNow}.swift, NC/{StudyUnitPlan,CardStand}.swift, UITests/Support/StudyMoves.swift
import XCTest

/// A class's Study tab as redrawn on the iPad (Dec 28 2026): the units beside the picked one's page, one card lit, and on a narrow iPad
/// the page with the units behind a button. StudyLayoutPhoneTests is its iPhone twin. Screenshots "study-layout-pad-…".
final class StudyLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestBank"] + more)
        XCTAssertTrue(app.goStraight(to: "studyPage?class=chemistry-hl", until: app.el("study-unit-page")), "Chemistry's Study didn't open")
        XCTAssertTrue(app.staticTexts["way-practise"].firstMatch.waitForExistence(timeout: 30), "the unit's page has no Practise card")
        // every tool is out in the tests; he starts with them folded
        if app.el("shelf-learn").exists { app.el("shelf-all").tap() }
        sleep(1)
    }

    /// what tells the lit card: exactly one, and it is `way`
    private func onlyLit(_ why: String) {
        let ways = ["way-learn", "way-practise", "way-remember"].map { app.staticTexts[$0].firstMatch }
        XCTAssertEqual(ways.filter { $0.exists && $0.isSelected }.count, 1, why)
    }

    func testAUnitTappedBecomesThePage() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.scrollViews["study-units-column"].firstMatch.exists, "the units don't stand beside the page")
        XCTAssertFalse(app.buttons["study-units"].firstMatch.exists, "a Units button while they stand there")
        onlyLit("the page has not exactly one main button")
        tableShot("study-layout-pad-normal-dark")
        XCTAssertTrue(app.studyTap("study-unit-R1.2"), "no R1.2 in the units")
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'R1.2, '")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "a tap didn't make R1.2 the page")
        XCTAssertTrue(app.buttons["study-unit-R1.2"].firstMatch.isSelected, "R1.2 isn't marked in the units")
        XCTAssertTrue(app.staticTexts["way-practise"].firstMatch.waitForExistence(timeout: 10))
        onlyLit("R1.2 has not exactly one main button")
        tableShot("study-layout-pad-normal-dark-picked")
    }

    func testLight() {
        open()
        tableShot("study-layout-pad-normal-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("study-layout-pad-compact-dark")
        app.terminate()
        open(["-NexusTestLayoutCompact"])
        tableShot("study-layout-pad-compact-light")
    }

    func testNarrowKeepsThePage() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        let units = app.buttons["study-units"].firstMatch
        guard units.waitForExistence(timeout: 5) else {
            XCTAssertTrue(app.scrollViews["study-units-column"].firstMatch.exists, "neither the units nor a button for them")
            return // (a big iPad held upright still has room for both)
        }
        XCTAssertFalse(app.scrollViews["study-units-column"].firstMatch.exists)
        onlyLit("the narrow page has not exactly one main button")
        tableShot("study-layout-pad-narrow-dark")
        units.tap()
        let row = app.buttons["study-unit-R1.2"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Units didn't bring them up")
        sleep(1)
        tableShot("study-layout-pad-narrow-units")
        for _ in 0..<5 where !row.isHittable { app.swipeUp(velocity: .slow) }
        row.tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'R1.2, '")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "a unit tapped in the sheet didn't become the page")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "the units stayed up")
    }
}
