// covers: Sources/Screens/{TasksView,TaskDays,TaskViewsMenu}.swift, Sources/Common/{TaskRow,TaskOpen}.swift, Sources/Kit/Panes.swift, NC/{TaskFact,PanesPlan}.swift
import XCTest

/// Tasks as redrawn on the iPhone (TasksLayoutTests' twin): the bar over the tabs, the one fact under the words, and a task opened over
/// the page as before. Screenshots "tasks-phone-…".
final class TasksLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-taskOpen", "side", "-tasksView", "list", "-tasksGroup", "when"] + more)
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-bar")), "Tasks didn't open")
        XCTAssertTrue(app.el("task-row").waitForExistence(timeout: 15), "no rows")
        sleep(1)
    }

    func testListAndTask() {
        open(["-NexusTestDark"])
        for id in ["lens-All", "tasks-find-open", "tasks-filter", "tasks-more"] {
            XCTAssertTrue(app.el(id).isHittable, "the bar has no \(id)")
            XCTAssertGreaterThanOrEqual(app.el(id).frame.height, 33, "\(id) is too low to press")
        }
        // one green +, the floating one
        XCTAssertTrue(app.buttons["phone-add"].firstMatch.isHittable && app.el("tasks-add").exists, "no way to add a task")
        XCTAssertFalse(app.el("new-task").exists, "a second + in the bar")
        tableShot("tasks-phone-normal-dark")
        let words = app.staticTexts["Redox worksheet"].firstMatch
        for _ in 0..<8 where !(words.waitForExistence(timeout: 2) && words.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(words.isHittable, "the Redox worksheet isn't in the list")
        words.tap()
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "the task didn't open")
        XCTAssertFalse(app.el("task-side").exists, "the iPhone has a side column")
        sleep(1)
        tableShot("tasks-phone-task-dark")
    }

    /// The one fact under a task's words: the sample's sheet has a deadline in two days (the Redox worksheet has only its day, which the
    /// heading says).
    func testTheFact() {
        open(["-NexusTestDark"])
        // (a key date's words start with its star)
        let sheet = app.descendants(matching: .any).matching(identifier: "task-row")
            .containing(NSPredicate(format: "label ENDSWITH 'Physics HW sheet'")).firstMatch
        for _ in 0..<8 where !(sheet.waitForExistence(timeout: 2) && sheet.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(sheet.exists, "the Physics HW sheet isn't in the list")
        let fact = sheet.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'due '")).firstMatch
        XCTAssertTrue(fact.exists, "nothing says the Physics HW sheet is due")
        tableShot("tasks-phone-fact-dark")
    }

    func testViewSheet() {
        open(["-NexusTestDark"])
        app.el("tasks-filter").tap()
        XCTAssertTrue(app.buttons["view-table"].firstMatch.waitForExistence(timeout: 5), "View didn't open")
        sleep(1)
        tableShot("tasks-phone-view")
    }

    func testLight() {
        open()
        tableShot("tasks-phone-normal-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("tasks-phone-compact-dark")
    }
}
