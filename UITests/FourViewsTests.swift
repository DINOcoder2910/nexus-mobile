// covers: Sources/Screens/TasksView.swift, Sources/Screens/PlannerView.swift, Sources/Common/TaskRow.swift, Sources/Calendar/{CalendarView,CalendarGrids}.swift, NC/{TaskWhen,TaskViews}.swift
import XCTest
import UIKit

/// The four planning views polished (his ask Dec 20 2026: "clarity, no duplicates, organising"; the laptop's twin is nexus
/// `desktop/tests/fourviews.mjs`), on sample data with `-NexusTestFourViews`: the Redox worksheet (planned today, no time) and Q1–5
/// (today at 16:00) are both due today. Tasks' By day puts the slipped reading under Late and today's work under Today; a row
/// planned on its deadline's day shows only the due chip; the Planner's Deadlines row leaves out a deadline whose card is on that
/// day; the Calendar's all-day strip leaves out Q1–5's deadline and its block carries the flag. Screenshots "four-…" (light and
/// dark) for his ship it; `FourViewsPhoneTests` runs it on the iPhone.
class FourViewsTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func launch(dark: Bool) {
        addUIInterruptionMonitor(withDescription: "calendar") { alert in
            for label in ["Allow Full Access", "Allow", "OK"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestFourViews"]
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func go(_ place: String) {
        if phone && (place == "Today" || place == "Calendar") {
            let tab = app.tabBars.buttons[place].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no \(place) tab")
            tab.tap()
        } else if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons[place].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts[place].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        sleep(2)
    }

    /// the task row (a card, a lane card) whose words hold `words`, among the rows with id `id`
    func row(_ id: String, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).containing(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func has(_ row: XCUIElement, _ id: String) -> Bool { row.descendants(matching: .any).matching(identifier: id).count > 0 }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)

        // Tasks › By day, as a list (the cards are a lazy grid: a card below the screen isn't in the tree): Late, then Today, each
        // a heading. Q6–10 (tomorrow) is a step, so Tomorrow may be empty: it isn't asked for.
        go("Tasks")
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        app.tasksView("view-list", "group-when")
        let today = app.groupHead("when-today")
        XCTAssertTrue(today.waitForExistence(timeout: 5), "no Today section (the Redox worksheet is planned today)")
        if app.groupHead("when-late").exists && today.exists {
            XCTAssertLessThan(app.groupHead("when-late").frame.minY, today.frame.minY, "Late comes before Today")
        }
        // planned today and due today: one chip says it, not "today" beside "due today"
        // (alone in its group, a row and the list round it are one element, with the list's id)
        let own = row("task-row", "Redox worksheet")
        let redox = own.waitForExistence(timeout: 5) ? own : row("task-items", "Redox worksheet")
        XCTAssertTrue(redox.waitForExistence(timeout: 5), "no Redox worksheet row")
        XCTAssertTrue(has(redox, "tl-chip-due"), "the Redox worksheet's row has no due chip")
        XCTAssertFalse(has(redox, "tl-chip-plan"), "the Redox worksheet's row says its day twice")
        shot("four-tasks-byday-\(mode)")
        var lifts = 0
        while !(redox.isHittable) && lifts < 5 { app.swipeUp(velocity: .slow); lifts += 1 }
        shot("four-tasks-byday-today-\(mode)")
        // the due chip changes the day too (in the iPad's column; on the iPhone the row opens the task)
        let due = redox.descendants(matching: .any).matching(identifier: "tl-chip-due").firstMatch
        if !phone && due.isHittable {
            due.tap()
            XCTAssertTrue(el("tl-plan-type").waitForExistence(timeout: 4), "the due chip has no Plan it another day…")
            shot("four-tasks-due-menu-\(mode)")
            app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(1)
        }
        // the Planner: the Deadlines row leaves out the two deadlines whose cards are on today; the cards carry them
        go("Planner")
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        if el("show-all").exists { el("show-all").tap() }
        let week = el("plan-span").buttons["Week"].firstMatch
        if week.exists && week.isHittable { week.tap() }
        sleep(1)
        XCTAssertTrue(el("plan-card").waitForExistence(timeout: 8), "no planned card")
        XCTAssertFalse(app.buttons["Deadline: Redox worksheet"].exists, "the Redox worksheet's deadline shows beside its card")
        XCTAssertFalse(app.buttons["Deadline: Q1–5"].exists, "Q1–5's deadline shows beside its card")
        XCTAssertTrue(app.buttons["Deadline: Physics HW sheet"].exists, "a deadline with no card that day is still in the row")
        let card = row("plan-card", "Redox worksheet")
        XCTAssertTrue(card.exists, "no Redox worksheet card today")
        XCTAssertTrue(has(card, "tl-chip-due"), "the Redox worksheet's card doesn't say it's due")
        shot("four-planner-\(mode)")

        // the Calendar's day: Q1–5 at 16:00 is one block with a flag, its deadline not in the all-day strip
        go("Calendar")
        let menu = el("calendar-view")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "the Calendar didn't open")
        // lets the calendar-access monitor answer, if iOS asks. On the bar: a tap on the app itself landed on Monday's heading in the
        // iPad's Week and opened Monday; and on the bar's empty part: the iPhone has the date at its left and two buttons at its right
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: phone ? 0.6 : 0.35, dy: 0.5)).tap()
        sleep(1)
        menu.tap()
        sleep(1)
        let day = app.buttons.matching(NSPredicate(format: "label == 'Day' AND identifier != 'calendar-view'")).firstMatch
        if day.waitForExistence(timeout: 4) { day.tap() }
        sleep(2)
        let flag = el("cal-due-here")
        XCTAssertTrue(flag.waitForExistence(timeout: 8), "Q1–5's block has no due flag")
        var ups = 0
        while flag.exists && !flag.isHittable && ups < 6 { app.swipeUp(velocity: .slow); ups += 1 }
        func allDay(_ words: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == 'cal-allday-task' AND label CONTAINS %@", words)).firstMatch
        }
        // (the band shows three lines at most: all of them, for these two looks)
        app.openAllDayLine()
        if el("cal-allday-more").exists { el("cal-allday-more").tap(); sleep(1) }
        XCTAssertFalse(allDay("Q1–5").exists, "Q1–5's deadline is in the all-day strip too")
        // the Redox worksheet has no time, so it has no block: its deadline stays in the strip
        XCTAssertTrue(allDay("Redox worksheet").exists, "the Redox worksheet's deadline left the strip although it has no block")
        shot("four-calendar-\(mode)")
        if !phone {
            // the iPad opens the Calendar on its Week, as before
            menu.tap()
            sleep(1)
            let wk = app.buttons.matching(NSPredicate(format: "label == 'Week' AND identifier != 'calendar-view'")).firstMatch
            if wk.waitForExistence(timeout: 4) { wk.tap() }
            sleep(2)
            shot("four-calendar-week-\(mode)")
        }
    }

    func testFourViewsLight() { run(dark: false) }
    func testFourViewsDark() { run(dark: true) }
}

final class FourViewsPhoneTests: FourViewsTests {
    override class var forPhone: Bool { true }
}
