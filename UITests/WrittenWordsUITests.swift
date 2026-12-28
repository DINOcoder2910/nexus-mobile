// covers: Sources/Writing/{RichEditor,RichTextField,WrittenField,WrittenLine}.swift, Sources/Claude/ClaudeChatView.swift, Resources/RichText/**, NC/WrittenWords.swift
import XCTest

/// Rich text in the boxes outside boards (Dec 23 2026): App feedback's, Ideas' add box and Claude's on the iPad, Claude's on the iPhone.
/// Each is typed in with **bold**, which must turn bold (no marks left in the words), in light and in dark. Claude's box also has no /
/// menu and stops growing at 8 lines. On the UI check's ideas and Claude's canned replies. Screenshots "written-…".
class WrittenWordsUITests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas", "-NexusClaudeDemo"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Types a bold word in the box: the words are there and the stars are not.
    func writeBold(in id: String) {
        writeWords("ask about **acids** first", in: id, app)
        XCTAssertTrue(boxHolds("acids", in: id, app), "\(id) doesn't hold the words")
        let stars = app.webViews[id].firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS '**' OR value CONTAINS '**'")).firstMatch
        XCTAssertFalse(stars.exists, "\(id) shows the marks")
    }

    /// Claude's box: bold, / typed as it is with no menu, a picture of many lines, then sent with the button.
    func claudeBox(_ mode: String) {
        writeBold(in: "claude-input")
        shot("written-claude-\(mode)")
        let box = app.webViews["claude-input"].firstMatch
        let one: CGFloat = box.frame.height
        app.typeText(" /today")
        XCTAssertTrue(boxHolds("/today", in: "claude-input", app), "/ isn't typed as it is")
        XCTAssertLessThan(box.frame.height, one + 60, "/ opened the page's menu")
        app.typeText(" " + String(repeating: "and then the next part of the question ", count: phone ? 10 : 24))
        sleep(1)
        XCTAssertGreaterThan(box.frame.height, one + 20, "the box didn't grow")
        XCTAssertLessThanOrEqual(box.frame.height, 24 * 8 + 1, "the box grew past 8 lines")
        shot("written-claude-long-\(mode)")
        app.buttons["claude-send"].firstMatch.tap()
        sleep(1)
        XCTAssertLessThan(box.frame.height, 60, "the box isn't empty after Send")
        shot("written-claude-sent-\(mode)")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        // App feedback's sheet
        let feedback = app.buttons["feedback-button"].firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 15), "no App feedback button")
        feedback.tap()
        writeBold(in: "feedback-input")
        shot("written-feedback-\(mode)")
        app.buttons["feedback-send"].firstMatch.tap()
        XCTAssertTrue(wordsBox("feedback-input", app).waitForNonExistence(timeout: 10), "the sheet didn't close after Send")
        // Claude's column
        let column = app.buttons["claude-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 15), "no Claude button in the toolbar")
        column.tap()
        claudeBox(mode)
        column.tap()
        // Ideas' add box; the idea added shows its bold, not its marks
        let ideas = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(ideas.waitForExistence(timeout: 15), "no Ideas row in the sidebar")
        ideas.tap()
        writeBold(in: "ideas.input")
        shot("written-idea-\(mode)")
        app.buttons["ideas.add"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'idea.' AND label CONTAINS 'ask about acids first'")).firstMatch.waitForExistence(timeout: 15), "the idea shows its marks")
        shot("written-idea-added-\(mode)")
    }

    func testWrittenLight() throws { run(dark: false) }
    func testWrittenDark() throws { run(dark: true) }
}

/// Claude's sheet on the iPhone.
final class WrittenWordsPhoneTests: WrittenWordsUITests {
    override class var forPhone: Bool { true }

    override func run(dark: Bool) {
        launch(dark: dark)
        let menu = app.descendants(matching: .any)["today-claude"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "no Claude menu on Today")
        menu.tap()
        app.buttons["Ask Claude about today"].firstMatch.tap()
        claudeBox(dark ? "dark" : "light")
    }
}

/// Types into a WrittenField (Sources/Writing/WrittenField.swift): at rest it is a button with the id, and a tap makes the editor,
/// `app.webViews[id]`, with the caret in it.
extension XCTestCase {
    func writeWords(_ words: String, in id: String, _ app: XCUIApplication, tap: Bool = true, keysHidden: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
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
        // the keyboard is up when the caret is in the page; once a test has put it away with its own key, an iPad keeps it down in every box,
        // in the tests after it too, with only its small bar: then the words arriving say the caret is there
        // (`keysHidden`: this test put it away, so there is no long wait for it)
        let up = app.keyboards.firstMatch.waitForExistence(timeout: keysHidden ? 3 : 20)
        XCTAssertTrue(up || UIDevice.current.userInterfaceIdiom == .pad, "no keyboard for \(id)", file: file, line: line)
        app.typeText(words)
        // the keys are sent faster than a busy Mac's page takes them: wait for the last word, or a button pressed next has half of them
        if let last = words.split(whereSeparator: \.isWhitespace).last, !words.hasSuffix("\n") {
            let there = boxHolds(String(last), in: id, app)
            if !up { XCTAssertTrue(there, "no keyboard for \(id), and the words didn't reach it", file: file, line: line) }
        }
    }

    /// Whether the open editor holds `words`: a web view's words are texts inside it, not its value.
    func boxHolds(_ words: String, in id: String, _ app: XCUIApplication) -> Bool {
        app.webViews[id].firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)).firstMatch.waitForExistence(timeout: 10)
    }

    /// The box, open or at rest.
    func wordsBox(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
