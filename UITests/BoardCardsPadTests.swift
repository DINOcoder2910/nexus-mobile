// covers: Sources/Boards/BoardCardView.swift, Sources/Boards/BoardController+Cards.swift, Sources/Boards/BoardController+CardMenu.swift, Sources/Boards/CardEditor.swift, Sources/Boards/CardPicker.swift, NC/BoardCards.swift, NC/BoardCardTouch.swift, NC/CardCalls.swift
import XCTest

/// Cards on boards on the iPad: notes of the Brain shown on a board. On the two boards of `-NexusTestCards`
/// (Sources/Common/TestHooks+Cards.swift). The screenshots ("pad-cards-…") are in the ui-check log.
final class BoardCardsPadTests: XCTestCase {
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

    func card(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH %@", title)).firstMatch
    }

    /// A finger on a card, `x` and `y` points in from its top left corner (the board itself takes the touch, not the spoken element).
    func touch(_ c: XCUIElement, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        c.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func open(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestCards"] + more
        app.launch()
        XCTAssertTrue(card("Redox").waitForExistence(timeout: 40), "the board opened without its cards")
        let read = NSPredicate(format: "label CONTAINS 'Electrons move'")
        wait(for: [expectation(for: read, evaluatedWith: card("Redox"))], timeout: 15)
        // on both boards: counted after the notes
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'On 2 boards'"), evaluatedWith: card("Oxidation states"))], timeout: 15)
    }

    /// Touch and hold, then a row of the menu.
    func hold(_ c: XCUIElement, _ row: String) {
        touch(c, 40, 24).press(forDuration: 0.9)
        let b = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", row)).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 6), "the card's menu has no \(row)")
        b.tap()
    }

    func testTheCardsAndATick() {
        open()
        XCTAssertTrue(card("Winkler method").exists)
        XCTAssertEqual(card("Winkler method").value as? String, "Folded")
        shot("pad-cards-board")
        // the third checkbox: Add H+ for the hydrogen (under the title, a line is about 22 points high)
        let half = card("Half equations")
        XCTAssertEqual(half.value as? String, "2 of 4 done")
        touch(half, 24, 95).tap()
        wait(for: [expectation(for: NSPredicate(format: "value == '3 of 4 done'"), evaluatedWith: half)], timeout: 8)
        shot("pad-cards-ticked")
        // folded and unfolded, and another colour
        hold(card("Redox"), "Fold to its title")
        wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'Folded'"), evaluatedWith: card("Redox"))], timeout: 6)
        hold(card("Redox"), "Unfold")
        hold(card("Redox"), "Colour…")
        let blue = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Blue'")).firstMatch
        XCTAssertTrue(blue.waitForExistence(timeout: 6), "no colours")
        shot("pad-cards-colours")
        blue.tap()
        sleep(1)
        shot("pad-cards-blue")
    }

    func testChangeWordsAndSeeThemOnTheOtherBoard() {
        open()
        let states = card("Oxidation states")
        touch(states, 40, 24).tap()
        sleep(1)
        touch(states, 40, 24).tap()
        let title = app.textFields["card-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "a tap on the picked card didn't open it")
        title.tap()
        title.typeText(" again")
        shot("pad-cards-editing")
        app.descendants(matching: .any)["card-dot-green"].firstMatch.tap()
        app.descendants(matching: .any)["card-edit-close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "a tap beside the card didn't close it")
        let renamed = card("Oxidation states again")
        XCTAssertTrue(renamed.waitForExistence(timeout: 10), "the new title isn't on the card")
        // "On 2 boards", under the card
        renamed.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 40, dy: 14)).tap()
        let paper = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paper 2 revision'")).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 8), "its boards aren't listed")
        shot("pad-cards-boards")
        paper.tap()
        XCTAssertTrue(card("Half equations").waitForNonExistence(timeout: 10), "the other board didn't open")
        XCTAssertTrue(card("Oxidation states again").waitForExistence(timeout: 15), "the other board has the old title")
        shot("pad-cards-second-board")
    }

    func testANewCardFromTheKeyboardsWords() {
        open()
        let more = app.buttons.matching(NSPredicate(format: "label == 'Insert'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 8), "the board has no Insert")
        more.tap()
        let row = app.buttons.matching(NSPredicate(format: "label == 'Card'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Insert has no Card")
        row.tap()
        let find = app.textFields["card-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "the picker didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["card-row"].firstMatch.waitForExistence(timeout: 10), "the picker lists no cards")
        shot("pad-cards-picker")
        find.typeText("Electrolysis")
        let new = app.descendants(matching: .any)["card-new"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        new.tap()
        XCTAssertTrue(app.textFields["card-title"].firstMatch.waitForExistence(timeout: 10), "the new card didn't open for typing")
        shot("pad-cards-new")
        app.descendants(matching: .any)["card-edit-close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        XCTAssertTrue(card("Electrolysis").waitForExistence(timeout: 8), "the new card isn't on the board")
    }

    func testDarkAndItsSource() {
        open(["-NexusTestDark"])
        shot("pad-cards-dark")
        // "Topic 9 Redox, page 3" is the start of the foot's row
        card("Redox").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 60, dy: -21)).tap()
        sleep(3)
        shot("pad-cards-source")
    }
}
