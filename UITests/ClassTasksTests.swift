// covers: Sources/Screens/{TasksView,WorkstreamView}.swift, Sources/Shell/{ClassTasks,SubjectPage}.swift, Sources/Common/TaskRow.swift, Sources/Kit/Panes.swift, NC/TaskLenses.swift
import XCTest

extension XCUIApplication {
    /// Physics HL's Tasks part, on sample data (ClassTasksTests and its iPhone twin)
    func openClassTasks(pad: Bool) {
        XCTAssertTrue(goStraight(to: "nexus://subject/physics-hl", until: el("ws-menu")), "Physics HL's page didn't open")
        sleep(1)
        if !el("class-tasks-bar").exists {
            // (the tab says how many are left, "Tasks 5"; the iPad's sidebar has a Tasks row of its own, left of 300)
            let all = buttons.matching(NSPredicate(format: "label == 'Tasks' OR label BEGINSWITH 'Tasks '")).allElementsBoundByIndex
            let part = all.first { $0.frame.minX > (pad ? 300 : 0) && $0.frame.minY > 60 && $0.frame.minY < frame.height * 0.6 }
            XCTAssertNotNil(part, "the class's page has no Tasks part")
            part?.tap()
        }
        XCTAssertTrue(el("class-tasks-bar").waitForExistence(timeout: 10), "the class's Tasks isn't the Tasks list")
        XCTAssertTrue(classSheet.waitForExistence(timeout: 10), "its own task isn't listed")
        sleep(1)
    }

    /// its starred task: the star is part of what the row says ("★ Physics HW sheet")
    var classSheet: XCUIElement { staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Physics HW sheet'")).firstMatch }

    /// a lens from the line's menu
    func classLens(_ id: String) {
        el("lens-pick").tap()
        let item = buttons["lens-more-\(id)"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the lens menu has no \(id)")
        item.tap()
        sleep(1)
    }

    /// up the list until it can be pressed
    func reachInClass(_ e: XCUIElement, _ why: String) {
        for _ in 0..<8 where !(e.exists && e.isHittable) { el("tasks").swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }
}

/// A class's Tasks on the iPad: the Tasks screen's own list of that class, under the class's bar. ClassTasksPhoneTests is its iPhone
/// twin. Screenshots "class-tasks-pad-…".
final class ClassTasksTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    /// Physics is hidden on the big Tasks screen in each: its own page lists its tasks all the same
    private func open(_ more: [String] = []) {
        app.launchForTables(["-taskOpen", "side", "-tasksHideWs", "physics-hl"] + more)
        app.openClassTasks(pad: true)
    }
    private func pick() {
        app.classSheet.tap()
        XCTAssertTrue(app.el("task-side").waitForExistence(timeout: 8), "a tap didn't open it at the side")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "task-side").count, 1, "it is beside the page as well")
        sleep(1)
    }

    func testListAndPicked() {
        open(["-NexusTestDark", "-classTasksLens", "all", "-classTasksView", "list"])
        XCTAssertFalse(app.staticTexts["Redox worksheet"].exists, "another class's task is here")
        XCTAssertFalse(app.el("tasks-title").exists || app.el("tasks-bar").exists || app.el("lens-All").exists, "the big screen's bar is here too")
        for id in ["tasks-find", "lens-pick", "tasks-filter", "tasks-add"] { XCTAssertTrue(app.el(id).isHittable, "no \(id)") }
        tableShot("class-tasks-pad-dark")
        pick()
        tableShot("class-tasks-pad-dark-picked")
    }

    func testLensFindAndNotes() {
        open(["-NexusTestDark", "-classTasksLens", "all", "-classTasksView", "list"])
        app.classLens("waiting")
        XCTAssertTrue(app.staticTexts["Lab report"].firstMatch.waitForExistence(timeout: 5), "the task that waits isn't under Waiting on")
        XCTAssertFalse(app.classSheet.exists, "Waiting on has a task that doesn't wait")
        app.classLens("all")
        app.el("tasks-find").tap()
        app.typeText("waves")
        XCTAssertTrue(app.classSheet.waitForNonExistence(timeout: 5), "Find kept them all")
        app.el("tasks-find-close").tap()
        app.reachInClass(app.el("ws-notes-edit"), "the class's notes can't be edited")
        tableShot("class-tasks-pad-notes")
        app.el("ws-notes-edit").tap()
        XCTAssertTrue(app.webViews["notes-editor"].firstMatch.waitForExistence(timeout: 10), "the notes didn't open to write in")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// Cards here leaves the Tasks screen as it was
    func testItsLookIsItsOwn() {
        app.launchForTables([])
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-bar")), "Tasks didn't open")
        app.tasksView("view-list")
        app.openClassTasks(pad: true)
        app.el("tasks-filter").tap()
        XCTAssertTrue(app.buttons["view-cards"].firstMatch.waitForExistence(timeout: 5), "View didn't open")
        XCTAssertFalse(app.buttons["view-table"].exists || app.buttons["group-when"].exists, "View has what a class's list doesn't")
        tableShot("class-tasks-pad-view")
        app.buttons["view-cards"].firstMatch.tap()
        app.buttons["filter-done"].firstMatch.tap()
        XCTAssertTrue(app.el("task-card").waitForExistence(timeout: 5), "no cards")
        tableShot("class-tasks-pad-cards")
        XCTAssertTrue(app.goStraight(to: "tasks", until: app.el("tasks-bar")), "Tasks didn't open again")
        XCTAssertTrue(app.el("task-row").waitForExistence(timeout: 10), "the class's Cards changed the Tasks screen")
        // (kept on this simulator: back to the list for the next test)
        app.openClassTasks(pad: true)
        app.tasksView("view-list")
    }

    func testLight() {
        open(["-classTasksLens", "all", "-classTasksView", "list"])
        tableShot("class-tasks-pad-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact", "-classTasksLens", "all", "-classTasksView", "list"])
        pick()
        tableShot("class-tasks-pad-compact-dark-picked")
    }

    func testNarrow() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark", "-classTasksLens", "all", "-classTasksView", "list"])
        tableShot("class-tasks-pad-narrow-dark")
        pick()
        tableShot("class-tasks-pad-narrow-dark-picked")
    }
}
