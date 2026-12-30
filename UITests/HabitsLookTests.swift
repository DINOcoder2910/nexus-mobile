// covers: Sources/Habits/*.swift, NC/{HabitBoard,HabitDraft,HabitPicture}.swift
import XCTest

/// What Habits draws and what a press does (its layout and the open habit: HabitsLayoutTests): today's rings, twelve weeks and the nights on a clock, on five weeks of made habits
/// (`-NexusTestHabits`, `-NexusTestManyHabits`). Screenshots are "habits-look-…" (iPad) and "phone-habits-look-…" (iPhone).
class HabitsLookTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-habits-look-" : "habits-look-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func open(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestHabits"] + more
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("habits")
        let row = app.buttons["go-p-habits"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list Habits")
        row.tap()
        XCTAssertTrue(app.buttons["habit-press-water"].firstMatch.waitForExistence(timeout: 20), "Habits has no Drink water ring")
        sleep(1)
    }

    func waitLabel(_ e: XCUIElement, _ words: String, _ why: String) {
        let x = expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 10), .completed, why + " (\(e.exists ? e.label : "not there"))")
    }

    /// Swipes the page until `e` can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 1) && e.isHittable) && swipes < 10 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// A press counts one more, Undo takes it back, ⋯ has one less, a rest day and Change.
    func testTodaysRings() {
        open()
        shot("today")
        XCTAssertTrue(el("habits-lede").label.contains("of 6 done today"), "the bar's line: \(el("habits-lede").label)")
        XCTAssertTrue(el("habit-press-phone").label.contains("kept so far"), "Phone in bed isn't kept so far")
        app.buttons["habit-press-water"].firstMatch.tap()
        waitLabel(el("habit-sub-water"), "6 of 8 glasses", "a press is one more glass")
        let undo = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after a press")
        undo.tap()
        waitLabel(el("habit-sub-water"), "5 of 8 glasses", "Undo didn't take the glass back")
        el("habit-more-water").tap()
        let less = app.buttons["habit-less-water"].firstMatch
        XCTAssertTrue(less.waitForExistence(timeout: 5), "⋯ has no One less")
        shot("menu")
        less.tap()
        waitLabel(el("habit-sub-water"), "4 of 8 glasses", "One less didn't")
        el("habit-more-stretch").tap()
        app.buttons["habit-skip-stretch"].firstMatch.tap()
        waitLabel(el("habit-sub-stretch"), "rest day", "Rest day today didn't")
        let run = el("habit-press-run")
        reach(run, "no Run ring")
        run.tap()
        let add = app.buttons["habit-add-30"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the Run ring doesn't ask how long")
        add.tap()
        waitLabel(el("habit-sub-run"), "30m of 30m", "30 minutes weren't added")
        el("habit-more-run").tap()
        app.buttons["habit-change-run"].firstMatch.tap()
        XCTAssertTrue(el("habit-form-name").waitForExistence(timeout: 5), "Change didn't open the habit")
        shot("change")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() } else { app.buttons["detail-close"].firstMatch.tap() }
        XCTAssertTrue(el("habit-form-name").waitForNonExistence(timeout: 5), "the habit stayed open")
    }

    /// The calendar and the clock: a day tapped says itself; on the iPhone ‹ shows the six weeks before.
    func testWeeksAndNights() {
        open()
        let strip = el("habit-grid-water")
        reach(strip, "Drink water has no weeks")
        XCTAssertTrue(strip.label.contains("missed"), "the strip doesn't say itself: \(strip.label)")
        // the Monday of the week before this one
        strip.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.688 : 0.848, dy: 0.5)).tap()
        XCTAssertTrue(el("habit-day-words").waitForExistence(timeout: 5), "a tapped day says nothing")
        XCTAssertTrue(el("habit-streak-water").exists, "no streak")
        shot("weeks")
        if phone {
            el("habit-weeks-earlier").tap()
            sleep(1)
            XCTAssertTrue(el("habit-grid-earlier-water").isHittable, "‹ didn't show the six weeks before")
            shot("weeks-before")
        }
        let log = el("habit-sleep-log")
        reach(log, "no Change last night")
        XCTAssertEqual(log.label, "Change last night")
        XCTAssertTrue(el("habit-ss-sum").label.contains("Usually in bed at"), "no usual bedtime")
        reach(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'habit-day-' AND label CONTAINS 'no sleep logged'")).firstMatch,
              "the night not logged isn't on the clock")
        // its column is as tall as the others, or its study bar and name stand up among the nights
        let days = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'habit-day-2'")).allElementsBoundByIndex.map(\.frame.height)
        XCTAssertTrue(days.count > 7, "no days on the clock")
        XCTAssertTrue((days.max() ?? 0) - (days.min() ?? 0) < 8, "the days aren't one height: \(days)")
        shot("nights")
    }

    func testManyHabits() {
        open(["-NexusTestManyHabits"])
        shot("many")
        app.swipeUp()
        sleep(1)
        shot("many-weeks")
    }

    func testDarkAndUpright() {
        XCUIDevice.shared.orientation = .portrait
        open(["-NexusTestDark"])
        shot("dark")
        app.swipeUp()
        sleep(1)
        shot("dark-lower")
    }
}

final class HabitsLookPhoneTests: HabitsLookTests {
    override class var forPhone: Bool { true }
}
