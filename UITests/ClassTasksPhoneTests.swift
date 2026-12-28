// covers: Sources/Screens/{TasksView,WorkstreamView}.swift, Sources/Shell/{ClassTasks,SubjectPage}.swift, Sources/Common/TaskRow.swift, NC/TaskLenses.swift
import XCTest

/// A class's Tasks on the iPhone (ClassTasksTests' twin): the lens, Find behind its glass and View in one line, the class's own list, a
/// task over the page. Screenshots "class-tasks-phone-…".
final class ClassTasksPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-taskOpen", "side", "-tasksHideWs", "physics-hl", "-classTasksLens", "all", "-classTasksView", "list"] + more)
        app.openClassTasks(pad: false)
    }

    func testListAndTask() {
        open(["-NexusTestDark"])
        XCTAssertFalse(app.staticTexts["Redox worksheet"].exists, "another class's task is here")
        for id in ["lens-pick", "tasks-find-open", "tasks-filter"] {
            XCTAssertTrue(app.el(id).isHittable, "the line has no \(id)")
            XCTAssertGreaterThanOrEqual(app.el(id).frame.height, 33, "\(id) is too low to press")
        }
        tableShot("class-tasks-phone-dark")
        app.staticTexts["Physics HW sheet"].firstMatch.tap()
        XCTAssertTrue(app.el("panel-title").waitForExistence(timeout: 8), "the task didn't open")
        XCTAssertFalse(app.el("task-side").exists, "the iPhone has a side column")
        sleep(1)
        tableShot("class-tasks-phone-task-dark")
    }

    func testLensAndNotes() {
        open(["-NexusTestDark"])
        app.classLens("waiting")
        XCTAssertTrue(app.staticTexts["Lab report"].firstMatch.waitForExistence(timeout: 5), "the task that waits isn't under Waiting on")
        XCTAssertFalse(app.staticTexts["Physics HW sheet"].exists, "Waiting on has a task that doesn't wait")
        app.reachInClass(app.el("ws-notes-edit"), "the class's notes can't be edited")
        tableShot("class-tasks-phone-notes")
    }

    func testLight() {
        open()
        tableShot("class-tasks-phone-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("class-tasks-phone-compact-dark")
    }
}
