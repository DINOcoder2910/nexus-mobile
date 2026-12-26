// covers: Sources/Boards/BoardCardView.swift, Sources/Boards/BoardController+Cards.swift, Sources/Boards/BoardController+CardMenu.swift, Sources/Boards/CardEditor.swift, Sources/Boards/CardPicker.swift, NC/BoardCards.swift, NC/BoardCardTouch.swift, NC/CardCalls.swift
import XCTest

/// Cards on boards on the iPhone (BoardCardsPadTests' boards, in one column): the editor and the picker are sheets. The finger draws on
/// an iPhone's board, so the hand is picked first.
final class BoardCardsPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's board") }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func card(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH %@", title)).firstMatch
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'Electrons move'"), evaluatedWith: card("Redox"))], timeout: 15)
        let hand = app.buttons["phone-tool-hand"].firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
        hand.tap()
    }

    func testOpenAndChangeACard() {
        open()
        shot("phone-cards-board")
        let at = card("Redox").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 22))
        at.tap()
        sleep(1)
        at.tap()
        let title = app.textFields["card-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "a tap on the picked card didn't open it")
        title.tap()
        title.typeText(" again")
        shot("phone-cards-editing")
        app.buttons["card-edit-done"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 6), "Done didn't close the card")
        XCTAssertTrue(card("Redox again").waitForExistence(timeout: 10), "the new title isn't on the card")
    }

    func testANewCardInTheDark() {
        open(["-NexusTestDark"])
        shot("phone-cards-dark")
        let add = app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "the board has no Insert")
        add.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Card'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Card")
        row.tap()
        let find = app.textFields["card-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "the picker didn't open")
        shot("phone-cards-picker")
        find.typeText("Electrolysis")
        app.descendants(matching: .any)["card-new"].firstMatch.tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForExistence(timeout: 10), "the new card didn't open for typing")
        shot("phone-cards-new")
        app.buttons["card-edit-done"].firstMatch.tap()
        XCTAssertTrue(card("Electrolysis").waitForExistence(timeout: 8), "the new card isn't on the board")
    }
}
