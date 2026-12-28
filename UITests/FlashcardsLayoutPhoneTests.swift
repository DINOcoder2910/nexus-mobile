// covers: Sources/Study/{DeckView,DeckList,DeckCards,DeckAbout,DeckNow,CardParts,CardAsked,CardAbout,ReviewView,CardDemo}.swift, NC/{CardRound,CardStand,StudySession}.swift
import XCTest

/// Flashcards as redrawn on the iPhone (FlashcardsLayoutTests' twin): the deck he opened with Review at its foot, the class's other
/// decks behind its title, This deck as a sheet, and a round. Screenshots "cards-phone-…".
final class FlashcardsLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    func testADeckAndTheOthers() {
        app.openDemoDeck(["-NexusTestDark"])
        XCTAssertTrue(app.buttons["deck-review"].firstMatch.isHittable, "Review isn't at the foot")
        tableShot("cards-phone-normal-dark")
        app.buttons["deck-about-open"].firstMatch.tap()
        XCTAssertTrue(app.el("deck-setup").waitForExistence(timeout: 8), "This deck didn't come up")
        tableShot("cards-phone-normal-dark-about")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.el("deck-setup").waitForNonExistence(timeout: 8), "This deck didn't go")
        // the class's other decks from the title
        app.buttons["deck-switch"].firstMatch.tap()
        let other = app.buttons["deck-pick-acids"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 8), "the title has no other decks")
        sleep(1)
        tableShot("cards-phone-normal-dark-decks")
        other.tap()
        XCTAssertTrue(app.el("deck-card-hx").waitForExistence(timeout: 8), "the other deck's cards didn't show")
        XCTAssertTrue(app.el("deck-list").waitForNonExistence(timeout: 8), "the decks stayed up")
        // Back goes where he came from, not to the first deck
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Study"].firstMatch.waitForExistence(timeout: 8), "Back didn't go to Study")
    }

    func testReviewing() {
        app.openDemoDeck(["-NexusTestDark"])
        app.startDemoReview()
        tableShot("cards-phone-review-dark-ask")
        app.missOneCard()
        app.buttons["review-show"].firstMatch.tap()
        XCTAssertTrue(app.buttons["grade-good"].firstMatch.waitForExistence(timeout: 5), "no grades")
        tableShot("cards-phone-review-dark-shown")
        app.buttons["review-about-open"].firstMatch.tap()
        XCTAssertTrue(app.buttons["review-ask"].firstMatch.waitForExistence(timeout: 8), "This card didn't come up")
        sleep(1)
        tableShot("cards-phone-review-dark-about")
    }

    func testLightAndCompact() {
        app.openDemoDeck()
        tableShot("cards-phone-normal-light")
        app.startDemoReview()
        tableShot("cards-phone-review-light")
        app.terminate()
        app.openDemoDeck(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("cards-phone-compact-dark")
    }
}
