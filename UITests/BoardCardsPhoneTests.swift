// covers: Sources/Boards/BoardCardView.swift, Sources/Boards/BoardController+Cards.swift, Sources/Boards/BoardController+CardMenu.swift, Sources/Boards/CardEditor.swift, Sources/Boards/CardPicker.swift, Sources/Boards/BoardController+CardMove.swift, Sources/Boards/CardsPanel.swift, NC/BoardCardMove.swift, NC/BoardCards.swift, NC/BoardCardTouch.swift, NC/CardCalls.swift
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
        // (the tool is kept from the test before; a tap on the one in hand opens its sheet over the board)
        if !hand.isSelected { hand.tap() }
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

    /// A finger that moves at once scrolls; one that rests first takes the card with it, and it stays in line with the one above.
    func testScrolledThenPickedUp() {
        open()
        let start: CGRect = card("Oxidation states").frame
        let on = card("Oxidation states").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 120, dy: 22))
        on.press(forDuration: 0.02, thenDragTo: on.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .default, thenHoldForDuration: 0.3)
        sleep(1)
        let above: CGRect = card("Redox").frame, was: CGRect = card("Oxidation states").frame
        XCTAssertLessThan(was.minY, start.minY - 30, "the board didn't scroll under a finger that started on a card")
        let from = card("Oxidation states").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 120, dy: 22))
        from.press(forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: 3, dy: 70)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        let now: CGRect = card("Oxidation states").frame
        XCTAssertGreaterThan(now.minY - card("Redox").frame.minY, was.minY - above.minY + 40, "a finger that rested first didn't move the card")
        XCTAssertEqual(now.minX, card("Redox").frame.minX, accuracy: 1, "it isn't in line with the card above")
        shot("phone-cards-moved")
    }

    func testTheCardsSheet() {
        open()
        let more = app.buttons.matching(NSPredicate(format: "label == 'More'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8), "the board has no ⋯")
        more.tap()
        let cards = app.buttons.matching(NSPredicate(format: "identifier == 'cards-panel' OR label == 'Cards'")).firstMatch
        for _ in 0..<4 where !(cards.waitForExistence(timeout: 2) && cards.isHittable) {
            let mid = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
            mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 0, dy: -160)))
        }
        cards.tap()
        let find = app.textFields["cards-panel-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "Cards didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["cards-panel-row"].firstMatch.waitForExistence(timeout: 10), "it lists no cards")
        shot("phone-cards-sheet")
        find.tap()
        find.typeText("Winkler")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'cards-panel-row' AND label BEGINSWITH 'Winkler'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "it doesn't find the card")
        row.tap()
        XCTAssertTrue(find.waitForNonExistence(timeout: 6), "the sheet stayed over the board")
        let placed = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH 'Winkler' AND value != 'Folded'")).firstMatch
        XCTAssertTrue(placed.waitForExistence(timeout: 8), "the card didn't land on the board")
        shot("phone-cards-placed")
    }
}
