// covers: Sources/Kit/{PhonePage,PhoneBar,PagePart}.swift, Sources/Notices/NoticesScreen.swift, Sources/Claude/{ClaudeDay,ClaudePlace,TokenUseView}.swift, Sources/Money/MoneyIdeasPart.swift, Sources/Study/{ExamsView,ExamsList,BankView,MistakesView}.swift, Sources/Applications/{ApplicationsView,SchoolsList,EssaysTab}.swift, Sources/Screens/{WeeklyReviewSheet,WeekSkies,WeekReviewParts,ShutdownSheet,SmartHomeView,SpeakersSection,SecondScreenView}.swift, Sources/Time/TimeOverview.swift, Sources/Habits/HabitsView.swift, NC/PhonePage.swift
import XCTest

/// The iPhone's quieter pages of Dec 30 2026: the name once in the bar, and groups that fold and stay as he left them. A dark picture
/// of each as it opens and with its first group folded, "phone-pages-b-…".
final class PagesBPhoneTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) { tableShot("phone-pages-b-" + name) }

    private func start(_ more: [String], dark: Bool = true) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + more)
    }

    private func fold(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    private func closes(_ e: XCUIElement) -> Bool {
        let shut = expectation(for: NSPredicate(format: "value == 'Closed'"), evaluatedWith: e)
        return XCTWaiter().wait(for: [shut], timeout: 5) == .completed
    }

    /// Up the page until it can be pressed.
    private func reach(_ e: XCUIElement, _ what: String) {
        var drags = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && drags < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)))
            drags += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, "no \(what)")
    }

    /// The page as it opens, then with the group folded: its heading stays and says so.
    private func look(_ name: String, folds id: String) {
        sleep(2)
        shot(name)
        let head = fold(id)
        reach(head, "\(id) on \(name)")
        XCTAssertGreaterThanOrEqual(head.frame.height, 43.5, "\(id) is lower than a finger")
        XCTAssertEqual(head.value as? String, "Open", "\(id) doesn't start open")
        head.tap()
        XCTAssertTrue(closes(head), "\(id) didn't fold")
        shot(name + "-folded")
    }

    private func high(_ e: XCUIElement, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), "no \(what)")
        let screen = app.windows.firstMatch.frame.height
        print("UISTEP \(what) starts at \(e.frame.minY) of \(screen)")
        XCTAssertLessThan(e.frame.minY, screen * 0.4, "\(what) starts too low")
    }

    func testNotifications() {
        start(["-NexusTestNotices", "many"])
        XCTAssertTrue(app.goStraight(to: "nexus://notices", until: app.navigationBars["Notifications"]), "Notifications didn't open")
        XCTAssertTrue(app.buttons["notices-tabs"].firstMatch.waitForExistence(timeout: 15), "the bar doesn't say which day")
        high(app.el("notices-needs"), "Needs you")
        look("notices", folds: "notices-needs")
    }

    func testClaude() {
        start(["-NexusTestClaudeDay"])
        app.openPlace("claude", "go-p-claude")
        let brief = app.buttons["sweep-headline"].firstMatch
        XCTAssertTrue(brief.waitForExistence(timeout: 20), "no brief")
        let was = brief.frame.height
        high(app.el("fold-needs"), "Needs you")
        brief.tap()
        sleep(1)
        XCTAssertGreaterThanOrEqual(brief.frame.height, was, "the brief didn't open")
        shot("claude-brief")
        brief.tap()
        look("claude", folds: "fold-needs")
    }

    func testMoney() {
        start(["-NexusTestMoney"])
        app.openPlace("money", "go-p-money")
        XCTAssertTrue(app.el("money-ideas").waitForExistence(timeout: 20), "no ideas")
        look("money", folds: "fold-Selling")
    }

    /// Also that a fold stays when the page is left and opened again.
    func testExams() {
        start(["-NexusTestExams", "-NexusTestExamsSat"])
        app.openPlace("exams", "go-p-exams")
        let row = app.buttons.matching(identifier: "exam-row").firstMatch
        high(row, "the first exam")
        sleep(1)
        shot("exams")
        let month = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fold-'")).firstMatch
        let id = month.identifier
        month.tap()
        XCTAssertTrue(closes(month), "the month didn't fold")
        shot("exams-folded")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openPlace("exams", "go-p-exams")
        XCTAssertTrue(fold(id).waitForExistence(timeout: 15), "the month's heading went")
        XCTAssertEqual(fold(id).value as? String, "Closed", "the month didn't stay as it was left")
    }

    func testApplications() {
        start([])
        app.openPlace("applications", "go-p-applications")
        high(app.el("apps-group-send"), "To send")
        look("applications", folds: "apps-group-send")
        app.segmentedControls["apps-tab"].buttons["Essays"].tap()
        sleep(1)
        shot("applications-essays")
    }

    func testReviewAndShutdown() {
        start(["-NexusTestEvening", "-NexusTestWeekSlips", "-NexusTestHomeNow", "21:41"])
        let into = app.buttons["shutdown-review"].firstMatch
        XCTAssertTrue(into.waitForExistence(timeout: 60), "the evening shutdown isn't open")
        look("shutdown", folds: "fold-today")
        into.tap()
        let skies = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review-sky-'"))
        XCTAssertTrue(skies.firstMatch.waitForExistence(timeout: 20), "no skies")
        XCTAssertEqual(skies.count, 7)
        XCTAssertEqual(skies.element(boundBy: 0).frame.minY, skies.element(boundBy: 6).frame.minY, accuracy: 1, "the seven skies aren't in one row")
        high(app.buttons["fold-review-slipped"].firstMatch, "What slipped")
        look("review", folds: "fold-review-slipped")
    }

    func testSmartHome() {
        start(["-NexusTestSmartHomeFull"])
        app.openPlace("smart home", "go-p-smarthome")
        XCTAssertTrue(app.el("speakers-state-c").waitForExistence(timeout: 20), "the speakers didn't come")
        look("smarthome", folds: "fold-speakers")
    }

    func testTimeAndHabits() {
        start(["-NexusTestTime", "-NexusTestHabits"])
        app.openPlace("time", "go-p-time")
        XCTAssertTrue(app.el("study-watch").waitForExistence(timeout: 20), "no watch under the dial")
        XCTAssertTrue(app.el("timer-pill").waitForNonExistence(timeout: 5), "the pill says again what the dial says")
        look("time", folds: "fold-By class")
        app.openPlace("habits", "go-p-habits")
        look("habits", folds: "fold-weeks")
    }

    func testTheRest() {
        start(["-NexusTestMessages", "-NexusTestTravel"])
        for (words, id, name) in [("second screen", "go-p-second", "Second screen"), ("travel", "go-p-travel", "Travel"), ("wallet", "go-p-wallet", "Wallet")] {
            app.openPlace(words, id)
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 15), "\(name) didn't open")
            app.nameIsWhole("phone-head-words")
            sleep(1)
            shot(words.replacingOccurrences(of: " ", with: "-"))
        }
    }

    func testBank() {
        start(["-NexusTestBank"])
        XCTAssertTrue(app.goStraight(to: "bank?class=chemistry-hl", until: app.el("bank-lede")), "the question bank didn't open")
        sleep(1)
        shot("bank")
    }

    func testInLight() {
        start(["-NexusTestNotices", "many"], dark: false)
        XCTAssertTrue(app.goStraight(to: "nexus://notices", until: app.navigationBars["Notifications"]), "Notifications didn't open")
        sleep(2)
        shot("notices-light")
    }
}
