// covers: Sources/Boards/SourceCardFace.swift, Sources/Boards/SourceCardPlayer.swift, Sources/Boards/SourceCardReading.swift, Sources/Boards/BoardController+Sources.swift, Sources/Common/TestHooks+Sources.swift, Packages/NexusCore/Sources/NexusCore/SourceCard.swift
import XCTest

/// Cards of something to watch, hear or read on the iPad's boards, on the board of `-NexusTestSources`
/// (Sources/Common/TestHooks+Sources.swift): a player that only counts stands for YouTube and the episode's own sound. The screenshots
/// ("pad-sources-…") are in the ui-check log.
final class SourceCardsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's board") }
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

    /// A finger in the middle of something drawn on a card (the board takes the touch).
    func press(_ e: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "no \(what)", file: file, line: line)
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestSources"] + more
        app.launch()
        XCTAssertTrue(el("board-card", "Redox reactions").waitForExistence(timeout: 40), "the board opened without its cards")
        XCTAssertTrue(el("src-play", "Play Redox").waitForExistence(timeout: 15), "the video has no Play")
        hideSidebar()
    }

    /// The sidebar floats over the board in landscape: put away with the bar's Sidebar button (as in NewLookTests).
    func hideSidebar() {
        let width = app.windows.firstMatch.frame.width
        for _ in 0..<4 {
            let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).allElementsBoundByIndex.first { $0.exists && $0.frame.width > 0 }
            guard let close, close.frame.minX > width * 0.1 else { return }
            let sides = app.buttons.matching(identifier: "Sidebar").allElementsBoundByIndex.filter { $0.exists }
            guard let side = sides.max(by: { $0.frame.minX < $1.frame.minX }) else { return }
            side.tap()
            sleep(2)
        }
    }

    func testTheFourCards() {
        open()
        for (id, label) in [("src-play", "Play Why rivers"), ("src-read", "Read What pulls"), ("src-paper", "Open "), ("src-time", "Play at 1:14")] {
            XCTAssertTrue(el(id, label).waitForExistence(timeout: 8), "no \(label)")
        }
        sleep(1) // (the pictures come a moment after the cards)
        shot("pad-sources-board")
    }

    func testTheFourCardsInTheDark() {
        open(["-NexusTestDark"])
        sleep(1)
        shot("pad-sources-dark")
        press(el("src-play", "Play Why rivers"), "Play on the episode")
        XCTAssertTrue(app.buttons["src-back"].firstMatch.waitForExistence(timeout: 6))
        shot("pad-sources-dark-playing")
    }

    func testAVideoAMomentAndANote() {
        open()
        // a moment in the words starts it there
        press(el("src-time", "Play at 4:32"), "4:32 in the words")
        let note = app.buttons["src-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8), "the video isn't in its place")
        XCTAssertTrue(note.label.hasPrefix("Note at 4:3"), note.label)
        XCTAssertTrue(el("src-film").exists)
        shot("pad-sources-video")
        note.tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForExistence(timeout: 10), "the card didn't open for the note")
        sleep(1)
        shot("pad-sources-note")
        // (beside the card and above the keyboard, whose Tab key is at 0.6)
        el("card-edit-close").coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForNonExistence(timeout: 6))
        // the third moment is on the card: 4:32 and then the note's own, a few seconds on
        let times = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'src-time'"))
        wait(for: [expectation(for: NSPredicate(format: "count == 3"), evaluatedWith: times)], timeout: 10)
        shot("pad-sources-noted")
    }

    func testAnEpisodeAndOnlyOnePlays() {
        open()
        press(el("src-play", "Play Why rivers"), "Play on the episode")
        let on = app.buttons["src-on"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 8), "the episode has no player")
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 5), "it isn't playing")
        on.tap()
        wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH '0:3'"), evaluatedWith: app.staticTexts["src-now"].firstMatch)], timeout: 6)
        app.buttons["src-speed"].firstMatch.tap()
        XCTAssertEqual(app.buttons["src-speed"].firstMatch.label, "Speed 1.25×")
        shot("pad-sources-episode")
        // the video takes over: the episode's player goes
        press(el("src-play", "Play Redox"), "Play on the video")
        XCTAssertTrue(el("src-film").waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["src-now"].firstMatch.waitForNonExistence(timeout: 5), "both play")
    }

    func testAVideoKeptToYouTube() {
        open(["-NexusTestSourceBad"])
        press(el("src-play", "Play Redox"), "Play on the video")
        let said = el("src-said")
        XCTAssertTrue(said.waitForExistence(timeout: 8))
        XCTAssertEqual(said.label, "This video plays only on YouTube.")
        XCTAssertTrue(app.buttons["src-bad-open"].firstMatch.exists)
        shot("pad-sources-bad")
    }

    func testPasteALink() {
        open(["-NexusTestCopied", "https://www.tides.example/spring"])
        let insert = app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 8), "the board has no Insert")
        insert.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Paste a link'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Paste a link")
        row.tap()
        XCTAssertTrue(el("board-card", "tides.example").waitForExistence(timeout: 10), "the address isn't a card")
        XCTAssertTrue(el("src-read", "Read tides.example").waitForExistence(timeout: 6))
        shot("pad-sources-pasted")
    }

    func testTheBookOpens() {
        open()
        press(el("src-paper"), "the book")
        let back = app.buttons["book-to-board"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 15), "the book didn't open over the board")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), "the reader isn't there")
        XCTAssertTrue(app.buttons["book-contents"].firstMatch.waitForExistence(timeout: 10), "the reader has no buttons")
        sleep(3)
        shot("pad-sources-book")
        back.tap()
        XCTAssertTrue(el("src-play", "Play Redox").waitForExistence(timeout: 10), "Back didn't come to the board")
        sleep(1)
        shot("pad-sources-book-back")
    }
}
