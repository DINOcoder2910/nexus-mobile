import XCTest

/// The opened task (Sources/Common/TaskDetailView.swift), for every test that presses something in it: its facts are lines that open
/// an editor, and Open as and Delete are in its ⋯ (the laptop's openFact and panelMenu, desktop/tests).
extension XCTestCase {
    /// A fact's editor is open (`plan`, `due`, `est`, `every`, `wait`, `sometime`, `tags`); an empty rare one comes from More about it.
    func openFact(_ fact: String, in app: XCUIApplication, file: StaticString = #filePath, line at: UInt = #line) {
        let line = factLine(fact, in: app, file: file, line: at)
        if !line.isSelected { line.tap(); usleep(700_000) }
        XCTAssertTrue(line.isSelected, "\(fact) didn't open its editor", file: file, line: at)
    }

    /// The fact's line, in sight.
    @discardableResult
    func factLine(_ fact: String, in app: XCUIApplication, file: StaticString = #filePath, line at: UInt = #line) -> XCUIElement {
        let line = app.buttons["fact-" + fact].firstMatch
        if !line.waitForExistence(timeout: 3) { moreAboutIt(in: app, file: file, line: at) }
        XCTAssertTrue(slideTask(to: line, in: app), "the opened task has no \(fact)", file: file, line: at)
        return line
    }

    /// Opens More about it (the empty rare facts), if it isn't.
    func moreAboutIt(in app: XCUIApplication, file: StaticString = #filePath, line at: UInt = #line) {
        let more = app.buttons["panel-more"].firstMatch
        XCTAssertTrue(slideTask(to: more, in: app), "no More about it", file: file, line: at)
        if !more.isSelected { more.tap(); usleep(700_000) }
    }

    /// Opens the panel's ⋯ and gives a row of it: by its id, else its words (iOS can drop the ids SwiftUI gives a menu's rows).
    func panelMenu(_ row: String, in app: XCUIApplication, file: StaticString = #filePath, line at: UInt = #line) -> XCUIElement {
        let words = ["open-as-inline": "In the list", "open-as-side": "Side panel", "open-as-overlay": "Over the page",
                     "open-as-page": "Full screen", "panel-delete": "Delete…"]
        let menu = app.descendants(matching: .any)["open-as"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "the opened task has no ⋯", file: file, line: at)
        menu.tap()
        let byId = app.descendants(matching: .any)[row].firstMatch
        if byId.waitForExistence(timeout: 3) { return byId }
        let byWords = app.buttons[words[row] ?? row].firstMatch
        XCTAssertTrue(byWords.waitForExistence(timeout: 3), "the opened task's ⋯ has no \(words[row] ?? row)", file: file, line: at)
        return byWords
    }

    /// Closes the opened task by its × (its Done ticks the task).
    func closePanel(in app: XCUIApplication, file: StaticString = #filePath, line at: UInt = #line) {
        let close = app.buttons["panel-close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the opened task has no Close", file: file, line: at)
        close.tap()
        sleep(1)
    }
}
