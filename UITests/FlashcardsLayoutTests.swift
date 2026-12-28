// covers: Sources/Study/{DeckView,DeckList,DeckCards,DeckAbout,DeckNow,CardParts,CardAsked,CardAbout,ReviewView,CardDemo}.swift, NC/{CardRound,CardStand,StudySession}.swift
import XCTest

/// Flashcards as redrawn on the iPad (Dec 28 2026): the class's decks, the picked deck's cards, how it is reviewed, and a round. On a
/// made-up deck beside the sample one (-NexusTestDecks). FlashcardsLayoutPhoneTests is its iPhone twin. Screenshots "cards-pad-…".
final class FlashcardsLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    func testDecksAndCards() {
        app.openDemoDeck(["-NexusTestDark"])
        XCTAssertTrue(app.el("deck-pick-acids").waitForExistence(timeout: 8), "the class's other deck isn't at the left")
        XCTAssertTrue(app.el("deck-pick-broken").label.contains("Could not be read"), "the broken deck doesn't say so")
        XCTAssertTrue(app.el("deck-days").exists, "no next two weeks")
        tableShot("cards-pad-normal-dark")
        // a card found by its words
        let find = app.textFields["deck-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "no Find a card")
        find.tap()
        find.typeText("catalyst")
        XCTAssertTrue(app.el("deck-card-moves").waitForNonExistence(timeout: 8), "Find kept a card without the word")
        XCTAssertTrue(app.el("deck-card-catalyst").exists, "Find lost the card with the word")
        // another deck tapped shows its cards
        app.el("deck-pick-acids").tap()
        XCTAssertTrue(app.el("deck-card-hx").waitForExistence(timeout: 8), "the other deck's cards didn't show")
        XCTAssertFalse(app.el("deck-card-catalyst").exists, "the first deck's cards are still there")
        app.el("deck-pick-broken").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'broken could not be read'")).firstMatch.waitForExistence(timeout: 8), "nothing says the deck can't be read")
    }

    func testDecksLightAndCompact() {
        app.openDemoDeck()
        tableShot("cards-pad-normal-light")
        app.terminate()
        app.openDemoDeck(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("cards-pad-compact-dark")
    }

    /// Upright, what is said about the deck is behind This deck.
    func testUpright() {
        XCUIDevice.shared.orientation = .portrait
        app.openDemoDeck(["-NexusTestDark"])
        tableShot("cards-pad-upright-dark")
        let about = app.buttons["deck-about-open"].firstMatch
        // (the 13-inch one has room for all three upright while its sidebar is away)
        if about.waitForExistence(timeout: 5) { about.tap() }
        XCTAssertTrue(app.el("deck-setup").waitForExistence(timeout: 8), "This deck didn't come up")
        tableShot("cards-pad-upright-dark-about")
    }

    func testReviewing() {
        app.openDemoDeck(["-NexusTestDark"])
        app.startDemoReview()
        tableShot("cards-pad-review-dark-ask")
        app.missOneCard()
        tableShot("cards-pad-review-dark-missed")
        app.buttons["review-show"].firstMatch.tap()
        XCTAssertTrue(app.buttons["grade-good"].firstMatch.waitForExistence(timeout: 5), "no grades")
        tableShot("cards-pad-review-dark-shown")
        // the first grade taken back
        app.buttons["tool-undo"].firstMatch.tap()
        XCTAssertTrue(app.el("review-left").waitForLabel(startsWith: "1 of 5", 8), "Undo didn't go back to the first: \(app.el("review-left").label)")
        app.buttons["review-show"].firstMatch.tap()
        app.buttons["grade-good"].firstMatch.tap()
        XCTAssertTrue(app.el("review-left").waitForLabel(startsWith: "2 of 5", 8), "the place didn't go on")
        app.buttons["review-finish"].firstMatch.tap()
        let did = app.el("review-did")
        XCTAssertTrue(did.waitForExistence(timeout: 8), "Finish has no end page")
        XCTAssertTrue(did.label.contains("1 right the first time"), "the end page: \(did.label)")
        tableShot("cards-pad-review-dark-end")
        app.buttons["review-done"].firstMatch.tap()
        XCTAssertTrue(app.el("deck-list").waitForExistence(timeout: 8), "Done didn't go back to the decks")
    }

    /// Choosing the answer from the side, in light.
    func testChoosing() {
        app.openDemoDeck()
        app.startDemoReview()
        let choose = app.buttons["Choose"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 8), "no Answer by at the side")
        choose.tap()
        XCTAssertTrue(app.buttons["review-choice-1"].firstMatch.waitForExistence(timeout: 8), "no choices")
        app.buttons["review-choice-1"].firstMatch.tap()
        XCTAssertTrue(app.buttons["grade-again"].firstMatch.waitForExistence(timeout: 5), "a choice brought no grades")
        tableShot("cards-pad-review-light-choice")
        app.buttons["Flip"].firstMatch.tap()
        app.buttons["grade-good"].firstMatch.tap()
        XCTAssertTrue(app.buttons["review-show"].firstMatch.waitForExistence(timeout: 8), "the next card isn't turned over")
        tableShot("cards-pad-review-light")
    }
}

extension XCUIApplication {
    /// Study, then the made-up deck Rates and equilibrium
    func openDemoDeck(_ more: [String] = []) {
        launchForTables(["-NexusTestDecks"] + more)
        let page = navigationBars["Study"].firstMatch
        XCTAssertTrue(goStraight(to: "study", until: page), "Study didn't open")
        let row = buttons["deck-row-rates"].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 {
            let lists = collectionViews.allElementsBoundByIndex
            if let list = lists.last { list.swipeUp(velocity: .slow) } else { sleep(1) }
            tries += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Study has no Rates and equilibrium")
        row.tap()
        XCTAssertTrue(el("deck-card-rise").waitForExistence(timeout: 15), "the deck's cards didn't show")
        sleep(1)
    }

    /// Review 5: the three due and the two new
    func startDemoReview() {
        let review = buttons["deck-review"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 8), "no Review")
        XCTAssertEqual(review.label, "Review 5")
        review.tap()
        XCTAssertTrue(buttons["review-show"].firstMatch.waitForExistence(timeout: 10), "the review didn't open")
        XCTAssertTrue(el("review-left").label.hasPrefix("1 of 5, about 1 minute left"), "the count: \(el("review-left").label)")
        sleep(1)
    }

    /// The grades stand where Show answer stood, and a miss counts its card once.
    func missOneCard() {
        let show = buttons["review-show"].firstMatch, stood = show.frame
        show.tap()
        let again = buttons["grade-again"].firstMatch, easy = buttons["grade-easy"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5), "no grades after Show answer")
        XCTAssertEqual(again.frame.midY, stood.midY, accuracy: 3, "the grades aren't where Show answer stood")
        XCTAssertEqual(again.frame.minX, stood.minX, accuracy: 3, "the grades start elsewhere")
        XCTAssertEqual(easy.frame.maxX, stood.maxX, accuracy: 3, "the grades end elsewhere")
        again.tap()
        XCTAssertTrue(el("review-left").waitForLabel(startsWith: "2 of 5", 8), "after a miss: \(el("review-left").label)")
        XCTAssertEqual(el("review-round").label, "1 of 5 answered")
    }
}

extension XCUIElement {
    func waitForLabel(startsWith words: String, _ timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if exists && label.hasPrefix(words) { return true }
            usleep(200_000)
        }
        return exists && label.hasPrefix(words)
    }
}
