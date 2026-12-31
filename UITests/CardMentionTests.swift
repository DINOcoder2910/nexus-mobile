// covers: Sources/Cards/{CardChips,CardStore}.swift, Sources/Writing/{RichEditor,RichEditor+Cards,WrittenLine,BlockStyler,MDLayoutManager}.swift, Resources/RichText/**, NC/CardNames.swift, Sources/Common/TestHooks+CardMentions.swift
import XCTest

/// A card's chip in his words, and @ for cards, on the board of `-NexusTestCardMentions` (Sources/Common/TestHooks+CardMentions.swift):
/// a card and a text block that mention a card under the name it had. Screenshots "mention-…", light and dark. CardMentionPhoneTests runs
/// the same on an iPhone.
class CardMentionTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = phone ? "phone-" + base : base
        a.lifetime = .keepAlways
        add(a)
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    var card: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'board-card' AND label BEGINSWITH 'Half equations'")).firstMatch
    }

    func launch(dark: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestCardMentions"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        XCTAssertTrue(card.waitForExistence(timeout: 40), "the board opened without its card")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS 'comes first'"), evaluatedWith: card)], timeout: 15)
        if phone {
            // a finger draws on an iPhone's board until the hand is picked (a tap on the tool in hand opens its sheet)
            let hand = app.buttons["phone-tool-hand"].firstMatch
            XCTAssertTrue(hand.waitForExistence(timeout: 8), "no hand among the tools")
            if !hand.isSelected { hand.tap() }
        } else { app.putSidebarAway() }
        sleep(1) // the titles, read when the first chip is drawn
    }

    /// The chip at the start of the text block: 260 board units under the card's top.
    var blockChip: XCUICoordinate {
        let z: CGFloat = card.frame.width / 320
        return card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40 * z, dy: 275 * z))
    }

    func look(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        shot("mention-board-\(mode)")
        blockChip.press(forDuration: 1)
        XCTAssertTrue(any("card-look-title").waitForExistence(timeout: 8), "a hold shows no look at the card")
        XCTAssertEqual(any("card-look-title").label, "Redox in one page")
        sleep(1)
        shot("mention-look-\(mode)")
        app.buttons["card-look-open"].firstMatch.tap()
        XCTAssertTrue(any("card-page").waitForExistence(timeout: 10), "Open opens no card")
        shot("mention-opened-\(mode)")
    }

    func testAHoldShowsTheCard() { look(dark: false) }
    func testAHoldShowsTheCardDark() { look(dark: true) }

    func testATapOpensTheCard() {
        launch()
        blockChip.tap()
        XCTAssertTrue(any("card-page").waitForExistence(timeout: 10), "a tap on the chip opens no card")
        app.buttons["card-sheet-done"].firstMatch.tap()
        XCTAssertTrue(any("card-page").waitForNonExistence(timeout: 8), "Done didn't close the card")
        XCTAssertTrue(card.exists, "the board is gone")
    }

    /// Typed in the block: @ finds a card, and makes one of words no card has.
    func atSign(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        // (the first tap picks the block, the second types in it: past the chip)
        let z: CGFloat = card.frame.width / 320
        let words = card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 220 * z, dy: 275 * z))
        words.tap()
        sleep(1)
        words.tap()
        let page = app.webViews.firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 20), "the block did not open")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 15)
        app.typeText("\n@oxid")
        let row = page.staticTexts["Oxidation states"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "@ finds no card")
        shot("mention-menu-\(mode)")
        // the menu is over the keyboard and its bar, whole, although the block is narrower than it
        XCTAssertTrue(row.isHittable, "the card @ found can't be tapped")
        let foot: CGFloat = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : app.frame.maxY
        XCTAssertLessThan(row.frame.maxY, foot - 44, "the menu is behind the keyboard")
        row.tap()
        sleep(1)
        XCTAssertTrue(page.staticTexts["Oxidation states"].firstMatch.exists, "no chip in the words")
        app.typeText("\n@Quantum foam")
        let new = page.staticTexts["New card “Quantum foam”"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 8), "@ offers no new card")
        shot("mention-new-\(mode)")
        new.tap()
        XCTAssertTrue(app.buttons["cards-toast-undo"].firstMatch.waitForExistence(timeout: 10), "no Undo for the new card")
        shot("mention-made-\(mode)")
    }

    func testAtFindsAndMakesCards() { atSign(dark: false) }
    func testAtFindsAndMakesCardsDark() { atSign(dark: true) }
}
