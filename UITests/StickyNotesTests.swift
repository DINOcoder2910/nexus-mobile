// covers: Sources/Sticky/*.swift, Sources/Common/CaptureSheet.swift, Sources/Common/{TaskRow,UndoBar}.swift, NC/StickyNotes.swift, Sources/Search/GoAnywhereSheet.swift, Sources/Shell/Sidebar.swift, Sources/Screens/PhoneLauncher.swift
import XCTest
import UIKit

/// Sticky notes (Dec 21 2026, the laptop's desktop sticky notes brought over), on sample data: a new note written in, its colour
/// changed, back on the wall, then deleted and brought back with Undo; and a task on a note (the Task button, "/task words" and
/// Return), its row ticked and opened over the note. Screenshots are "sticky-…" (iPad) and "phone-sticky-…"
/// (iPhone) in the ui-check log.
class StickyNotesPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestSlowToast"] // the bar's words are counted
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-sticky-" : "sticky-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    var field: XCUIElement { app.textFields["go-field"].firstMatch }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "the box stayed open")
        sleep(1)
    }

    func testStickyNoteWriteColourDeleteUndo() {
        go("sticky", "go-p-stickies")
        let new = app.buttons["sticky-new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10), "no + on Sticky notes")
        shot("empty")
        new.tap()
        let text = app.textViews["sticky-text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 8), "the new note didn't open")
        text.tap()
        text.typeText("Buy milk\nCall Sam about the trip")
        app.buttons["sticky-sw-blue"].firstMatch.tap()
        sleep(1)
        shot("open")
        app.buttons["sticky-done"].firstMatch.tap()
        let card = app.buttons.matching(identifier: "sticky-card").matching(NSPredicate(format: "label CONTAINS %@", "Buy milk")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "the note isn't on the wall")
        shot("wall")
        // its formatting shows, and a tick box added here ticks
        card.tap()
        let check = app.buttons["sticky-check"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 8), "no tick box button on the open note")
        check.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 8), "the tick box button doesn't open the words to write in")
        text.typeText("passport")
        app.buttons["sticky-done"].firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8), "the note isn't on the wall after the tick box")
        card.tap()
        let box = app.buttons["sticky-box-2"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no tick box on the open note")
        box.tap()
        let ticked = expectation(for: NSPredicate(format: "value == %@", "Done"), evaluatedWith: box)
        XCTAssertEqual(XCTWaiter().wait(for: [ticked], timeout: 8), .completed, "the box doesn't tick")
        shot("ticked")
        let del = app.buttons["sticky-delete"].firstMatch
        XCTAssertTrue(del.waitForExistence(timeout: 8), "no Delete on the open note")
        del.tap()
        let undo = app.buttons["sticky-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo after Delete")
        XCTAssertFalse(card.exists, "the note is still on the wall")
        shot("deleted")
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Undo didn't bring it back")
    }

    /// Dec 23 2026: a task captured on a note stays on it as its row.
    func testTaskOnANote() {
        go("sticky", "go-p-stickies")
        let new = app.buttons["sticky-new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10), "no + on Sticky notes")
        new.tap()
        let text = app.textViews["sticky-text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 8), "the new note didn't open")
        text.tap()
        text.typeText("Trip\nBook the ferry")
        // the Task button: the capture box with the line's words, and the line is the task's row after Add
        app.buttons["sticky-add-task"].firstMatch.tap()
        let line = app.descendants(matching: .any)["capture-field"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8), "Task doesn't open the capture box")
        XCTAssertEqual(line.value as? String, "Book the ferry", "the capture box doesn't start with the line's words")
        shot("task-capture")
        app.navigationBars["Capture"].buttons["Add"].firstMatch.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "sticky-task")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), "the added task isn't a row on the note")
        XCTAssertTrue(app.staticTexts["Trip"].firstMatch.exists, "the other line went")
        shot("task-row")
        // typed: "/task words" and Return
        app.staticTexts["Trip"].firstMatch.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 8), "a tap on the words doesn't write in them")
        text.typeText("\n/task Pack the tent\n")
        XCTAssertTrue(((text.value as? String) ?? "").contains("[Pack the tent](nexus-task:"), "Return on /task didn't make the task")
        shot("task-typed")
        app.buttons["sticky-done"].firstMatch.tap()
        let card = app.buttons.matching(identifier: "sticky-card").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "the note isn't on the wall")
        sleep(1)
        shot("task-wall")
        card.tap()
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 8), "the two tasks aren't rows on the note")
        app.buttons["sticky-task-tick"].firstMatch.tap()
        // what the tick did shows once: on the note, not on the window behind it too
        let words = app.staticTexts.matching(identifier: "undo-bar-words")
        XCTAssertTrue(words.firstMatch.waitForExistence(timeout: 8), "no word of the tick on the note")
        sleep(1)
        XCTAssertEqual(words.count, 1, "the note's message shows more than once")
        shot("task-ticked")
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 12), "the row doesn't open the task with its notes")
        shot("task-open")
    }
}

final class StickyNotesPhoneTests: StickyNotesPadTests {
    override class var forPhone: Bool { true }
}
