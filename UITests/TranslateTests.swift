// covers: Sources/Translate/TranslateSheet.swift, Sources/Translate/GoogleTranslate.swift, Sources/Intents/ShareInSheet.swift, Sources/Boards/SnipBar.swift, Sources/Tutor/ReadAloudAnywhere.swift, NC/Translation.swift
import XCTest

/// Translate (Sources/Translate): a shared screenshot of a Spanish notice into English, another language (kept), the words worth
/// keeping into a class's flashcards with Undo, and a reply in their language; the same from a snip's scissors (iPad) and from words
/// picked in a text box. `-NexusTestTranslate` makes Google's answers up; the picture is really read by Vision. Screenshots "tr-…".
class TranslateTests: XCTestCase {
    class var forPhone: Bool { false }
    var app = XCUIApplication()

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func shot(_ name: String) {
        let full = "tr-\(Self.forPhone ? "phone" : "ipad")-\(name)"
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestTranslate"] + arguments
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
    }

    /// Text whose words hold `part`, wherever it is on the sheet.
    private func says(_ part: String, _ timeout: TimeInterval = 15) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: timeout)
    }

    /// Scrolls the sheet until `id` can be tapped.
    private func reach(_ id: String) -> XCUIElement {
        let x = el(id)
        // (by points in the middle of the window, where the sheet is: "the last list" isn't always the sheet's)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        // (with the keyboard up, a drag from there lands on its keys and types a "g" each time: then drag above it)
        let keys = app.keyboards.firstMatch
        for _ in 0..<10 where !(x.exists && x.isHittable) {
            var a = from, b = to
            if keys.exists {
                let window = app.windows.firstMatch.frame
                let low = max(0.3, (keys.frame.minY - 90 - window.minY) / window.height)
                a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: min(0.75, low)))
                b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: min(0.75, low) - 0.2))
            }
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(x.waitForExistence(timeout: 5), "no \(id)")
        return x
    }

    func testASharedPicture() {
        launch(["-NexusTestShareIn"])
        let row = el("share-translate")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no Translate in Share to Nexus")
        shot("share")
        row.tap()
        XCTAssertTrue(says("The library closes at eight", 40), "the picture's words weren't translated")
        shot("english")

        // another language, and it is kept for the next time
        el("tr-lang").tap()
        let french = app.buttons["French"].firstMatch
        XCTAssertTrue(french.waitForExistence(timeout: 5), "no French to pick")
        french.tap()
        XCTAssertTrue(says("Avis aux étudiants"), "not put into French")
        shot("french")
        el("tr-done").tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(says("Avis aux étudiants", 40), "the language picked wasn't kept")
        el("tr-lang").tap()
        let english = app.buttons["English"].firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()
        XCTAssertTrue(says("The library closes at eight"))

        // the words worth keeping: one unticked, the rest into a class's deck, and out again
        reach("tr-words").tap()
        let words = app.descendants(matching: .any).matching(identifier: "tr-word")
        XCTAssertTrue(words.firstMatch.waitForExistence(timeout: 15), "no words to keep")
        reach("tr-word").tap()
        shot("words")
        let add = reach("tr-words-add")
        XCTAssertTrue(add.label.hasPrefix("Add "), "the button says \(add.label)")
        add.tap()
        // (the sample has no Spanish class, so it asks which)
        let chemistry = app.buttons["Chemistry HL"].firstMatch
        XCTAssertTrue(chemistry.waitForExistence(timeout: 5), "no classes to pick from")
        chemistry.tap()
        XCTAssertTrue(says("to Chemistry HL › From screenshots"), "the cards weren't added")
        shot("added")
        reach("tr-undo").tap()
        XCTAssertTrue(says("Took the cards out again"), "Undo did nothing")

        // a reply, in their language
        let reply = reach("tr-reply")
        reply.tap()
        reply.typeText("Thanks")
        reach("tr-reply-go").tap()
        XCTAssertTrue(says("Gracias"), "the reply didn't come out in Spanish")
        let copy = reach("tr-reply-copy")
        shot("reply")
        copy.tap()
    }

    func testAPictureWithoutWords() {
        launch(["-NexusTestShareIn", "-NexusTestTranslateEmpty"])
        let row = el("share-translate")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no Translate in Share to Nexus")
        row.tap()
        XCTAssertTrue(says("There are no words in this picture", 40), "a picture without words isn't said")
        XCTAssertFalse(el("tr-text").exists)
        shot("none")
    }

    func testASnip() throws {
        try XCTSkipIf(Self.forPhone, "the snip's board is checked on the iPad")
        launch(["-NexusTestSnip", "-board.dark", "never"])
        let snip = app.buttons["board-snip"].firstMatch
        XCTAssertTrue(snip.waitForExistence(timeout: 30), "the snip didn't open")
        sleep(2)
        snip.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Translate'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no Translate in the snip's menu")
        shot("snip-menu")
        row.tap()
        XCTAssertTrue(says("The library closes at eight", 40), "the snip's words weren't translated")
        shot("snip")
    }

    /// Words picked in a text box that is in a sheet: the edit menu's Translate in Nexus, over that sheet. English goes into Spanish.
    func testPickedWords() {
        launch(["-NexusTestIdeas"])
        if Self.forPhone {
            let add = el("phone-add")
            XCTAssertTrue(add.waitForExistence(timeout: 15), "no + on this screen")
            add.press(forDuration: 1.2)
        }
        let button = app.buttons["feedback-button"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no App feedback button")
        button.tap()
        XCTAssertTrue(wordsBox("feedback-input", app).waitForExistence(timeout: 10), "the feedback sheet didn't open")
        // (the box is the text editor, a web view: two taps pick its one word, with the menu)
        writeWords("Thanks", in: "feedback-input", app)
        XCTAssertTrue(boxHolds("Thanks", in: "feedback-input", app), "the word didn't reach the box")
        app.webViews["feedback-input"].firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 16)).doubleTap()
        // the row of menu items has the first few; its arrow opens them all as a list, where they are buttons (as ReadAloudTests)
        let named = NSPredicate(format: "label == 'Translate in Nexus'")
        var row = app.menuItems.matching(named).firstMatch
        if !row.waitForExistence(timeout: 3) {
            app.tapEditMenuArrow()
            if !row.waitForExistence(timeout: 2) { row = app.buttons.matching(named).firstMatch; _ = row.waitForExistence(timeout: 2) }
        }
        shot("menu")
        XCTAssertTrue(row.exists, "no Translate in Nexus in the edit menu, which has \(app.menuItems.allElementsBoundByIndex.map(\.label))")
        row.tap()
        XCTAssertTrue(says("Gracias"), "the words picked weren't translated")
        shot("picked")
    }
}

final class TranslatePhoneTests: TranslateTests {
    override class var forPhone: Bool { true }
}
