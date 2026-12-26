// covers: Sources/Boards/TaskNotesBoard.swift, Sources/Common/TaskDetailView.swift, Sources/Writing/{RichTextField,RichEditor+Tasks}.swift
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

    /// Slides the task panel up by its middle (a swipe on the title fails once the title itself is out of sight).
    func slidePanel() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
    }

    /// The task's text note is the one text part (RichTextField, the laptop's editor): markdown typing turns into marks, / opens the
    /// insert menu, and the words are kept when the panel closes.
    func testTheNoteTypesLikeABoard() {
        openLab()
        let note = app.webViews["panel-note"].firstMatch
        var swipes = 0
        while !(note.waitForExistence(timeout: 2) && note.isHittable) && swipes < 8 { slidePanel(); swipes += 1 }
        XCTAssertTrue(note.exists && note.isHittable, "the task's note isn't the rich text box")
        note.tap()
        sleep(1)
        app.typeText("Bring **goggles** and the data sheet\n")
        app.typeText("/")
        XCTAssertTrue(note.staticTexts["Heading 1"].waitForExistence(timeout: 5) || app.staticTexts["Heading 1"].exists, "/ opened no menu in the note")
        shot("task-note-slash-ipad")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        app.typeText("- page 42\n")
        let bold = note.staticTexts.matching(NSPredicate(format: "label CONTAINS 'goggles'")).firstMatch
        XCTAssertTrue(bold.waitForExistence(timeout: 5), "the typed words aren't in the note")
        shot("task-note-rich-ipad")
        app.buttons["Done"].firstMatch.tap()
        // opened again: the words were kept
        let lab = app.staticTexts["Lab report"].firstMatch
        XCTAssertTrue(lab.waitForExistence(timeout: 10), "the panel didn't close")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open again")
        let again = app.webViews["panel-note"].firstMatch
        swipes = 0
        while !(again.waitForExistence(timeout: 2) && again.isHittable) && swipes < 8 { slidePanel(); swipes += 1 }
        XCTAssertTrue(again.staticTexts.matching(NSPredicate(format: "label CONTAINS 'goggles'")).firstMatch.waitForExistence(timeout: 10), "the note wasn't kept")
    }

    /// /task in a text box opens the capture box; the task it adds stays in the words as a chip, and the chip opens the task.
    func testSlashTaskOpensTheCaptureBox() {
        openLab()
        let note = app.webViews["panel-note"].firstMatch
        var swipes = 0
        while !(note.waitForExistence(timeout: 2) && note.isHittable) && swipes < 8 { slidePanel(); swipes += 1 }
        XCTAssertTrue(note.exists && note.isHittable, "the task's note isn't the rich text box")
        note.tap()
        sleep(1)
        // a line of its own: the note keeps what testASwipeDownKeepsTheNote typed, and / right after a word opens nothing
        app.typeText("\n/task ")
        let line = el("capture-field")
        XCTAssertTrue(line.waitForExistence(timeout: 8), "/task doesn't open the capture box")
        sleep(1)
        line.typeText("Buy safety goggles tomorrow")
        shot("task-note-capture-ipad")
        line.typeText("\n")
        let chip = note.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Buy safety goggles'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "the task's chip isn't in the note")
        XCTAssertFalse(line.exists, "the capture box stayed open")
        shot("task-note-chip-ipad")
        chip.tap()
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'panel-title' AND (value CONTAINS 'goggles' OR label CONTAINS 'goggles')")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "the chip doesn't open its task")
        shot("task-note-chip-open-ipad")
        // the app ends right there: the note already has the chip, and not the letters it took the place of
        app.terminate()
        openLab()
        let again = panelNote()
        XCTAssertTrue(again.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Buy safety goggles'")).firstMatch.waitForExistence(timeout: 10), "the chip wasn't kept")
        XCTAssertFalse(again.staticTexts.matching(NSPredicate(format: "label CONTAINS '/task'")).firstMatch.exists, "the note kept /task beside its chip")
    }

    /// The panel swiped away while the caret is still in the note: the words are kept, as Done keeps them.
    func testASwipeDownKeepsTheNote() {
        openLab()
        let note = panelNote()
        note.tap()
        sleep(1)
        app.typeText("Ask about the graph axes ")
        XCTAssertTrue(note.staticTexts.matching(NSPredicate(format: "label CONTAINS 'axes'")).firstMatch.waitForExistence(timeout: 8), "the typed words aren't in the note")
        // the sheet's bar, between Done and the switch in its middle
        let done = app.buttons["Done"].firstMatch
        let grip = done.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: -40, dy: 0))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: 700)))
        XCTAssertTrue(el("panel-title").waitForNonExistence(timeout: 8), "the swipe didn't close the panel")
        let lab = app.staticTexts["Lab report"].firstMatch
        XCTAssertTrue(lab.waitForExistence(timeout: 10), "the Tasks screen isn't back")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open again")
        XCTAssertTrue(panelNote().staticTexts.matching(NSPredicate(format: "label CONTAINS 'axes'")).firstMatch.waitForExistence(timeout: 10), "the swipe lost the note")
        shot("task-note-swiped-ipad")
    }

    /// The open panel's note, slid into view.
    func panelNote() -> XCUIElement {
        let note = app.webViews["panel-note"].firstMatch
        var swipes = 0
        while !(note.waitForExistence(timeout: 2) && note.isHittable) && swipes < 8 { slidePanel(); swipes += 1 }
        XCTAssertTrue(note.exists && note.isHittable, "the task's note isn't the rich text box")
        return note
    }

    /// Sample data, the Tasks screen, Lab report's panel open.
    func openLab() {
        app.launch()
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
        while !(lab.waitForExistence(timeout: 2) && lab.isHittable) && swipes < 12 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(lab.exists, "no Lab report card")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")
    }

    func testTheNotesBoardOpensFromTheTask() {
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        if !el("tasks").waitForExistence(timeout: 12) { row.tap() }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 20), "the Tasks screen isn't up")
        sleep(2)

        let lab = app.staticTexts["Lab report"].firstMatch
        var swipes = 0
        while !(lab.waitForExistence(timeout: 2) && lab.isHittable) && swipes < 12 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(lab.exists, "no Lab report card")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")

        // the Notes: before a board, one button makes it
        let start = el("panel-notes-start")
        XCTAssertTrue(slideTask(to: start, in: app), "the panel's Notes has no Make the notes a board")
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
