// covers: Sources/Boards/TaskNotesBoard.swift, Sources/Common/TaskDetailView.swift
import XCTest

/// A task's notes are a board (Dec 17, as the laptop's task panel): the panel's Notes has "Make the notes a board", which makes the
/// task's board in its subject's notebook › Task notes, named after the task, and opens it with every board tool. On sample data;
/// it adds one board to the sample folder. Skips itself on the iPhone (the same sheet there).
final class TaskNotesBoardTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testTheNotesBoardOpensFromTheTask() {
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        if !el("tasks").waitForExistence(timeout: 12) { row.tap() }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 20), "the Tasks screen isn't up")
        sleep(2)

        let lab = app.staticTexts["Lab report"].firstMatch
        var swipes = 0
        while !(lab.waitForExistence(timeout: 2) && lab.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(lab.exists, "no Lab report card")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")

        // the Notes: before a board, one button makes it
        let start = el("panel-notes-start")
        swipes = 0
        // swipe on the title while it is in sight, then on the window (the panel has more rows above Notes now: Also in, Open as)
        while !(start.waitForExistence(timeout: 2) && start.isHittable) && swipes < 8 {
            let t = el("panel-title")
            if t.exists && t.isHittable { t.swipeUp(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            swipes += 1
        }
        XCTAssertTrue(start.exists && start.isHittable, "the panel's Notes has no Make the notes a board")
        shot("task-notes-start-ipad")
        start.tap()

        // the board opens, named after the task
        let title = app.buttons["board-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "the notes board didn't open")
        XCTAssertTrue(title.label.contains("Lab report"), "the board isn't named after the task: \(title.label)")
        sleep(1)
        shot("task-notes-board-ipad")
    }
}
