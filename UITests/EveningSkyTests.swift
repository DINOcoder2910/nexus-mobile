// covers: Sources/Screens/{ShutdownSheet,EveningParts,DayPick,DoneSky,WeekSkies,WeeklyReviewSheet,HomeSky}.swift, NC/{DoneStars,ShutdownCarry,EveningPlan,DayPut,HomeSky}.swift
import XCTest

/// The evening shutdown as a dusk sky and the week as seven small ones (Dec 23 2026) on the iPad: the stars and their names, Close
/// the day to night with what moved, Open it again, where each open task goes (Today, Tomorrow, Pick) with its Undo, a day with nothing done, and a day of the week opened. `-NexusTestEvening` makes the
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
        XCTAssertEqual(app.buttons.matching(identifier: "done-name").count, 6, "their names in Done today")
        if Self.forPhone {
            XCTAssertLessThan(el("shutdown-sky").frame.height, app.windows.firstMatch.frame.height * 0.42, "the sky takes too much of the screen")
        }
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
        app.buttons["shutdown-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shutdown-reopen"].firstMatch.waitForExistence(timeout: 8), "no Open it again")
        app.buttons["shutdown-reopen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shutdown-close"].firstMatch.waitForExistence(timeout: 8), "Open it again didn't open the day")
    }

    /// scrolls the sheet until it can be pressed (`up`: towards the sky)
    func reach(_ e: XCUIElement, up: Bool = false, _ why: String) {
        let page = app.scrollViews.containing(.any, identifier: "shutdown-sky").firstMatch
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 12 {
            if up { page.swipeDown(velocity: .slow) } else { page.swipeUp(velocity: .slow) }
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func labelled(_ format: String, _ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label \(format) %@", words)).firstMatch
    }

    /// Every open task has its choice already set; nothing moves until Close the day, and one Undo takes all of it back.
    func testWhereEachGoes() {
        evening(["-NexusTestEveningSlip", "-NexusTestDark"])
        XCTAssertTrue(app.buttons["Today: Integration worksheet"].firstMatch.isSelected, "what is due today doesn't stay on today")
        let tomorrow = app.buttons["Tomorrow: Conjugation drill"].firstMatch
        XCTAssertTrue(tomorrow.isSelected, "the rest isn't set to tomorrow")
        XCTAssertTrue(app.buttons["Tomorrow: Titration lab write-up"].firstMatch.isSelected, "a short task from yesterday isn't set to tomorrow")
        let sent = labelled("CONTAINS", "Conjugation drill, from today")
        XCTAssertTrue(sent.exists, "tomorrow doesn't show what tonight sends there")
        shot("\(name1)-choices")

        // Pick a day: the button says it, and tomorrow no longer has it
        let pick = app.buttons["Pick a day: Conjugation drill"].firstMatch
        reach(pick, "no Pick on the task")
        pick.tap()
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-day-'")).element(boundBy: 1)
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Pick has no days")
        shot("\(name1)-pick")
        day.tap()
        let picked = labelled("ENDSWITH", ", picked: Conjugation drill")
        XCTAssertTrue(picked.waitForExistence(timeout: 5), "Pick doesn't say the day")
        XCTAssertTrue(sent.waitForNonExistence(timeout: 5), "tomorrow still has what goes to another day")
        XCTAssertFalse(tomorrow.isSelected, "two choices at once")

        // from an earlier day: it can wait where it is
        let old = app.buttons["Pick a day: Titration lab write-up"].firstMatch
        reach(old, "no Pick on the task from yesterday")
        old.tap()
        let wait = app.buttons["Leave it where it is"].firstMatch
        XCTAssertTrue(wait.waitForExistence(timeout: 5), "a task from yesterday can't be left where it is")
        wait.tap()
        XCTAssertTrue(app.buttons["Waits, picked: Titration lab write-up"].firstMatch.waitForExistence(timeout: 5), "Pick doesn't say it waits")
        XCTAssertFalse(app.buttons["shutdown-undo"].exists, "something moved before the day was closed")
        shot("\(name1)-chosen")

        let close = app.buttons["shutdown-close"].firstMatch
        reach(close, up: true, "no Close the day")
        close.tap()
        XCTAssertTrue(el("shutdown-closed").waitForExistence(timeout: 8), "the day didn't close")
        XCTAssertTrue(picked.waitForNonExistence(timeout: 5), "the task didn't go to its day")
        XCTAssertFalse(tomorrow.exists, "the task is still open today")
        XCTAssertTrue(app.buttons["Waits, picked: Titration lab write-up"].firstMatch.exists, "what waits was moved")
        sleep(1)
        shot("\(name1)-closed")

        let undo = app.buttons["shutdown-undo"].firstMatch
        reach(undo, up: true, "no Undo on the closed day")
        undo.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 8), "Undo didn't open the day again")
        XCTAssertTrue(picked.waitForExistence(timeout: 5), "Undo didn't bring the task back, with his choice")
        XCTAssertFalse(app.buttons["shutdown-undo"].exists, "Undo is still offered")
    }

    func testNothingDone() {
        evening(["-NexusTestEveningNone", "-NexusTestDark"])
        XCTAssertTrue(el("shutdown-none").waitForExistence(timeout: 5), "a day with nothing done says nothing")
        XCTAssertFalse(app.buttons["shutdown-star"].exists, "a star for nothing")
        shot("\(name1)-nothing-done")
    }

    func testCompact() {
        evening(["-NexusTestDark", "-NexusTestLayoutCompact"])
        XCTAssertTrue(app.buttons["shutdown-close"].firstMatch.exists, "no Close the day in Compact")
        shot("\(name1)-compact-dark")
    }

    func testTheWeekAsSevenSkies() {
        evening()
        app.buttons["shutdown-review"].firstMatch.tap()
        XCTAssertTrue(el("review-skies").waitForExistence(timeout: 20), "the Weekly review didn't open")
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
