// covers: Sources/Time/**, NC/{TimeLog,SessionTable}.swift, Sources/Calendar/PlaceTasks.swift, Sources/Common/TaskRow.swift, Sources/LiveActivity/{LiveActivities,LiveActivityViews}.swift
import XCTest
import UIKit

/// Time tracking on the iPad and the iPhone, on sample data with time tracked this week here and on the laptop and a timer running
/// (-NexusTestTime, TestHooks.timeSessions). `ui-check.yml` runs this class on the iPad and `TimeTrackingPhoneTests` (the same steps)
/// on the iPhone; their "time-…" / "phone-time-…" screenshots are printed into its log, so a cloud thread can show them before a ship.
class TimeTrackingTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    /// The device this class runs on (the iPhone's subclass says true).
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestTime"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The Time screen: the iPad's sidebar row (at its foot, by Settings), the iPhone's More tab.
    func openTimeScreen() {
        if phone {
            app.tabBars.buttons["Go"].tap()
        }
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement }
        let row = app.buttons["Time"].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { list.swipeUp(); tries += 1 }
        XCTAssertTrue(row.exists, "no Time row")
        row.tap()
        XCTAssertTrue(app.staticTexts["time-hero"].firstMatch.waitForExistence(timeout: 10), "the Time screen didn't open")
    }

    func testTimeTracking() {
        // Today, with the running timer (the iPad's sidebar row, the iPhone's pill) and "… tracked" under the date
        XCTAssertTrue(app.staticTexts["Redox worksheet"].firstMatch.waitForExistence(timeout: 20), "Today isn't up")
        // the system's notifications question (the reminders ask on a first launch) would cover the screenshots
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        sleep(2)
        XCTAssertTrue(app.buttons["Stop the timer"].firstMatch.waitForExistence(timeout: 5), "no running timer showing")
        shot("time-1-today")

        // a task's menu: Start timer / Stop timer
        // the list's row (Today shows the title in several parts), once Today has settled: From Study's cards come in after the
        // first draw and move the list down, and a press on a row that moves turns into a tap on the row above it
        sleep(2)
        let inList = app.otherElements["today-list"].staticTexts["Q1–5"].firstMatch
        let lab = inList.exists ? inList : app.staticTexts["Q1–5"].firstMatch
        if lab.waitForExistence(timeout: 5) {
            // the iPhone's first row can sit under the tab bar and the timer pill: bring it up into the clear first
            var up = 0
            while lab.frame.maxY > app.frame.height * 0.7 && up < 4 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); sleep(1); up += 1 }
            lab.press(forDuration: 1.2)
            sleep(1)
            XCTAssertTrue(app.buttons["Start timer"].firstMatch.waitForExistence(timeout: 5), "no Start timer in the menu")
            shot("time-2-menu")
            // start it: the Redox timer stops, this one runs
            app.buttons["Start timer"].firstMatch.tap()
            sleep(2)
            // PR 156: on the iPhone the menu stayed up after this tap (no timer started); a picture of what the tap left
            shot("time-2b-started")
            // a slow Mac drops the tap now and then and leaves the menu as it was (NotebookFindTests' `hold`, Dec 5): press it again
            if app.buttons["Start timer"].firstMatch.exists {
                print("TIMEMENU still up after Start timer")
                app.buttons["Start timer"].firstMatch.tap()
                sleep(2)
            }
        }

        // the task panel's Time section (open the running task from the timer)
        _ = app.buttons["Stop the timer"].firstMatch.waitForExistence(timeout: 5)
        let title = app.buttons["Q1–5"].firstMatch
        if title.exists && title.isHittable { title.tap() } else { app.staticTexts["Q1–5"].firstMatch.tap() }
        let timer = app.buttons["task-timer"].firstMatch
        var tries = 0
        while !(timer.exists && timer.isHittable) && tries < 12 { app.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(timer.exists, "no Time section in the task panel")
        // bring the section up near the top of the panel so its sessions show under it; the drag starts mid-screen, since one
        // from the section itself can start at the iPhone's bottom edge, which is the home gesture (the app went to the background)
        if timer.isHittable {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -220)))
        }
        sleep(1)
        shot("time-3-panel")
        // close the panel
        app.swipeDown(velocity: .fast)
        sleep(1)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() }
        if app.buttons["Close"].firstMatch.exists { app.buttons["Close"].firstMatch.tap() }
        sleep(1)

        // the Time screen: the week, the day's sessions, by workstream
        openTimeScreen()
        sleep(2)
        // the streak under the week's hours: a Study habit's ("… days in a row at your goal"; the sample has none), or days with 30 minutes
        // on a core without habits
        let streak = app.staticTexts["time-streak"].firstMatch
        XCTAssertTrue(streak.waitForExistence(timeout: 5), "no streak line on the Time screen")
        XCTAssertTrue(streak.label.contains("in a row"), "the streak line: \(streak.label)")
        shot("time-4-screen")
        if phone {
            app.swipeUp()
            sleep(1)
            shot("time-5-screen-lower")
        }

        // a session's sheet: change its times or remove it
        // (by its row: on the iPhone the first "Q1–5" is the one under Against the plan, which opens the task, and that sheet stayed)
        let session = app.buttons.matching(identifier: "session-row").matching(NSPredicate(format: "label CONTAINS %@", "Q1–5")).firstMatch
        if session.exists && session.isHittable {
            session.tap()
            XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 5), "the session's sheet didn't open")
            shot("time-6-session")
            if app.buttons["Cancel"].firstMatch.exists { app.buttons["Cancel"].firstMatch.tap(); sleep(1) }
            // the first "Q1–5" can be the running timer's card, which opens the task over the page instead: close it
            let panel = app.descendants(matching: .any)["panel-title"].firstMatch
            if panel.exists, app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap(); sleep(1) }
        }

        // Resume on a session of the day: the Redox worksheet (stopped when Q1–5 started) is timed again, a new session on it;
        // Resume leaves the sessions of what now runs and comes onto Q1–5's
        let resume = app.buttons["Resume Redox worksheet"].firstMatch
        var down = 0
        while !(resume.exists && resume.isHittable) && down < 10 { app.swipeUp(velocity: .slow); sleep(1); down += 1 }
        XCTAssertTrue(resume.isHittable, "no Resume on the stopped Redox session")
        shot("time-7-resume")
        if resume.isHittable { resume.tap() }
        sleep(2)
        XCTAssertFalse(app.buttons["Resume Redox worksheet"].firstMatch.exists, "Resume still offered on what now runs")
        // Q1–5 is the day's last session: on the iPhone its row can be below the edge, where the List has not made it yet
        let again = app.buttons["Resume Q1–5"].firstMatch
        down = 0
        while !again.waitForExistence(timeout: 2) && down < 10 { app.swipeUp(velocity: .slow); down += 1 }
        XCTAssertTrue(again.exists, "Q1–5 stopped, so it can be resumed")
        shot("time-8-resumed")
    }

    /// A focus: the running timer made a 25-minute focus (a countdown), the Focus setup page, then Stop and what was done.
    /// Every session, from the Time screen's own row: this week's by day, then by task, with the hours added up; a tap still changes one.
    func testEverySession() {
        openTimeScreen()
        let door = app.buttons["time-sessions"].firstMatch
        var tries = 0
        while !(door.exists && door.isHittable) && tries < 10 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(door.exists, "Time has no Every session")
        door.tap()
        let task = app.buttons["table-view-task"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10), "Every session has no views")
        XCTAssertTrue(app.buttons["table-view-week"].firstMatch.isSelected, "it doesn't open on this week")
        XCTAssertTrue(app.buttons["session-row"].firstMatch.waitForExistence(timeout: 5), "this week has no sessions")
        shot("time-sessions")
        task.tap()
        XCTAssertTrue(task.isSelected, "By task wasn't picked")
        if !phone {
            app.tableLook("Table")
            XCTAssertTrue(app.el("table-head-hours").waitForExistence(timeout: 8), "the table has no Hours column")
            shot("time-sessions-table")
            app.tableLook("List")
        }
        let session = app.buttons["session-row"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 8), "By task has no sessions")
        session.tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 5), "a session didn't open to change it")
    }

    func testFocus() {
        openTimeScreen()
        sleep(1)
        // a timer left running by another class (Start studying's block is a 45-minute focus: StudyShelfPadTests) shows
        // "Focus · 45 min" instead of the lengths (train 9 run 1): make it a plain timer first
        let plain = app.buttons["focus-off"].firstMatch
        if plain.exists && plain.isHittable { plain.tap(); sleep(1) }
        let f25 = app.buttons["focus-25"].firstMatch
        XCTAssertTrue(f25.waitForExistence(timeout: 5), "no focus lengths on the running timer")
        f25.tap()
        XCTAssertTrue(app.buttons["focus-off"].firstMatch.waitForExistence(timeout: 5), "the timer didn't become a focus")
        XCTAssertTrue(app.staticTexts["Focus · 25 min"].firstMatch.exists, "no focus length shown")
        shot("time-7-focus")
        // the timer turned the Study focus mode on (Dec 16 2026, his ask: the timer only turns Study on): the row under it says so;
        // Turn Study off holds it off for this timer, Turn Study on brings it back
        let studyState = app.descendants(matching: .any)["time-study-state"].firstMatch
        XCTAssertTrue(studyState.waitForExistence(timeout: 5), "no Study row under the timer")
        let studyToggle = app.buttons["time-study-toggle"].firstMatch
        XCTAssertTrue(waitLabel(studyToggle, "Turn Study off"), "Study isn't on with the timer: \(studyState.label)")
        XCTAssertTrue(studyState.label.contains("Study is on"), "the row: \(studyState.label)")
        studyToggle.tap()
        XCTAssertTrue(waitLabel(studyToggle, "Turn Study on"), "Study didn't turn off: \(studyState.label)")
        shot("time-7b-study-off")
        studyToggle.tap()
        XCTAssertTrue(waitLabel(studyToggle, "Turn Study off"), "Study didn't come back on: \(studyState.label)")
        let link = app.buttons["focus-setup-link"].firstMatch
        var swipes = 0
        while !(link.exists && link.isHittable) && swipes < 9 { app.swipeUp(); swipes += 1 }
        if link.exists && link.isHittable {
            link.tap()
            XCTAssertTrue(app.switches["focus-shortcuts"].firstMatch.waitForExistence(timeout: 5), "the Focus setup page didn't open")
            XCTAssertTrue(app.switches["focus-every-timer"].firstMatch.exists, "no Every timer switch")
            shot("time-8-focus-setup")
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
        }
        while !app.buttons["focus-off"].firstMatch.isHittable && swipes > 0 { app.swipeDown(); swipes -= 1 }
        let stop = app.buttons["time-stop"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        let ask = app.buttons["focus-ask"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "no question once the focus ended")
        shot("time-9-focus-done")
        ask.tap()
        writeWords("Q1-4 balanced", in: "session-note-words", app)
        app.buttons["session-note-keep"].firstMatch.tap()
        // the day's sessions sit under the dial and the week: a List only builds the rows on screen, so scroll to them (beside the dial,
        // which stands there again: a swipe on its ring turns it)
        let note = app.staticTexts["Q1-4 balanced"].firstMatch
        var down = 0
        while !note.waitForExistence(timeout: 2) && down < 8 { app.swipeUpBesideTheDial(); down += 1 }
        XCTAssertTrue(note.exists, "the note isn't on the session")
        shot("time-10-focus-noted")
    }

    /// A running timer is in sight everywhere (Dec 8 2026): on the iPad, with the sidebar (and its timer row) hidden, it floats at the
    /// foot as on the iPhone; nexus://time (the ping a laptop timer sends to the phone) opens the Time screen.
    func testTimerInSightEverywhere() {
        XCTAssertTrue(app.staticTexts["Redox worksheet"].firstMatch.waitForExistence(timeout: 20), "Today isn't up")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        sleep(2)
        if !phone {
            var hidden = false
            for name in ["ToggleSidebar", "Hide Sidebar"] where !hidden {
                let b = app.buttons[name].firstMatch
                if b.exists && b.isHittable { b.tap(); hidden = true }
            }
            XCTAssertTrue(hidden, "no button hides the sidebar")
            sleep(2)
            let stops = app.buttons.matching(NSPredicate(format: "label == %@", "Stop the timer")).allElementsBoundByIndex
            var seen = false
            for b in stops where b.isHittable { seen = true }
            XCTAssertTrue(seen, "no timer in sight with the sidebar hidden")
            shot("time-11-no-sidebar")
        }
        app.open(URL(string: "nexus://time")!)
        let open = springboard.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3) { open.tap() }
        XCTAssertTrue(app.staticTexts["time-hero"].firstMatch.waitForExistence(timeout: 10), "nexus://time didn't open the Time screen")
        shot("time-12-from-ping")
    }

    /// whether the element's label becomes `label` within a few seconds (the Study row reads the backend off the main thread)
    func waitLabel(_ e: XCUIElement, _ label: String) -> Bool {
        let p = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [expectation(for: p, evaluatedWith: e)], timeout: 8) == .completed
    }
}

/// The same steps on the iPhone (`ui-check.yml` runs every "…PhoneTests" class on its iPhone simulator).
final class TimeTrackingPhoneTests: TimeTrackingTests {
    override class var forPhone: Bool { true }
}
