// covers: Sources/Study/{ClassReview,ReviewView,CardAsked,CardAbout,StudyWeekCards,StudyLibrary,CardDemo}.swift, Sources/Shell/{ClassBand,SubjectPage}.swift, NC/{StudySession,CardRound}.swift
import XCTest

/// Reviewing a whole class on the iPhone (ClassReviewTests' twin): from the class's Home and from Study, over both decks with cards
/// due. Screenshots "class-review-phone-…".
final class ClassReviewPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    func testEveryDeckInOneRound() {
        app.openDueClass(["-NexusTestDark"])
        tableShot("class-review-phone-home-dark")
        app.startClassReview()
        tableShot("class-review-phone-dark-first")
        app.acrossTheDecks { self.tableShot("class-review-phone-dark-second") }
        app.finishClassReview()
        tableShot("class-review-phone-dark-end")
        app.nothingIsDueAfter()
        tableShot("class-review-phone-home-dark-after")
    }

    func testFromStudyInLight() {
        app.openDueClass()
        app.startClassReview()
        tableShot("class-review-phone-light")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.el("review-card").waitForNonExistence(timeout: 8), "the review didn't close")
        app.reviewFromStudy { self.tableShot("class-review-phone-study-light") }
    }
}
