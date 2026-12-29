// covers: Sources/Time/{TimeView,TimeTimerTab,TimeOverview,TimeStarter,TimeWeek,TimeQuietButton,TimeGoals,SessionsView,SessionPicked,StudyWatchCard}.swift, NC/{TimeGoalRules,SessionTable,TimeLayout,TimeMap,TimeDial}.swift
import XCTest

/// Time as redrawn (Dec 28 2026): the bar with its three tabs, the dark stage with the watch beside it, the day's band and the parts
/// under it. TimeLayoutPhoneTests says the same on the iPhone, where Start has to be in reach without scrolling. Every start is a
/// folder of its own. Screenshots "time-pad-…" and "time-phone-…".
class TimeLayoutTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    private let dark = "-NexusTestDark"

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    private func shot(_ name: String) { tableShot((phone ? "time-phone-" : "time-pad-") + name) }

    private func open(_ more: [String]) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestTimeWeeks"] + more)
        XCTAssertTrue(app.goStraight(to: "time", until: app.el("time-hero")), "Time didn't open")
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 10), "nothing to start from")
        // the watch's page comes up a moment later, and carries in what was built since it was last looked at
        if !phone { XCTAssertTrue(app.el("study-watch-ready").waitForExistence(timeout: 30), "the watch's page didn't come up"); sleep(4) }
    }

    /// one part scrolled clear of the foot, by drags at the right edge (one across the dial would turn it)
    private func reveal(_ e: XCUIElement) {
        var n = 0
        while e.frame.maxY > app.frame.height * 0.86 && n < 9 { app.swipeUpBesideTheDial(); sleep(1); n += 1 }
    }

    func testStartRunAndTick() {
        open([dark])
        let start = app.buttons["time-dial-start"].firstMatch
        XCTAssertTrue(start.isHittable && start.frame.maxY < app.frame.height * 0.86, "Start isn't in reach without scrolling: \(start.frame)")
        if !phone {
            let watch = app.el("study-watch").frame
            XCTAssertGreaterThan(watch.minX, app.el("time-dial").frame.maxX, "the watch isn't beside the timer")
            XCTAssertLessThan(watch.minY, start.frame.minY, "the watch isn't beside the timer")
        }
        shot("start-normal-dark")

        app.buttons["time-dial-50"].firstMatch.tap()
        let task = app.buttons["time-task"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 8), "none of today's tasks to start from")
        task.tap()
        XCTAssertTrue(task.isSelected, "a tap didn't pick the task")
        start.tap()
        let done = app.buttons["time-done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 8), "a task's timer has no Done")
        for id in ["time-stop", "time-break", "focus-more"] { XCTAssertTrue(app.buttons[id].firstMatch.isHittable, "\(id) isn't there") }
        XCTAssertTrue(app.buttons["time-quiet"].firstMatch.waitForExistence(timeout: 8), "the bar doesn't say whether Study is on")
        sleep(2)
        shot("running-normal-dark")

        // Done ticks the task and stops the timer; what got done is asked in the same place; Undo gives the tick back
        done.tap()
        XCTAssertTrue(app.staticTexts["focus-ask"].firstMatch.waitForExistence(timeout: 8), "nothing asks what got done")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "no Undo for the tick")
        shot("done-normal-dark")
        app.buttons["Undo"].firstMatch.tap()
        app.skipFocusQuestion()
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 8), "Skip didn't bring the dial back")
    }

    func testWordsHaveNoTick() {
        open([])
        shot("start-normal-light")
        let words = app.textFields["time-study-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8), "nowhere to say what it is")
        words.tap()
        words.typeText("Reading\n")
        XCTAssertTrue(app.buttons["time-stop"].firstMatch.waitForExistence(timeout: 8), "the words started nothing")
        XCTAssertFalse(app.buttons["time-done"].exists, "a timer without a task offers to tick one")
        sleep(2)
        shot("running-normal-light")
        app.buttons["time-stop"].firstMatch.tap()
    }

    /// The day under the timer: a bar puts its day in the band, a session in the band opens its times.
    func testTheDayAndTheWeek() {
        open([dark])
        let month = app.staticTexts["time-month"].firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 8), "no squares")
        XCTAssertTrue(app.el("time-band").exists, "no band")
        reveal(app.el("time-week-back"))
        // (the week before has every day but one or two: this one may have just begun)
        app.buttons["time-week-back"].firstMatch.tap()
        let bars = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'time-bar-' AND NOT (label CONTAINS 'nothing')"))
        XCTAssertTrue(bars.firstMatch.waitForExistence(timeout: 8), "last week has no day with time")
        reveal(bars.firstMatch)
        bars.firstMatch.tap()
        XCTAssertTrue(app.buttons["time-band-today"].firstMatch.waitForExistence(timeout: 5), "the band stayed on today")
        shot("week-normal-dark")
        let session = app.el("time-band-session")
        XCTAssertTrue(session.waitForExistence(timeout: 5), "the band has no session of that day")
        var n = 0
        while !session.isHittable && n < 6 { app.swipeDown(velocity: .slow); sleep(1); n += 1 }
        session.tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 8), "a session in the band didn't open")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForNonExistence(timeout: 8))
        app.buttons["time-band-today"].firstMatch.tap()
        XCTAssertTrue(app.buttons["time-band-today"].firstMatch.waitForNonExistence(timeout: 5), "Back to today didn't")
        reveal(month)
        shot("lower-normal-dark")
    }

    func testCompact() {
        open([dark, "-NexusTestLayoutCompact"])
        shot("start-compact-dark")
        app.buttons["time-dial-start"].firstMatch.tap()
        XCTAssertTrue(app.buttons["time-stop"].firstMatch.waitForExistence(timeout: 8), "Start started nothing")
        sleep(2)
        shot("running-compact-dark")
        app.buttons["time-stop"].firstMatch.tap()
    }

    /// The three tabs, and Daily goal in the ⋯ menu.
    func testTheTabs() {
        open([dark])
        app.timeTab("Sessions")
        XCTAssertTrue(app.buttons["table-open"].firstMatch.waitForExistence(timeout: 10), "Sessions has no table")
        app.timeTab("Timer")
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 8), "Timer didn't come back")
        app.buttons["time-more"].firstMatch.tap()
        app.pickInMenu("time-daily-goal")
        XCTAssertTrue(app.textFields["day-goal"].firstMatch.waitForExistence(timeout: 8), "Daily goal didn't go to Goals")
    }

    // MARK: Sessions

    /// The Sessions tab on All: the sample's sessions end yesterday, so on a Monday this week has none.
    private func openSessions(_ more: [String]) {
        open(more)
        app.timeTab("Sessions")
        let view = app.buttons["table-open"].firstMatch
        XCTAssertTrue(view.waitForExistence(timeout: 10), "Sessions has no View")
        view.tap()
        let all = app.buttons["table-view-all"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 8), "View didn't open")
        all.tap()
        if phone { app.buttons["table-sheet-done"].firstMatch.tap() } else { app.closePopover() }
        XCTAssertTrue(app.buttons["session-row"].firstMatch.waitForExistence(timeout: 10), "no sessions")
        sleep(1)
    }

    private func undo(_ why: String) {
        let b = app.buttons["Undo"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "no Undo for \(why)")
        b.tap()
        XCTAssertTrue(app.staticTexts["Undone"].firstMatch.waitForExistence(timeout: 8), "\(why) wasn't undone")
    }

    /// One session at the side (the iPhone's page): what got done, then Remove, each with Undo.
    func testASession() {
        openSessions([dark])
        shot("sessions-normal-dark")
        // the latest first within a day too (yesterday's evening session, then its afternoon one)
        let listed = app.buttons.matching(identifier: "session-row")
        XCTAssertTrue(listed.element(boundBy: 0).label.contains("19:30") && listed.element(boundBy: 1).label.contains("16:00"),
                      "yesterday isn't latest first: \(listed.element(boundBy: 0).label), \(listed.element(boundBy: 1).label)")
        let row = app.buttons["session-row"].firstMatch
        let name: String = row.label
        row.tap()
        XCTAssertTrue(app.el("session-class").waitForExistence(timeout: 8), "a tap opened nothing")
        XCTAssertTrue(app.el("session-from").exists && app.el("session-to").exists, "no times to change")
        XCTAssertFalse(app.buttons["session-save"].exists, "Save stands there with nothing changed")
        if !phone { XCTAssertGreaterThan(app.el("session-class").frame.minX, row.frame.midX, "it isn't beside the list") }
        shot("session-open-normal-dark")

        writeWords("Q1 to 5", in: "session-note-box", app)
        let save = app.buttons["session-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 8), "nothing to keep the words with")
        XCTAssertTrue(save.isHittable, "the keyboard covers Save")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8), "Save didn't save")
        let remove = app.buttons["session-remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 8), "no Remove")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() }
        let noted = app.buttons.matching(identifier: "session-row").matching(NSPredicate(format: "label CONTAINS 'Q1 to 5'")).firstMatch
        XCTAssertTrue(noted.waitForExistence(timeout: 8), "the list doesn't say what got done")
        if phone { noted.tap() }

        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        remove.tap()
        XCTAssertTrue(app.el("session-class").waitForNonExistence(timeout: 8), "a removed session stayed open")
        XCTAssertTrue(noted.waitForNonExistence(timeout: 8), "Remove left it in the list")
        shot("session-removed-normal-dark")
        undo("Remove")
        // (the iPhone goes back to the page it was removed from)
        if phone && app.el("session-class").waitForExistence(timeout: 3) { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(noted.waitForExistence(timeout: 8), "Undo didn't bring it back (\(name))")
    }

    func testSessionsCompactLight() {
        openSessions(["-NexusTestLayoutCompact"])
        shot("sessions-compact-light")
        app.buttons["session-row"].firstMatch.tap()
        XCTAssertTrue(app.el("session-class").waitForExistence(timeout: 8), "a tap opened nothing")
        shot("session-open-compact-light")
    }

    // MARK: Goals

    /// A week's goal set and taken off, a paper's hours, and a daily goal of this device with Undo.
    func testGoals() {
        open([dark, "-NexusTestPaperSoon"])
        app.timeTab("Goals")
        let chem = app.textFields["goal-chemistry-hl"].firstMatch
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "Goals has no Chemistry HL")
        shot("goals-normal-dark")
        app.typeHours("2.5", in: chem)
        XCTAssertEqual(chem.value as? String, "2.5")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 8), "a week's goal has no Undo")
        app.typeHours("", in: chem)
        XCTAssertNotEqual(chem.value as? String, "2.5", "an empty box didn't take the goal off")

        let day = app.textFields["day-goal"].firstMatch
        reveal(day)
        app.typeHours("3", in: day)
        XCTAssertEqual(day.value as? String, "3")
        let streak = app.staticTexts["day-goal-streak"].firstMatch
        XCTAssertTrue(streak.label.contains("at your goal"), "the streak isn't at the goal: \(streak.label)")
        shot("goals-day-normal-dark")
        // the band on the Timer tab shows it
        app.timeTab("Timer")
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 8))
        app.timeTab("Goals")
        XCTAssertEqual(day.value as? String, "3", "the goal went with the tab")
        reveal(day)
        app.typeHours("", in: day)
        XCTAssertTrue(streak.label.contains("30 minutes"), "an empty box didn't take the daily goal off: \(streak.label)")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'day-goal-streak' AND label CONTAINS 'at your goal'")).firstMatch.waitForExistence(timeout: 8), "Undo didn't bring it back")
        app.typeHours("", in: day)

        let take = app.buttons["time-goals-exams"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 10), "the paper in six days suggests nothing")
        reveal(take)
        take.tap()
        XCTAssertTrue(take.waitForNonExistence(timeout: 8), "the paper's hours weren't set")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(take.waitForExistence(timeout: 8), "Undo didn't take the paper's goal off")
    }

    /// With a Study habit the daily goal is the habit's own.
    func testTheStudyHabitsGoal() {
        open(["-NexusTestHabits", "-NexusTestLayoutCompact"])
        app.timeTab("Goals")
        let day = app.textFields["day-goal"].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10), "no daily goal")
        reveal(day)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'day-goal-where' AND label CONTAINS 'Study 3 hours'")).firstMatch.waitForExistence(timeout: 10), "it doesn't say it is the habit's")
        XCTAssertEqual(day.value as? String, "3")
        app.typeHours("2", in: day)
        undo("the habit's goal")
        let back = expectation(for: NSPredicate(format: "value == '3'"), evaluatedWith: day)
        wait(for: [back], timeout: 10)
        shot("goals-compact-light")
    }

    /// Upright: what he picks lies over the list, and Goals is one column.
    func testTheTabsNarrow() throws {
        try XCTSkipIf(phone, "the iPhone is narrow everywhere here")
        XCUIDevice.shared.orientation = .portrait
        openSessions([dark])
        app.buttons["session-row"].firstMatch.tap()
        XCTAssertTrue(app.buttons["session-remove"].firstMatch.waitForExistence(timeout: 8), "a tap opened nothing")
        shot("session-open-narrow-dark")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["session-remove"].firstMatch.waitForNonExistence(timeout: 8), "Close didn't")
        app.timeTab("Goals")
        XCTAssertTrue(app.textFields["day-goal"].firstMatch.waitForExistence(timeout: 8))
        shot("goals-narrow-dark")
    }

    /// Upright, the iPad has the timer over the watch.
    func testNarrow() throws {
        try XCTSkipIf(phone, "the iPhone is narrow everywhere here")
        XCUIDevice.shared.orientation = .portrait
        open([dark])
        let start = app.buttons["time-dial-start"].firstMatch
        XCTAssertTrue(start.isHittable, "Start isn't in reach upright")
        if app.el("study-watch").frame.minX < app.el("time-dial").frame.maxX {
            XCTAssertGreaterThanOrEqual(app.el("study-watch").frame.minY, start.frame.maxY, "the watch covers the timer")
        }
        shot("start-narrow-dark")
    }
}

final class TimeLayoutPhoneTests: TimeLayoutTests {
    override class var forPhone: Bool { true }
}
