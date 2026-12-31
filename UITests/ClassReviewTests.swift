// covers: Sources/Study/{ClassReview,ReviewView,CardAsked,CardAbout,StudyWeekCards,StudyLibrary,CardDemo}.swift, Sources/Shell/{ClassBand,SubjectPage}.swift, NC/{StudySession,CardRound}.swift
import XCTest

/// Reviewing a whole class on the iPad (Dec 31 2026): "5 cards due" on Chemistry's Home goes over both decks with cards due, two then
/// three, with one that can't be read between them. ClassReviewPhoneTests is its iPhone twin. Screenshots "class-review-pad-…".
final class ClassReviewTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    func testEveryDeckInOneRound() {
        app.openDueClass(["-NexusTestDark"])
        tableShot("class-review-pad-home-dark")
        app.startClassReview()
        tableShot("class-review-pad-dark-first")
        app.acrossTheDecks { self.tableShot("class-review-pad-dark-second") }
        app.finishClassReview()
        tableShot("class-review-pad-dark-end")
        app.nothingIsDueAfter()
        tableShot("class-review-pad-home-dark-after")
    }

    func testFromStudyInLight() {
        app.openDueClass()
        app.startClassReview()
        tableShot("class-review-pad-light")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.el("review-card").waitForNonExistence(timeout: 8), "the review didn't close")
        app.reviewFromStudy { self.tableShot("class-review-pad-study-light") }
    }
}

extension XCUIApplication {
    /// Chemistry's Home with two cards due in Acids and bases and three in Rates and equilibrium
    func openDueClass(_ more: [String] = []) {
        launchForTables(["-NexusTestDecks", "-NexusTestDueTwice", "-NexusTestFresh", UUID().uuidString] + more)
        XCTAssertTrue(goStraight(to: "subject?class=chemistry-hl", until: el("home-tools")), "Chemistry HL's Home didn't open")
        XCTAssertTrue(buttons["home-review"].firstMatch.waitForExistence(timeout: 15), "no cards due on the class's Home")
        sleep(1)
    }

    /// The round is as long as the button says, and starts in the first deck.
    func startClassReview() {
        let due = buttons["home-review"].firstMatch
        XCTAssertTrue(due.label.contains("5 cards due"), "the button: \(due.label)")
        due.tap()
        checkFirstCard()
    }

    func checkFirstCard() {
        XCTAssertTrue(buttons["review-show"].firstMatch.waitForExistence(timeout: 10), "the review didn't open")
        XCTAssertTrue(el("review-left").label.hasPrefix("1 of 5"), "the count: \(el("review-left").label)")
        XCTAssertTrue(el("review-meta").label.hasPrefix("Acids and bases"), "the card's deck: \(el("review-meta").label)")
        sleep(1)
    }

    private func grade(_ id: String, then left: String) {
        buttons["review-show"].firstMatch.tap()
        let g = buttons[id].firstMatch
        XCTAssertTrue(g.waitForExistence(timeout: 5), "no grades after Show answer")
        g.tap()
        XCTAssertTrue(el("review-left").waitForLabel(startsWith: left, 8), "after a grade: \(el("review-left").label), not \(left)")
    }

    /// Two grades into the second deck, Undo back into the first, and on again.
    func acrossTheDecks(_ picture: () -> Void) {
        grade("grade-easy", then: "2 of 5")
        grade("grade-easy", then: "3 of 5")
        XCTAssertTrue(el("review-meta").waitForLabel(startsWith: "Rates and equilibrium", 5), "the second deck: \(el("review-meta").label)")
        sleep(1)
        picture()
        let undo = buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(el("review-left").waitForLabel(startsWith: "2 of 5", 8), "after Undo: \(el("review-left").label)")
        XCTAssertTrue(el("review-meta").waitForLabel(startsWith: "Acids and bases", 5), "Undo didn't go back a deck: \(el("review-meta").label)")
        grade("grade-easy", then: "3 of 5")
    }

    func finishClassReview() {
        grade("grade-easy", then: "4 of 5")
        grade("grade-easy", then: "5 of 5")
        buttons["review-show"].firstMatch.tap()
        XCTAssertTrue(buttons["grade-easy"].firstMatch.waitForExistence(timeout: 5), "no grades on the last card")
        buttons["grade-easy"].firstMatch.tap()
        XCTAssertTrue(buttons["review-done"].firstMatch.waitForExistence(timeout: 8), "the round has no end")
        XCTAssertTrue(el("review-did").label.hasPrefix("5 cards in about"), "what it did: \(el("review-did").label)")
        XCTAssertTrue(el("review-did").label.contains("5 right the first time"), "what it did: \(el("review-did").label)")
        XCTAssertFalse(buttons["Review more"].exists, "more to review with nothing due")
        sleep(1)
    }

    /// Done goes back to the class, which has nothing due any more.
    func nothingIsDueAfter() {
        buttons["review-done"].firstMatch.tap()
        XCTAssertTrue(el("home-tools").waitForExistence(timeout: 8), "Done didn't go back to the class")
        XCTAssertTrue(buttons["home-review"].firstMatch.waitForNonExistence(timeout: 8), "the class still says cards are due")
        sleep(1)
    }

    /// The same round from Study's Cards this week
    func reviewFromStudy(_ picture: () -> Void) {
        XCTAssertTrue(goStraight(to: "studyPage?class=chemistry-hl", until: buttons["study-review"].firstMatch), "no Review on the class's Study")
        let review = buttons["study-review"].firstMatch
        slide(to: review)
        XCTAssertEqual(review.label, "Review 5")
        sleep(1)
        picture()
        review.tap()
        checkFirstCard()
    }
}
