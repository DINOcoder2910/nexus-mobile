// covers: Sources/Study/PictureCardViews.swift, Sources/Boards/BoardController+PictureCards.swift, Sources/Study/{ReviewView,CardAsked,DeckView}.swift, NC/{PictureCards,StudyDeck,StudySession,SpanishCards}.swift
import XCTest

/// Picture cards on the iPad (Dec 3 2026), as on the laptop: Insert › Picture cards, a box drawn on the board, its parts covered in the
/// sheet, Add writes one card per part into a Study deck, and the deck's review shows the picture with the asked part marked, then
/// uncovered. The screenshots ("pad-picture-cards-…") are the preview.
final class PictureCardsTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func drag(_ on: XCUIElement, from a: CGVector, to b: CGVector) {
        on.coordinate(withNormalizedOffset: a).press(forDuration: 0.2, thenDragTo: on.coordinate(withNormalizedOffset: b))
    }

    func testMakeAndReviewPictureCards() {
        app.launchArguments = ["-NexusTestPdfBoard", "-NexusTestPictureDeck", "-board.dark", "never"]
        app.launch()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30), "the board didn't open")
        sleep(3)
        if el("board-mode-menu").exists { el("board-mode-menu").tap(); app.buttons["Insert"].firstMatch.tap(); sleep(1) } // a folded bar
        else { el("board-mode-insert").tap(); sleep(1) }
        let insert = el("insert-picture-cards")
        XCTAssertTrue(insert.waitForExistence(timeout: 5), "Insert has no Picture cards")
        insert.tap()
        sleep(1)
        // the box: over the middle of the page
        drag(app.windows.firstMatch, from: CGVector(dx: 0.45, dy: 0.3), to: CGVector(dx: 0.85, dy: 0.7))
        let picture = el("pc-picture")
        XCTAssertTrue(picture.waitForExistence(timeout: 10), "the box didn't open Picture cards")
        sleep(1)
        // two parts covered
        drag(picture, from: CGVector(dx: 0.1, dy: 0.1), to: CGVector(dx: 0.5, dy: 0.22))
        sleep(1)
        drag(picture, from: CGVector(dx: 0.1, dy: 0.4), to: CGVector(dx: 0.5, dy: 0.52))
        sleep(1)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "pc-part").count, 2, "two parts covered")
        let deck = el("pc-deck")
        if deck.waitForExistence(timeout: 3) {
            deck.tap()
            let pictures = app.buttons["Chemistry HL · Pictures"].firstMatch
            if pictures.waitForExistence(timeout: 3) { pictures.tap() } else { XCTFail("the deck list has no Chemistry HL · Pictures") }
        } else { XCTFail("no deck picker") }
        sleep(1)
        shot("pad-picture-cards-make")
        let add = el("pc-add")
        XCTAssertTrue(add.waitForExistence(timeout: 3) && add.isEnabled, "no Add")
        add.tap()
        XCTAssertTrue(picture.waitForNonExistence(timeout: 10), "Add didn't close the sheet")

        // Study › Chemistry HL › Pictures: the review
        // the board's own Sidebar shows the notebooks, not the app's rows: close the board (BoardBar "Close the board")
        let close = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the board has no Close the board")
        close.tap()
        sleep(2)
        let study = el("sidebar-Study")
        if !study.waitForExistence(timeout: 5) {
            for name in ["ToggleSidebar", "Show Sidebar"] where !study.exists {
                let b = app.buttons[name].firstMatch
                if b.exists && b.isHittable { b.tap(); sleep(2) }
            }
        }
        // the sidebar comes back scrolled down to the board's notebook; Study is near its top
        let list = app.collectionViews["Sidebar"].firstMatch
        for _ in 0..<6 where !(study.exists && study.isHittable) && list.exists {
            list.swipeDown()
            sleep(1)
        }
        XCTAssertTrue(study.waitForExistence(timeout: 8), "no Study row")
        study.tap()
        sleep(2)
        let page = el("study-page-chemistry-hl")
        XCTAssertTrue(page.waitForExistence(timeout: 8), "no Study page for Chemistry HL")
        page.tap()
        sleep(2)
        let row = app.staticTexts["Pictures"].firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(row.exists, "no Pictures deck on the Study page")
        row.tap()
        sleep(2)
        let start = app.buttons.matching(NSPredicate(format: "identifier == 'deck-review' AND label == 'Review 2'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 8), "the deck doesn't offer its 2 new cards")
        start.tap()
        XCTAssertTrue(el("review-picture").waitForExistence(timeout: 10), "the review doesn't show the picture")
        XCTAssertTrue(el("picture-part-asked").exists, "the asked part isn't marked")
        sleep(1)
        shot("pad-picture-cards-ask")
        app.buttons["Show answer"].firstMatch.tap()
        XCTAssertTrue(el("picture-part-open").waitForExistence(timeout: 5), "Show answer didn't uncover the part")
        sleep(1)
        shot("pad-picture-cards-shown")
    }
}
