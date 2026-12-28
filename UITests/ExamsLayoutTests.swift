// covers: Sources/Study/{ExamsView,ExamsRows,ExamsList,ExamsModel,ExamPages,ExamSides,ExamSideParts,ExamPlacing,ExamRoadView}.swift, Sources/Kit/Panes.swift, NC/{ExamsPage,ExamRoad,ExamRoadPins,PanesPlan}.swift
import XCTest

/// Exams as redrawn on the iPad (Dec 28 2026): the road over both columns, the papers by month, the one he picked beside them, the
/// tabs, and the calendar in the side. Placing itself is ExamRoadTests; ExamsLayoutPhoneTests is the iPhone twin. Screenshots
/// "exams-pad-…".
final class ExamsLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "exam-row") }
    private var when: XCUIElement { app.staticTexts["exam-when"].firstMatch }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestExams", "-NexusTestExamsSat", "-NexusTestLongToast"] + more)
        XCTAssertTrue(app.goStraight(to: "exams", until: rows.firstMatch), "Exams has no papers")
        sleep(2)
    }

    /// a tab, in the bar or in the one menu a narrow bar has
    private func tab(_ words: String) {
        let there = app.segmentedControls["exams-tabs"].firstMatch
        if there.exists {
            there.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch.tap()
        } else {
            app.buttons["exams-tabs"].firstMatch.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch.tap()
        }
    }

    func testPickAndClose() {
        open(["-NexusTestDark"])
        let count = app.el("road-count")
        XCTAssertTrue(count.label.contains("40 days to your next paper"), "the count: \(count.label)")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "road-exam").count, 1, "each exam has a light")
        // the next paper stands at the side by itself
        XCTAssertTrue(when.waitForExistence(timeout: 8) && when.label.hasSuffix("in 40 days"), "the next paper isn't beside the list")
        XCTAssertTrue(rows.element(boundBy: 0).isSelected, "its row isn't marked")
        tableShot("exams-pad-normal-dark")
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'exam-when' AND label ENDSWITH 'in 42 days'")).firstMatch.waitForExistence(timeout: 8), "a tap didn't pick it")
        XCTAssertTrue(app.buttons["exam-practise"].firstMatch.exists)
        XCTAssertTrue(app.buttons["final-plan"].firstMatch.waitForExistence(timeout: 15), "no Plan revision")
        tableShot("exams-pad-normal-dark-picked")
        // a light picks its paper
        app.buttons.matching(identifier: "road-exam").element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'exam-when' AND label ENDSWITH 'in 40 days'")).firstMatch.waitForExistence(timeout: 8), "a light didn't pick its paper")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(when.waitForNonExistence(timeout: 8), "Close left it")
        tableShot("exams-pad-closed")
    }

    func testTheDayIsChangedAndTakenAway() {
        open()
        let n = rows.count
        rows.element(boundBy: 0).tap()
        let room = app.textFields["exam-room"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 8), "the side has no room to type")
        for _ in 0..<5 where !room.isHittable { app.staticTexts["exam-ready"].firstMatch.swipeUp(velocity: .slow) }
        room.tap()
        room.typeText("Hall B\n")
        sleep(2)
        XCTAssertEqual(room.value as? String, "Hall B", "the room didn't stay")
        tableShot("exams-pad-normal-light-day")
        app.buttons["exam-more"].firstMatch.tap()
        app.pickInMenu("exam-clear")
        let undo = app.buttons["exam-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "no Undo after Take away")
        expectation(for: NSPredicate(format: "count == \(n - 1)"), evaluatedWith: rows)
        waitForExpectations(timeout: 10)
        undo.tap()
        expectation(for: NSPredicate(format: "count == \(n)"), evaluatedWith: rows)
        waitForExpectations(timeout: 15)
    }

    func testTabsAndPlacing() {
        open(["-NexusTestDark"])
        tab("Sat")
        XCTAssertTrue(app.buttons["exam-sat-row"].firstMatch.waitForExistence(timeout: 8), "Sat has no paper")
        XCTAssertTrue(app.el("exam-summary").exists)
        XCTAssertEqual(app.textFields["exam-score"].firstMatch.value as? String, "61/90", "its side has no score")
        tableShot("exams-pad-sat")
        // a core that sends class tests has their tab
        let tests = app.segmentedControls["exams-tabs"].buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tests'")).firstMatch
        if tests.exists {
            tests.tap()
            XCTAssertTrue(app.el("test-row").waitForExistence(timeout: 5) || app.staticTexts["No class tests coming"].firstMatch.exists, "Tests is empty and doesn't say so")
            tableShot("exams-pad-tests")
        }
        app.buttons["exams-place"].firstMatch.tap()
        XCTAssertTrue(app.el("road-calendar").waitForExistence(timeout: 8), "Place an exam didn't bring the calendar")
        XCTAssertTrue(app.buttons["exam-row"].firstMatch.exists, "the papers aren't beside the calendar")
        sleep(1)
        tableShot("exams-pad-placing-dark")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        rows.element(boundBy: 1).tap()
        sleep(1)
        tableShot("exams-pad-compact-dark-picked")
    }

    func testLight() {
        open()
        rows.element(boundBy: 1).tap()
        sleep(1)
        tableShot("exams-pad-normal-light-picked")
        app.buttons["exams-place"].firstMatch.tap()
        XCTAssertTrue(app.el("road-calendar").waitForExistence(timeout: 8))
        sleep(1)
        tableShot("exams-pad-placing-light")
    }

    func testUprightItComesOverTheList() {
        open(["-NexusTestDark"])
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        tableShot("exams-pad-portrait-dark")
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(when.waitForExistence(timeout: 8), "upright, a tap didn't pick it")
        sleep(1)
        tableShot("exams-pad-portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(when.waitForNonExistence(timeout: 8))
        XCTAssertTrue(rows.firstMatch.isHittable, "the list didn't come back")
    }
}
