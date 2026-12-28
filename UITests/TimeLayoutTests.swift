// covers: Sources/Time/{TimeView,TimeTimerTab,TimeOverview,TimeStarter,TimeWeek,TimeQuietButton,TimeGoals,SessionsView,StudyWatchCard}.swift, NC/{TimeLayout,TimeMap,TimeDial}.swift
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
        XCTAssertTrue(app.buttons["table-view-week"].firstMatch.waitForExistence(timeout: 10), "Sessions has no table")
        shot("sessions-normal-dark")
        app.timeTab("Timer")
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 8), "Timer didn't come back")
        app.buttons["time-more"].firstMatch.tap()
        app.pickInMenu("time-daily-goal")
        XCTAssertTrue(app.buttons["goal-chemistry-hl"].firstMatch.waitForExistence(timeout: 8), "Daily goal didn't go to Goals")
        shot("goals-normal-dark")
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
