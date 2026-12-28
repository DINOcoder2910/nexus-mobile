// covers: Sources/Study/{ExamsView,ExamsRows,ExamsList,ExamsModel,ExamPages,ExamSides,ExamSideParts,ExamPlacing,ExamRoadView}.swift, Sources/Kit/Panes.swift, NC/{ExamsPage,ExamRoad,ExamRoadPins,PanesPlan}.swift
import XCTest

/// Exams as redrawn on the iPhone (ExamsLayoutTests' twin): the lower road over the papers, one as a page, the tabs and what is under
/// ⋯. Screenshots "exams-phone-…".
final class ExamsLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "exam-row") }
    private var when: XCUIElement { app.staticTexts["exam-when"].firstMatch }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestExams", "-NexusTestExamsSat", "-NexusTestLongToast"] + more)
        app.openPlace("exams", "go-p-exams")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20), "Exams has no papers")
        sleep(2)
    }

    func testListPageAndTabs() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("road-count").label.contains("40 days to"), "the count: \(app.el("road-count").label)")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "road-exam").count, 1)
        XCTAssertGreaterThanOrEqual(rows.firstMatch.frame.height, 43.5, "a row is lower than a finger")
        tableShot("exams-phone-normal-dark")
        rows.firstMatch.tap()
        XCTAssertTrue(when.waitForExistence(timeout: 8), "a tap didn't open its page")
        sleep(1)
        tableShot("exams-phone-picked-dark")
        // what its page opens stands on top of it, and Back comes back to it
        app.buttons["exam-practise"].firstMatch.tap()
        XCTAssertTrue(when.waitForNonExistence(timeout: 8), "Practise now opened nothing")
        back()
        XCTAssertTrue(when.waitForExistence(timeout: 8), "Back from Study didn't come to the paper")
        back()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), "Back didn't show the list")
        app.segmentedControls["exams-tabs"].buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sat'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["exam-sat-row"].firstMatch.waitForExistence(timeout: 8), "Sat has no paper")
        tableShot("exams-phone-sat")
        app.buttons["exams-more"].firstMatch.tap()
        XCTAssertTrue(app.buttons["exams-mistakes"].firstMatch.waitForExistence(timeout: 5), "Mistakes isn't under ⋯")
        tableShot("exams-phone-more")
    }

    func testPlacingFromAPaper() {
        open(["-NexusTestDark"])
        rows.firstMatch.tap()
        XCTAssertTrue(when.waitForExistence(timeout: 8))
        app.buttons["exam-more"].firstMatch.tap()
        app.pickInMenu("exam-move")
        XCTAssertTrue(app.el("road-calendar").waitForExistence(timeout: 8), "Move it didn't bring the calendar")
        sleep(1)
        tableShot("exams-phone-placing-dark")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("exams-phone-compact-dark")
    }

    func testLight() {
        open()
        tableShot("exams-phone-normal-light")
        rows.firstMatch.tap()
        XCTAssertTrue(when.waitForExistence(timeout: 8))
        sleep(1)
        tableShot("exams-phone-picked-light")
    }
}
