// covers: Sources/Study/{BankView,BankSide,BankQuestions,BankPapersTable,BankPaperSide,BankPaperDoes,BankViewsMenu,BankTabs,BankPractise,MistakesView}.swift, Sources/Study/Maths/MathsPrepHome.swift, Sources/Kit/Panes.swift, NC/{BankPapers,PanesPlan}.swift, Sources/Common/TestHooks+BankMany.swift, UITests/Support/BankMoves.swift
import XCTest

/// The Question bank as redrawn on the iPad (Dec 28 2026): its tabs and filters down the left, the list, the paper he picked beside it,
/// and one paper's own page. On fifteen made-up papers (-NexusTestBankMany). BankLayoutPhoneTests is its iPhone twin. Screenshots
/// "bank-pad-…".
final class BankLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ tab: String, _ more: [String] = ["-NexusTestDark"]) {
        app.openDemoBank(tab, more)
    }
    /// the paper beside the list, by its name
    private func beside(_ name: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'detail-title' AND label BEGINSWITH %@", name)).firstMatch.waitForExistence(timeout: 8)
    }

    func testAPaperBesideTheList() {
        open("papers")
        // with nothing picked the first paper stands there
        XCTAssertTrue(app.el("detail-title").waitForExistence(timeout: 10), "no paper beside the list")
        sleep(2)
        // all five tabs keep their whole words beside a paper (they said "Prac…", "Que…", "Pap…": the longest needs about 90 pt)
        XCTAssertGreaterThan(app.el("bank-tab-mistakes").frame.width, 84, "the tabs are cut short beside a paper")
        tableShot("bank-pad-papers-normal-dark")
        app.pickPaper("Mock 1 Paper 1A")
        XCTAssertTrue(beside("Mock 1 Paper 1A"), "a tap didn't bring the paper beside the list")
        let page = app.staticTexts["bank-paper-page-n"].firstMatch
        let next = app.buttons["bank-paper-page-next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 15), "its pages can't be turned")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Page 1 of'")).firstMatch.waitForExistence(timeout: 5), "it doesn't open at page 1: \(page.exists ? page.label : "no words")")
        next.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Page 2 of'")).firstMatch.waitForExistence(timeout: 5), "the page didn't turn")
        sleep(1)
        tableShot("bank-pad-papers-picked-dark")
        // its questions stand under the page, below the edge on an 11-inch iPad, and the lazy grid builds none there
        let square = app.el("bank-paper-square-1"), win = app.windows.firstMatch
        let x: CGFloat = app.el("detail-title").frame.midX - win.frame.minX
        let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.6)).withOffset(CGVector(dx: x, dy: 0))
        let to = win.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.35)).withOffset(CGVector(dx: x, dy: 0))
        for _ in 0..<4 where !(square.waitForExistence(timeout: 2) && square.isHittable) {
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(square.exists && square.isHittable, "its questions aren't there as squares")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("detail-title").waitForNonExistence(timeout: 8), "Close left the paper there")
    }

    func testPractiseWhatIsLeft() {
        open("papers")
        app.pickPaper("Rates and graphs")
        XCTAssertTrue(beside("Rates and graphs"))
        let practise = app.buttons["bank-paper-practise"].firstMatch
        XCTAssertTrue(practise.waitForExistence(timeout: 8) && practise.label.contains("2"), "two of its four are left: \(practise.exists ? practise.label : "no button")")
        practise.tap()
        XCTAssertTrue(app.el("detail-title").waitForNonExistence(timeout: 20), "no set opened")
        sleep(1)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(beside("Rates and graphs"), "Back didn't bring the bank back at the paper")
    }

    func testPapersCompactAndLight() {
        open("papers", ["-NexusTestDark", "-NexusTestLayoutCompact"])
        XCTAssertTrue(app.el("detail-title").waitForExistence(timeout: 10), "no paper beside the list")
        sleep(2)
        tableShot("bank-pad-papers-compact-dark")
        app.terminate()
        open("papers", [])
        XCTAssertTrue(app.el("detail-title").waitForExistence(timeout: 10), "no paper beside the list")
        sleep(2)
        tableShot("bank-pad-papers-normal-light")
    }

    /// Upright the paper comes over the list, and the filters under a button.
    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        open("papers")
        tableShot("bank-pad-papers-portrait-dark")
        app.pickPaper("Buffers and pH")
        XCTAssertTrue(beside("Buffers and pH"), "a tap didn't bring the paper over the list")
        sleep(2)
        tableShot("bank-pad-papers-portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("detail-title").waitForNonExistence(timeout: 8), "Close left the paper there")
        app.el("bank-tab-questions").tap()
        XCTAssertTrue(app.buttons["bank-filters"].firstMatch.waitForExistence(timeout: 8), "upright there is no Filters in the bar")
        app.openBankFilters()
        tableShot("bank-pad-filters-sheet-dark")
        app.closeBankFilters()
    }

    func testQuestionsAndAUnit() {
        open("questions")
        let count = app.staticTexts["bank-count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 15), "nothing says how many questions there are")
        let all = count.label
        sleep(3)
        tableShot("bank-pad-questions-normal-dark")
        app.openBankFilters()
        app.openBankFold("q-unit")
        app.reachInFilters("bank-f-unit-R3", press: true)
        XCTAssertTrue(app.bankFold("q-unit").contains("R3"), "Unit doesn't say R3: \(app.bankFold("q-unit"))")
        app.closeBankFilters()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'bank-count' AND label != %@", all)).firstMatch.waitForExistence(timeout: 10), "R3 left all \(all)")
        XCTAssertNotEqual(count.label, "0 questions", "R3 left none")
        sleep(1)
        tableShot("bank-pad-questions-unit-dark")
        app.openBankView()
        tableShot("bank-pad-questions-view-dark")
        app.collectionViews.buttons["Table"].firstMatch.tap()
        XCTAssertTrue(app.buttons["table-open"].firstMatch.waitForExistence(timeout: 8), "the table didn't come")
        sleep(1)
        tableShot("bank-pad-questions-table-dark")
        app.bankAsCards() // (the look is remembered)
    }

    func testQuestionsCompact() {
        open("questions", ["-NexusTestDark", "-NexusTestLayoutCompact"])
        XCTAssertTrue(app.staticTexts["bank-count"].firstMatch.waitForExistence(timeout: 15))
        sleep(3)
        tableShot("bank-pad-questions-compact-dark")
    }

    func testOnePapersPage() {
        open("papers")
        app.pickPaper("Redox titration")
        XCTAssertTrue(beside("Redox titration"))
        app.buttons["bank-paper-menu"].firstMatch.tap()
        app.pickInMenu("bank-paper-questions")
        XCTAssertTrue(app.navigationBars["Redox titration problems"].waitForExistence(timeout: 10), "the bar doesn't say which paper it is")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'bank-count' AND label == '5 questions'")).firstMatch.waitForExistence(timeout: 10), "it doesn't say its five questions")
        XCTAssertFalse(app.el("bank-tab-papers").exists, "the tabs stand on one paper's page")
        XCTAssertTrue(app.buttons["bank-paper-open"].firstMatch.exists && app.buttons["bank-practise-these"].firstMatch.exists, "no Open or Practise in the bar")
        sleep(3)
        tableShot("bank-pad-one-paper-dark")
    }

    func testPractiseTestsMistakes() {
        open("practise")
        XCTAssertTrue(app.el("practise-start").waitForExistence(timeout: 20), "Practise didn't open")
        sleep(1)
        tableShot("bank-pad-practise-dark")
        app.el("bank-tab-tests").tap()
        XCTAssertTrue(app.buttons["mp-make"].firstMatch.waitForExistence(timeout: 15), "Tests has no Make a test in the bar")
        sleep(1)
        tableShot("bank-pad-tests-dark")
        app.el("bank-tab-mistakes").tap()
        XCTAssertTrue(app.el("mistakes-lede").waitForExistence(timeout: 15), "Mistakes is empty")
        XCTAssertTrue(app.buttons["mistakes-practise"].firstMatch.waitForExistence(timeout: 8), "Mistakes has no Practise them in the bar")
        sleep(1)
        tableShot("bank-pad-mistakes-dark")
    }
}

extension XCUIApplication {
    /// Chemistry's bank with fifteen made-up papers, at one of its tabs.
    func openDemoBank(_ tab: String, _ more: [String]) {
        launchEnvironment["NEXUS_TEST_FILES"] = Bundle(for: BankLayoutTests.self).resourceURL?.appendingPathComponent("BankDemo").path
        launchForTables(["-NexusTestBankDemo", "-NexusTestBankMany"] + more)
        XCTAssertTrue(goStraight(to: "bank?class=chemistry-hl", until: el("bank-lede")), "the question bank didn't open")
        let t = el("bank-tab-" + tab)
        XCTAssertTrue(t.waitForExistence(timeout: 15), "the bank has no \(tab) tab")
        t.tap()
        sleep(1)
    }
}
