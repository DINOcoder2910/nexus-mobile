import XCTest

/// Types into a WrittenField (Sources/Writing/WrittenField.swift): at rest it is a button with the id, and a tap makes the editor,
/// `app.webViews[id]`, with the caret in it.
extension XCTestCase {
    @MainActor
    func writeWords(_ words: String, in id: String, _ app: XCUIApplication, tap: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let web = app.webViews[id].firstMatch
        if !tap {
            // (the test pressed it itself: one of several with the same id)
        } else if !web.exists {
            // (a sheet that opens with the caret in its box has the editor at once, or a moment later)
            let rest = app.buttons[id].firstMatch
            XCTAssertTrue(wordsBox(id, app).waitForExistence(timeout: 20), "no box \(id)", file: file, line: line)
            if rest.exists { rest.tap() }
        } else { web.tap() }
        XCTAssertTrue(web.waitForExistence(timeout: 20), "the box \(id) did not open", file: file, line: line)
        // the keyboard is up when the caret is in the page
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "no keyboard for \(id)", file: file, line: line)
        app.typeText(words)
    }

    /// Whether the open editor holds `words`: a web view's words are texts inside it, not its value.
    @MainActor
    func boxHolds(_ words: String, in id: String, _ app: XCUIApplication) -> Bool {
        app.webViews[id].firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch.waitForExistence(timeout: 10)
    }

    /// The box, open or at rest.
    @MainActor
    func wordsBox(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
