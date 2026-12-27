// covers: Sources/Cards/**, Sources/Common/TestHooks+CardLibrary.swift, Sources/Boards/CardEditor.swift, Sources/Boards/SourceCard{Face,Player}.swift, NC/{CardProps,CardLibrary}.swift
import XCTest

/// A card's own page on the iPhone (CardPageTests' cards), in one column, and from a board. Screenshots "card-page-phone-…".
final class CardPagePhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's page") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func open(_ more: [String]) {
        app.launchArguments = ["-NexusTestCardLibrary"] + more
        app.launch()
    }

    func testPage() {
        open(["-NexusTestCard", "lib-kuhn-book"])
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 40), "the card's page didn't open")
        shot("card-page-phone-light")
        let status = app.buttons["prop-open-Status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10), "no Status")
        status.tap()
        let read = app.buttons.matching(NSPredicate(format: "identifier == 'choice-row' AND label == 'Read'")).firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 8), "the choices didn't open")
        shot("card-page-phone-choices")
        read.tap()
        XCTAssertTrue(app.buttons["Status: Read"].firstMatch.waitForExistence(timeout: 10), "the choice isn't the value")
        for _ in 0..<5 where !app.buttons["card-put-on"].firstMatch.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.75)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.25)))
        }
        XCTAssertTrue(app.buttons["card-put-on"].firstMatch.exists, "no boards under the words")
        shot("card-page-phone-facts")
    }

    func testDark() {
        open(["-NexusTestCard", "lib-kuhn-book", "-NexusTestDark"])
        XCTAssertTrue(any("card-title").waitForExistence(timeout: 40), "the card's page didn't open")
        shot("card-page-phone-dark")
    }

    func testFromABoard() {
        open(["-NexusTestCardBoard"])
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH 'The Structure'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 40), "the board opened without its card")
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        if !hand.isSelected { hand.tap() }
        card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22)).press(forDuration: 1)
        // (a row of this menu is a menu item, not a button)
        let row = app.descendants(matching: .any)["card-open"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "a card's menu has no Open the card")
        row.tap()
        XCTAssertTrue(app.buttons["card-tag-Book"].firstMatch.waitForExistence(timeout: 15), "the card's page didn't open over the board")
        shot("card-page-phone-from-board")
        app.buttons["card-page-done"].firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Done didn't go back to the board")
    }
}
