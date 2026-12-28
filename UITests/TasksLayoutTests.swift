// covers: Sources/Screens/{TasksView,TaskDays,TaskViewsMenu}.swift, Sources/Common/{TaskRow,TaskOpen}.swift, Sources/Kit/Panes.swift, NC/{TaskFact,PanesPlan}.swift
import XCTest

/// Tasks as redrawn on the iPad (Dec 28 2026): one bar, the line of days, calm rows, and the opened task in the screen's own side column,
/// over the list on a narrow iPad. On sample data. TasksLayoutPhoneTests is its iPhone twin. Screenshots "tasks-pad-…".
final class TasksLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    /// (a folder of its own: a class before it on the same Mac had left tasks here, and a Slipped tab that pushed More off the bar)
    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-taskOpen", "side", "-tasksView", "list", "-tasksGroup", "when"] + more)
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-bar")), "Tasks didn't open")
        XCTAssertTrue(app.el("task-row").waitForExistence(timeout: 15), "no rows")
    }
    /// the one with a deadline and its day today
    private func row() -> XCUIElement {
        let words = app.staticTexts["Redox worksheet"].firstMatch
        for _ in 0..<8 where !(words.waitForExistence(timeout: 2) && words.isHittable) { app.el("tasks").swipeUp(velocity: .slow) }
        XCTAssertTrue(words.isHittable, "the Redox worksheet isn't in the list")
        return words
    }
    private func pick() {
        row().tap()
        XCTAssertTrue(app.el("task-side").waitForExistence(timeout: 8), "a tap didn't open it at the side")
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "the side has no task")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "task-side").count, 1, "it is beside the page as well")
    }

    func testListAndPicked() {
        open(["-NexusTestDark"])
        for id in ["lens-All", "lens-tabs", "tasks-filter", "new-task", "tasks-more"] { XCTAssertTrue(app.el(id).isHittable, "the bar has no \(id)") }
        XCTAssertTrue(app.el("tasks-add").exists && app.el("when-today").waitForExistence(timeout: 5), "no Add a task, or no Today")
        // the facts stand in a column: each ends where the others do
        let ends = app.buttons.matching(identifier: "tl-chip-ws").allElementsBoundByIndex.prefix(4).map(\.frame)
        XCTAssertGreaterThan(ends.count, 1, "no subjects at the right")
        tableShot("tasks-pad-normal-dark")
        pick()
        tableShot("tasks-pad-normal-dark-picked")
        // elsewhere it stands beside the page, and back here in the column again
        app.buttons["sidebar-Calendar"].firstMatch.tap()
        XCTAssertTrue(app.el("tasks-bar").waitForNonExistence(timeout: 10), "the Calendar didn't open")
        XCTAssertTrue(app.el("task-side").waitForExistence(timeout: 8), "leaving Tasks lost the opened task")
        app.buttons["sidebar-Tasks"].firstMatch.tap()
        XCTAssertTrue(app.el("tasks-bar").waitForExistence(timeout: 10) && app.el("task-side").waitForExistence(timeout: 8), "back on Tasks it isn't open")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "task-side").count, 1, "it is there twice")
    }

    func testLight() {
        open()
        tableShot("tasks-pad-normal-light")
        pick()
        tableShot("tasks-pad-normal-light-picked")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        pick()
        tableShot("tasks-pad-compact-dark-picked")
    }

    func testNarrow() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        sleep(1)
        tableShot("tasks-pad-portrait-dark")
        pick()
        XCTAssertFalse(app.sheets.firstMatch.exists, "a sheet came up instead")
        tableShot("tasks-pad-portrait-dark-picked")
        // with the sidebar out there is no list left to see beside it (PanesPlan: under 620 it takes the page), so its × closes it
        let list = app.el("tasks")
        if app.el("task-side").frame.minX < list.frame.minX + 40 {
            app.buttons["panel-close"].firstMatch.tap()
            XCTAssertTrue(app.el("task-side").waitForNonExistence(timeout: 8), "its Close didn't close it")
            var hidden = false
            for name in ["ToggleSidebar", "Hide Sidebar"] where !hidden {
                let b = app.buttons[name].firstMatch
                if b.exists && b.isHittable { b.tap(); hidden = true }
            }
            XCTAssertTrue(hidden, "no button hides the sidebar")
            sleep(2)
            pick()
            XCTAssertGreaterThan(app.el("task-side").frame.minX, list.frame.minX + 100, "with the sidebar away no list shows beside the task")
            tableShot("tasks-pad-portrait-dark-over")
        }
        // a press on the list beside it closes it
        list.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7)).tap()
        XCTAssertTrue(app.el("task-side").waitForNonExistence(timeout: 8), "a tap beside it didn't close it")
    }

    func testViewFindAndCards() {
        open(["-NexusTestDark"])
        app.el("tasks-filter").tap()
        for id in ["view-list", "view-cards", "view-table", "group-when", "group-subject", "group-none"] {
            XCTAssertTrue(app.buttons[id].firstMatch.waitForExistence(timeout: 5), "View has no \(id)")
        }
        tableShot("tasks-pad-view")
        app.buttons["filter-done"].firstMatch.tap()
        if !app.el("tasks-find").exists { app.el("tasks-find-open").tap() }
        let find = app.textFields["tasks-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "Find didn't open")
        find.tap()
        find.typeText("redox")
        XCTAssertTrue(app.staticTexts["Redox worksheet"].firstMatch.waitForExistence(timeout: 5), "Find lost the one with the word")
        XCTAssertFalse(app.staticTexts["Columbia short answers"].exists, "Find left the others")
        app.el("tasks-find-close").tap()
        XCTAssertTrue(app.el("lens-All").waitForExistence(timeout: 5), "the tabs didn't come back")
    }

    func testCards() {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-taskOpen", "side", "-tasksView", "cards", "-tasksGroup", "when", "-NexusTestDark"])
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-bar")), "Tasks didn't open")
        XCTAssertTrue(app.el("task-card").waitForExistence(timeout: 15), "no cards")
        tableShot("tasks-pad-cards-dark")
    }
}
