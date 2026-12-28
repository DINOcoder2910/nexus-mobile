// covers: Sources/Study/{BankView,BankSide,BankQuestions,BankPapersTable,BankPaperSide,BankPaperDoes,BankViewsMenu,BankTabs}.swift, Sources/Kit/Panes.swift, NC/{BankPapers,PanesPlan}.swift, Sources/Common/TestHooks+BankMany.swift, UITests/Support/BankMoves.swift
import XCTest

/// The Question bank as redrawn on the iPhone (BankLayoutTests' twin): the papers, one as a page and Back, the questions, and the filters
/// as a sheet. Screenshots "bank-phone-…".
final class BankLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    func testAPaperAsAPageAndBack() {
        app.openDemoBank("papers", ["-NexusTestDark"])
        XCTAssertTrue(app.buttons["bank-paper-title"].firstMatch.waitForExistence(timeout: 15), "no papers")
        sleep(1)
        tableShot("bank-phone-papers-dark")
        app.pickPaper("Redox titration")
        XCTAssertTrue(app.buttons["bank-paper-practise"].firstMatch.waitForExistence(timeout: 10), "a tap didn't open the paper's page")
        sleep(2)
        tableShot("bank-phone-paper-dark")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["bank-papers-filters"].firstMatch.waitForExistence(timeout: 8), "Back didn't show the list")
        XCTAssertTrue(app.buttons["bank-paper-title"].firstMatch.exists, "Back showed no papers")
    }

    func testQuestionsAndFilters() {
        app.openDemoBank("questions", ["-NexusTestDark"])
        let count = app.staticTexts["bank-count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 15), "nothing says how many questions there are")
        let all = count.label
        XCTAssertTrue(app.buttons["bank-practise-these"].firstMatch.isHittable, "no Practise these beside the count")
        sleep(3)
        tableShot("bank-phone-questions-dark")
        app.openBankFilters()
        tableShot("bank-phone-filters-dark")
        app.openBankFold("q-unit")
        app.reachInFilters("bank-f-unit-R3", press: true)
        app.closeBankFilters()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'bank-count' AND label != %@", all)).firstMatch.waitForExistence(timeout: 10), "R3 left all \(all)")
        XCTAssertTrue(app.buttons["bank-filters"].firstMatch.label.contains("1 on"), "Filters doesn't say one is on")
    }
}
