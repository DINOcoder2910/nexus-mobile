// covers: Sources/Screens/{WeeklyReviewSheet,WeekReviewParts,WeekReviewNext,WeekReviewNote,WeekReviewCard,WeekSkies,DayPick}.swift, NC/{WeekLook,DayPut}.swift
import XCTest

/// The Weekly review redrawn (Dec 28 2026) on the iPad: a sky pressed lists its day, a slipped task gets a day he picks, All to tomorrow
/// with one Undo, the Report card, and the arrow to the week before. `-NexusTestEvening -NexusTestWeekSlips` makes the week, three
/// tasks slipped from yesterday. The screenshots are "week-review-…". `WeekReviewPhoneTests` runs the same on the iPhone.
class WeekReviewTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    private var pic: String { Self.forPhone ? "week-review-phone" : "week-review" }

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

    /// Up the page until it can be pressed: a drag over the middle, so it moves the page and not one row.
    func reach(_ e: XCUIElement, _ why: String) {
        var drags = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && drags < 10 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            drags += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func waitGone(_ e: XCUIElement, _ why: String) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, why)
    }

    func review(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestEvening", "-NexusTestWeekSlips", "-NexusTestHomeNow", "21:41", "-NexusTestLongToast"] + more
        app.launch()
        let into = app.buttons["shutdown-review"].firstMatch
        XCTAssertTrue(into.waitForExistence(timeout: 60), "the evening shutdown isn't open")
        reach(into, "no Weekly review in the evening shutdown")
        into.tap()
        XCTAssertTrue(el("review-skies").waitForExistence(timeout: 20), "the Weekly review didn't open")
        sleep(1)
    }

    /// The task's own row among what slipped.
    private func row(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "review-slip").containing(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func testTheWeek() {
        review(["-NexusTestDark"])
        shot("\(pic)-dark")

        // a sky pressed lists its day, pressed again it is gone
        let skies = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review-sky-2'"))
        XCTAssertEqual(skies.count, 7, "seven skies")
        let today = skies.matching(NSPredicate(format: "label CONTAINS '6 done'")).firstMatch
        XCTAssertTrue(today.exists, "today's sky doesn't say its six")
        today.tap()
        XCTAssertTrue(app.buttons["Done: Water the plants"].firstMatch.waitForExistence(timeout: 5), "the day doesn't list what was done")
        shot("\(pic)-day")
        today.tap()
        waitGone(el("review-sky-day"), "the day stays open")

        // Pick: a day by name
        let first = row("Comparative essay outline")
        let pick = first.buttons["review-pick"].firstMatch
        reach(pick, "no Pick on what slipped")
        pick.tap()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE d"
        let day = app.buttons[f.string(from: Date().addingTimeInterval(3 * 86_400))].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "Pick doesn't offer the coming days")
        day.tap()
        waitGone(first, "the picked one still stands among what slipped")

        // All to tomorrow, and one Undo for all of it
        let second = row("Hand back the calculator"), third = row("Spanish vocab list 3")
        XCTAssertTrue(second.waitForExistence(timeout: 5) && third.exists, "the other two aren't there")
        let all = app.buttons["review-all-tomorrow"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no All to tomorrow")
        // (the drag down to Pick may have taken the head off the top)
        if !all.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))) }
        all.tap()
        waitGone(second, "All to tomorrow left one")
        waitGone(third, "All to tomorrow left one")
        shot("\(pic)-all-tomorrow")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo in the review")
        // (the shutdown behind it showed the same bar, and a tap on that Undo did nothing)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "undo-bar-words").count, 1, "the same Undo bar stands behind the review too")
        undo.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 10), "Undo didn't bring the first back")
        XCTAssertTrue(third.waitForExistence(timeout: 5), "one Undo didn't bring both back")
    }

    func testCompact() {
        review(["-NexusTestDark", "-NexusTestLayoutCompact"])
        shot("\(pic)-compact-dark")
        el("review-tab-card").tap()
        XCTAssertTrue(el("review-sum").waitForExistence(timeout: 10), "the Report card didn't open")
        shot("\(pic)-compact-card-dark")
    }

    func testTheReportCardAndTheWeekBefore() {
        review()
        shot("\(pic)-light")
        el("review-tab-card").tap()
        XCTAssertTrue(el("review-sum").waitForExistence(timeout: 10), "the Report card didn't open")
        shot("\(pic)-card")
        el("review-tab-week").tap()
        XCTAssertTrue(el("review-skies").waitForExistence(timeout: 5), "The week didn't come back")

        let name = el("review-week-name")
        XCTAssertTrue(name.exists, "the bar doesn't say which week")
        let was = name.label
        XCTAssertFalse(app.buttons["review-week-next"].firstMatch.isEnabled, "an arrow to a week to come")
        app.buttons["review-week-back"].firstMatch.tap()
        // the shipped backend may be older than the arrows: then this week stays, with one plain line
        let notice = el("review-week-notice")
        var waited = 0
        while !notice.exists && name.label == was && waited < 20 { usleep(500_000); waited += 1 }
        if notice.exists {
            XCTAssertEqual(name.label, was, "this week under another week's name")
        } else {
            XCTAssertNotEqual(name.label, was, "the arrow did nothing")
            XCTAssertFalse(el("review-tab-card").exists, "a Report card for a week gone by")
            XCTAssertFalse(el("review-slipped").exists, "what slipped, on a week gone by")
            XCTAssertTrue(app.buttons["review-week-next"].firstMatch.isEnabled, "no way back to this week")
        }
        shot("\(pic)-week-before")
        app.buttons["review-done-button"].firstMatch.tap()
        waitGone(el("review-skies"), "Done didn't close the review")
    }
}

/// The same on the iPhone.
final class WeekReviewPhoneTests: WeekReviewTests {
    override class var forPhone: Bool { true }
}
