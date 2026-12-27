// covers: Sources/Boards/SourceCardFace.swift, Sources/Boards/SourceCardPlayer.swift, Sources/Boards/SourceCardReading.swift, Sources/Boards/BoardController+Sources.swift, Sources/Common/TestHooks+Sources.swift
import XCTest

/// Cards of something to watch, hear or read on the iPhone (SourceCardsPadTests' board, in one column). The finger draws on an iPhone's
/// board, so the hand is picked first.
final class SourceCardsPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's board") }
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String, _ label: String? = nil) -> XCUIElement {
        let p = label.map { NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", id, $0) } ?? NSPredicate(format: "identifier == %@", id)
        return app.descendants(matching: .any).matching(p).firstMatch
    }

    func press(_ e: XCUIElement, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "no \(what)")
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func open() {
        app.launchArguments = ["-NexusTestSources"]
        app.launch()
        XCTAssertTrue(el("src-play", "Play Redox").waitForExistence(timeout: 40), "the board opened without its video")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        // (the tool is kept from the test before; a tap on the one in hand opens its sheet over the board)
        if !hand.isSelected { hand.tap() }
        sleep(1)
    }

    func testAVideoAndANote() {
        open()
        shot("phone-sources-board")
        press(el("src-play", "Play Redox"), "Play on the video")
        let note = app.buttons["src-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8), "the video isn't in its place")
        shot("phone-sources-video")
        note.tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForExistence(timeout: 10), "the card didn't open for the note")
        sleep(1)
        shot("phone-sources-note")
        app.buttons["card-edit-done"].firstMatch.tap()
    }

    func testAnEpisode() {
        open()
        press(el("src-play", "Play Why rivers"), "Play on the episode")
        XCTAssertTrue(app.buttons["src-on"].firstMatch.waitForExistence(timeout: 8), "the episode has no player")
        shot("phone-sources-episode")
    }

    /// The book stands on the board, so Back is the board again.
    func testTheBookAndBack() {
        open()
        // the book is the last card, under the screen's foot
        let book = el("src-paper"), window = app.windows.firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10), "no book on the board")
        for _ in 0..<5 where book.frame.midY > window.frame.height * 0.6 {
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.72))
            from.press(forDuration: 0.02, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.35)), withVelocity: .default, thenHoldForDuration: 0.3)
            sleep(1)
        }
        press(book, "the book")
        let back = app.buttons["book-to-board"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 15), "the book didn't open over the board")
        XCTAssertTrue(app.buttons["book-contents"].firstMatch.waitForExistence(timeout: 15), "the reader has no buttons")
        sleep(2)
        shot("phone-sources-book")
        back.tap()
        XCTAssertTrue(app.buttons["phone-tool-hand"].firstMatch.waitForExistence(timeout: 10), "Back didn't come to the board")
    }
}
