// covers: Sources/Screens/{ShutdownSheet,DoneSky,WeekSkies,WeeklyReviewSheet,HomeSky}.swift, NC/{DoneStars,ShutdownCarry,HomeSky}.swift
import XCTest

/// The evening shutdown as a dusk sky and the week as seven small ones (Dec 23 2026) on the iPad: the stars and their names, Shut
/// down to night with what moved, Open it again, a day with nothing done, and a day of the week opened. `-NexusTestEvening` makes the
/// day and opens the sheet, `-NexusTestHomeNow` holds the sky's clock. The screenshots are "evening-…". `EveningSkyPhoneTests` runs
/// the same on the iPhone.
class EveningSkyTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    private var name1: String { Self.forPhone ? "evening-phone" : "evening" }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, "the other device's")
        continueAfterFailure = true
        if !phone { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func evening(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestEvening", "-NexusTestHomeNow", "21:41"] + more
        app.launch()
        XCTAssertTrue(el("shutdown-sky").waitForExistence(timeout: 60), "the evening shutdown isn't open")
        sleep(2)
    }

    func testTheDayBecomesNight() {
        evening()
        XCTAssertTrue(el("shutdown-intro").label.hasPrefix("6 things done today."), "the count in words: \(el("shutdown-intro").label)")
        XCTAssertEqual(app.buttons.matching(identifier: "shutdown-star").count, 6, "one star for each thing done")
        XCTAssertEqual(app.buttons.matching(identifier: "done-name").count, 6, "their names under it")
        XCTAssertTrue(el("shutdown-stays").exists, "the one due today doesn't say it stays")
        app.buttons.matching(identifier: "shutdown-star").element(boundBy: 2).tap()
        shot("\(name1)-dusk")

        app.buttons["shutdown-close"].firstMatch.tap()
        XCTAssertTrue(el("shutdown-closed").waitForExistence(timeout: 8), "the sky didn't turn to night")
        XCTAssertEqual(el("shutdown-title").label, "The day is closed")
        XCTAssertTrue(el("shutdown-closed").label.contains("9:41pm"), "when it was closed: \(el("shutdown-closed").label)")
        XCTAssertTrue(el("shutdown-intro").label.contains("omorrow"), "how tomorrow starts: \(el("shutdown-intro").label)")
        sleep(1)
        shot("\(name1)-night")

        app.buttons["shutdown-undo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shutdown-close"].firstMatch.waitForExistence(timeout: 8), "Undo didn't open the day again")
        // without the moves: the box unticked, the day closes and nothing leaves today
        app.buttons["shutdown-carry"].firstMatch.tap()
        app.buttons["shutdown-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shutdown-reopen"].firstMatch.waitForExistence(timeout: 8), "no Open it again")
        XCTAssertFalse(app.buttons["shutdown-undo"].exists, "something moved though he said not to")
        app.buttons["shutdown-reopen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shutdown-close"].firstMatch.waitForExistence(timeout: 8), "Open it again didn't open the day")
    }

    func testNothingDone() {
        evening(["-NexusTestEveningNone", "-NexusTestDark"])
        XCTAssertTrue(el("shutdown-none").waitForExistence(timeout: 5), "a day with nothing done says nothing")
        XCTAssertFalse(app.buttons["shutdown-star"].exists, "a star for nothing")
        shot("\(name1)-nothing-done")
    }

    func testTheWeekAsSevenSkies() {
        evening()
        app.buttons["shutdown-review"].firstMatch.tap()
        XCTAssertTrue(el("review-sum").waitForExistence(timeout: 20), "the Weekly review didn't open")
        let skies = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review-sky-2'"))
        XCTAssertEqual(skies.count, 7, "seven skies")
        sleep(1)
        shot("\(name1)-week")
        let today = skies.matching(NSPredicate(format: "label CONTAINS '6 done'")).firstMatch
        XCTAssertTrue(today.exists, "today's sky doesn't say its six")
        today.tap()
        XCTAssertTrue(el("review-sky-day").waitForExistence(timeout: 5), "the day didn't open under the skies")
        XCTAssertTrue(app.buttons["Done: Water the plants"].firstMatch.exists, "the day doesn't name what was done")
        shot("\(name1)-week-day")
        XCTAssertTrue(el("review-days").exists, "no load by day for next week")
        app.buttons["review-done-button"].firstMatch.tap()
    }
}

/// The same on the iPhone.
final class EveningSkyPhoneTests: EveningSkyTests {
    override class var forPhone: Bool { true }
}
