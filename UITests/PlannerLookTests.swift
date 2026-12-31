// covers: Sources/Screens/{PlannerView,PlannerParts,PlanTools,WeeklyReviewSheet,WeekReviewNote}.swift, NC/{TodayPlan,EvenOut,WeekGoals}.swift, Sources/Screens/WeekGoalsRow.swift, NC/DayShape.swift, NC/Timetable.swift, Sources/Calendar/**, @today, @tasks
import XCTest
import UIKit

/// The Planner as the new laptop app has it (Nov 21 2026), on sample data: the week's days with their loads on one scale, the
/// band of deadlines and events, a lane per subject with its repeats as a line of ticks, and the task bank with its filters; the bank button hides it. The screenshots
/// ("look-planner-…", "phone-look-planner-…") are printed in the UI check log; `PlannerLookPhoneTests` runs it on the iPhone.
class PlannerLookTests: XCTestCase {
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

    func openPlanner(dark: Bool, with more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Planner"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Planner"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        sleep(2)
        // the span and the Show row are kept on the device: back to the whole week, everything shown
        if el("show-all").exists { el("show-all").tap() }
        app.planSpan("Week")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        openPlanner(dark: dark)
        XCTAssertEqual(app.planDays.count, 7, "the week isn't seven days")
        XCTAssertTrue(el("week-sum").exists, "no week summary")
        if !phone { XCTAssertTrue(el("lane").exists, "no subject lane (the sample plans tasks this week)") }
        XCTAssertTrue(el("plan-card").exists, "no planned card")
        shot("look-planner-\(mode)")
        let bank = el("bank")
        if phone || !bank.exists { el("bank-toggle").tap(); sleep(1) }
        var tries = 0
        while !(bank.exists && el("bank-card").isHittable) && tries < 10 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(el("bank-card").exists, "no task in the bank")
        shot("look-planner-bank-\(mode)")
    }

    /// The week's shape first (Dec 23 2026): the work starts high, a repeat is one line of ticks and a tick is that day's only, a full
    /// band opens in place, and what is hidden or empty takes no line. On the iPhone the strip's days go to their day.
    func testTheWeeksShape() {
        // the two subjects it adds go again, so no later test finds them
        defer {
            app.terminate()
            app.launchArguments = ["-NexusTestNoPlanWeek"]
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 10)
            sleep(3)
            app.terminate()
        }
        // (the iPhone's Working on is shut at first; testGoalsAndEvenOut, just before, leaves it open, and the days start 230 points lower)
        let week = ["-NexusTestPlanWeek", "-NexusTestSchoolWeek"] + (phone ? ["-fold.planner.week", "<false/>"] : [])
        openPlanner(dark: true, with: week)
        shot("planner-shape-week-dark")
        app.terminate()
        openPlanner(dark: false, with: week)
        let screen = app.windows.firstMatch.frame
        // (the iPhone's bank is a section at the page's end)
        if !phone && el("bank").exists { el("bank-toggle").tap(); sleep(1) }
        defer { if !phone && !el("bank").exists { el("bank-toggle").tap() } }
        shot("planner-shape-week")
        let card = el("plan-card")
        XCTAssertTrue(card.exists, "no planned card")
        XCTAssertLessThan(card.frame.minY, screen.height * (phone ? 0.45 : 0.55), "the first card starts at \(card.frame.minY) of \(screen.height)")
        XCTAssertFalse(el("plan-show").exists, "the Show row stands with nothing hidden")

        // a repeat: a ring a day on one line (on the iPhone behind each day's "2 that come back"); ticking one leaves the others
        if phone {
            let line = el("day-repeats")
            for _ in 0..<6 where !(line.exists && line.isHittable && line.frame.maxY < screen.height * 0.75) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(line.exists, "today has no line for what comes back")
            XCTAssertEqual(line.value as? String, "Closed", "what comes back starts open")
            line.tap()
            sleep(1)
            // and the next day that is open, for the ring that must stay
            let second = app.descendants(matching: .any).matching(identifier: "day-repeats").matching(NSPredicate(format: "value == 'Closed'")).firstMatch
            for _ in 0..<6 where !(second.exists && second.isHittable && second.frame.maxY < screen.height * 0.75) { app.swipeUp(velocity: .slow) }
            if second.exists { second.tap(); sleep(1) }
        }
        let ticks = app.buttons.matching(identifier: "plan-repeat-tick")
        XCTAssertGreaterThan(ticks.count, 2, "no line of ticks (two tasks come back every day)")
        let open = ticks.matching(NSPredicate(format: "label BEGINSWITH 'Mark done'")).count
        // on the iPhone the first day's rings may stand under the bar by now, where a press does nothing: one in the middle of the screen
        let middle = phone ? (0..<ticks.count).first { i in
            let f = ticks.element(boundBy: i).frame
            return f.minY > screen.height * 0.3 && f.maxY < screen.height * 0.8
        } : 1
        guard let middle else { return XCTFail("no ring stands clear of the bars") }
        let one = ticks.element(boundBy: middle)
        let label = one.label.replacingOccurrences(of: "Mark done: ", with: "")
        one.tap()
        let done = ticks.matching(NSPredicate(format: "label == %@", "Mark not done: " + label)).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "the ring isn't filled for \(label)")
        XCTAssertEqual(ticks.matching(NSPredicate(format: "label BEGINSWITH 'Mark done'")).count, open - 1, "a tick took more than its own day")
        shot("planner-shape-ticked")
        done.tap()
        XCTAssertTrue(ticks.matching(NSPredicate(format: "label == %@", "Mark done: " + label)).firstMatch.waitForExistence(timeout: 10), "it couldn't be unticked")

        if phone {
            let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'"))
            XCTAssertEqual(days.count, 7, "the strip isn't seven days")
            days.element(boundBy: 3).tap()
            sleep(2)
            let head = app.planDays.element(boundBy: 3)
            XCTAssertEqual(head.value as? String, "Open", "the strip's day didn't open its day")
            XCTAssertTrue(head.isHittable, "the strip's day didn't bring its day up")
            shot("planner-shape-jump")
        } else {
            let more = el("plan-band-more")
            XCTAssertTrue(more.exists, "a day with five deadlines has no “n more”")
            let due = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deadline: '"))
            let before = due.count
            more.tap()
            sleep(1)
            XCTAssertGreaterThan(due.count, before, "“n more” showed no more")
            shot("planner-shape-band-open")
            el("plan-band-more").tap()
        }
        for (name, id) in [("3 days", "3days"), ("Month", "month"), ("Week", "")] {
            app.planSpan(name)
            if !id.isEmpty { shot("planner-shape-\(id)") }
        }
    }

    /// The week's goals: typed over the days, ticked, taken off; and Even out the week: two days over their free time, one press, one Undo
    func testGoalsAndEvenOut() {
        defer {
            app.terminate()
            app.launchArguments = ["-NexusTestNoPlanWeek"]
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 10)
            sleep(3)
            app.terminate()
        }
        openPlanner(dark: false, with: ["-NexusTestPlanWeek", "-NexusTestEvenWeek"])
        let sum = el("week-sum")
        XCTAssertTrue(sum.label.hasSuffix(" over"), "no day is over: \(sum.label)")
        shot("planner-over")
        el("plan-tools").tap()
        let flag = app.buttons["week-goals-button"].firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: 10), "a week without goals has no way to set one")
        flag.tap()
        let field = app.textFields["week-goal-add"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no place to type a goal")
        for words in ["Finish the statistics draft", "Swim twice"] {
            field.tap()
            field.typeText(words + "\n")
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'week-goal' AND label == %@", words)).firstMatch.waitForExistence(timeout: 8), "\(words) isn't on the list")
        }
        let first = app.buttons.matching(identifier: "week-goal").firstMatch
        first.tap()
        expectation(for: NSPredicate(format: "value == 'Done'"), evaluatedWith: first)
        waitForExpectations(timeout: 8)
        // the bar over the foot goes by itself
        sleep(6)
        shot("planner-goals")

        let was = sum.label
        let even = app.buttons["even-week"].firstMatch
        XCTAssertEqual(even.label, "Even out the week")
        even.tap()
        // (today itself can stay over: late in the day its timed work has nowhere to go)
        let names = [1, 3].map { n -> String in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEEE"
            return f.string(from: Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date())
        }
        expectation(for: NSPredicate(format: "NOT (label CONTAINS %@) AND NOT (label CONTAINS %@)", names[0], names[1]), evaluatedWith: sum)
        waitForExpectations(timeout: 10)
        shot("planner-evened")
        app.buttons["Undo"].firstMatch.tap()
        expectation(for: NSPredicate(format: "label == %@", was), evaluatedWith: sum)
        waitForExpectations(timeout: 10)

        for _ in 0..<2 {
            let x = app.buttons.matching(identifier: "week-goal-remove").firstMatch
            XCTAssertTrue(x.waitForExistence(timeout: 5), "a goal has no x")
            x.tap()
            sleep(1)
        }
        XCTAssertFalse(app.buttons.matching(identifier: "week-goal").firstMatch.exists, "a goal stayed")
        app.terminate()
        openPlanner(dark: true, with: ["-NexusTestPlanWeek", "-NexusTestEvenWeek"])
        shot("planner-over-dark")
    }

    /// The new layout (Dec 28 2026) on the iPad: the days fill the page, their heads stay while the lanes go by, the bank is a column that
    /// closes from its cross and its button, and Compact is the same, tighter.
    func testTheLayout() throws {
        try XCTSkipIf(phone, "iPad only")
        for (args, name) in [([String](), "normal"), (["-NexusTestLayoutCompact"], "compact")] {
            openPlanner(dark: true, with: args)
            let bank = el("bank"), toggle = el("bank-toggle")
            if !bank.exists { toggle.tap() }
            XCTAssertTrue(bank.waitForExistence(timeout: 5), "the bank didn't open")
            sleep(1)
            XCTAssertTrue(el("bank-card").isHittable, "no task in sight in the open bank")
            XCTAssertGreaterThan(bank.frame.minX, el("day-head").frame.minX, "the bank isn't at the right of the days")
            shot("planner-layout-bank-\(name)")
            el("bank-close").tap()
            XCTAssertTrue(bank.waitForNonExistence(timeout: 5), "its cross left the bank open")
            sleep(1)
            shot("planner-layout-\(name)")
            let head = el("day-head").frame.minY
            el("lane").swipeUp(velocity: .slow)
            sleep(1)
            XCTAssertEqual(el("day-head").frame.minY, head, accuracy: 2, "the days' heads went with the lanes")
            app.terminate()
        }
        openPlanner(dark: false)
        shot("planner-layout-light")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        shot("planner-layout-portrait")
        if !el("bank").exists { el("bank-toggle").tap() }
        XCTAssertTrue(el("bank").waitForExistence(timeout: 5), "no bank over the days in portrait")
        sleep(1)
        shot("planner-layout-portrait-bank")
        el("bank-close").tap()
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    /// The Planner's tools from the laptop: Find time (free stretches with this device's calendars) and the Weekly review
    func testFindTimeAndWeeklyReview() {
        openPlanner(dark: false)
        let tools = el("plan-tools")
        XCTAssertTrue(tools.waitForExistence(timeout: 10), "no Plan tools in the Planner's bar")
        tools.tap()
        let find = app.buttons["Find time"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "no Find time in Plan tools")
        find.tap()
        // (a tap on a menu's row is lost now and then on the slow Mac simulator: the menu still stood open)
        if !el("find-time-want").waitForExistence(timeout: 6), find.exists { find.tap() }
        XCTAssertTrue(el("find-time-want").waitForExistence(timeout: 10), "Find time didn't open")
        XCTAssertTrue(el("find-time-slot").exists || el("find-time-none").exists, "Find time shows neither stretches nor none")
        shot("planner-find-time")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(tools.waitForExistence(timeout: 5), "Done didn't close Find time")
        tools.tap()
        let review = app.buttons["Weekly review"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 5), "no Weekly review in Plan tools")
        review.tap()
        XCTAssertTrue(el("review-skies").waitForExistence(timeout: 20), "the Weekly review didn't open")
        sleep(1)
        shot("planner-weekly-review")
        // the note is the one text part (RichTextField): markdown typing becomes marks, saved a moment after typing stops
        let note = app.webViews["review-note"].firstMatch
        var swipes = 0
        while !(note.waitForExistence(timeout: 2) && note.isHittable) && swipes < 14 {
            // over the middle of the sheet: a swipe on its first line is only as long as the line is tall, and moved nothing
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        XCTAssertTrue(note.exists && note.isHittable, "the review's note isn't the rich text box")
        note.tap()
        sleep(1)
        app.typeText("Physics went **well**\n[ ] redo the redox set")
        XCTAssertTrue(note.staticTexts.matching(NSPredicate(format: "label CONTAINS 'well'")).firstMatch.waitForExistence(timeout: 5), "the typed words aren't in the note")
        let state = el("review-note-state")
        XCTAssertTrue(state.waitForExistence(timeout: 5), "no saving line under the note")
        shot("planner-weekly-review-note")
        el("review-done-button").tap()
    }

    /// The school timetable (the data folder's timetable.json, typed on any device): its periods show with the events, read only
    func testTheTimetableShowsInThePlanner() {
        openPlanner(dark: false, with: ["-NexusTestTimetable"])
        let period = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Form time'")).firstMatch // each event is a Button (its texts merge into the label)
        // the iPhone keeps a day's events behind one line when there are several
        let several = app.buttons["day-events"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .phone, several.waitForExistence(timeout: 10) { several.tap() }
        XCTAssertTrue(period.waitForExistence(timeout: 10), "the timetable's period isn't in the Planner")
        shot("planner-timetable")
    }

    func testPlannerLight() { run(dark: false) }
    func testPlannerDark() { run(dark: true) }

    /// Drags the iPhone's filter strip sideways along All's row (from the middle of the screen, clear of the back-swipe edge).
    func slideFilters(by dx: CGFloat) {
        let row = el("bank-filter-All").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: row.screenPoint.y))
        mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: dx, dy: 0)))
        sleep(1)
    }

    /// The bank's filters narrow it, and its button hides it.
    func testBankFiltersAndHides() {
        openPlanner(dark: false)
        let toggle = el("bank-toggle")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "no Task bank button")
        // (it stays as the test before left it)
        if !phone && !el("bank").exists { toggle.tap(); XCTAssertTrue(el("bank").waitForExistence(timeout: 5), "the bank didn't open") }
        if phone { toggle.tap(); sleep(2) }
        let noDate = el("bank-filter-No date"), all = el("bank-filter-All")
        var tries = 0
        while !(all.exists && all.isHittable) && tries < 10 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); tries += 1 }
        sleep(2)   // a tap on a scroll view still gliding only stops it
        // the iPhone's filters scroll sideways and No date starts past the edge: bring it fully in before pressing it
        if phone { slideFilters(by: -250) }
        noDate.tap()
        sleep(1)
        if !noDate.isSelected { noDate.tap(); sleep(1) }
        shot("look-planner-bank-no-date")
        XCTAssertTrue(noDate.isSelected, "No date didn't turn on")
        // the sample's personal statement has a deadline; Columbia's short answers have none
        XCTAssertFalse(el("bank").staticTexts["Finalise the personal statement"].exists, "No date kept a task with a deadline")
        // the iPhone's bank list starts at the screen's foot and makes only the rows near it (Nov 24: six No date tasks put
        // Columbia below the fold): scroll it in, then back so the filters are on screen again
        let columbia = el("bank").staticTexts["Columbia short answers"]
        var ups = 0
        while !columbia.waitForExistence(timeout: ups == 0 ? 5 : 2) && ups < 4 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); ups += 1 }
        XCTAssertTrue(columbia.exists, "No date lost a task without one")
        for _ in 0..<ups { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeDown(velocity: .slow) }
        if ups > 0 {
            tries = 0
            while !(all.exists && all.isHittable) && tries < 6 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow); tries += 1 }
            sleep(2)
        }
        if phone { slideFilters(by: 250) }
        all.tap()
        sleep(1)
        XCTAssertTrue(all.isSelected, "All didn't turn back on")
        if phone {
            // the iPhone's bank is a section: its heading shuts it, the tray opens it again
            let fold = el("fold-bank")
            for _ in 0..<6 where !fold.isHittable { app.swipeDown(velocity: .slow) }
            // (its first line: the element's frame can reach over the cards under it, and its middle is a card)
            fold.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0)).withOffset(CGVector(dx: 0, dy: 22)).tap()
            XCTAssertTrue(el("bank-filter-All").waitForNonExistence(timeout: 5), "the heading didn't shut the bank")
            toggle.tap()
            XCTAssertTrue(el("bank-filter-All").waitForExistence(timeout: 5), "the tray didn't open the bank")
            el("fold-bank").tap()
            return
        }
        // back to the top, and hide the bank
        tries = 0
        while !toggle.isHittable && tries < 10 { app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeDown(velocity: .fast); tries += 1 }
        toggle.tap()
        sleep(1)
        XCTAssertFalse(el("bank").exists, "the bank button didn't hide the bank")
        toggle.tap()
        XCTAssertTrue(el("bank").waitForExistence(timeout: 5), "the bank didn't come back")
    }
}

final class PlannerLookPhoneTests: PlannerLookTests {
    override class var forPhone: Bool { true }
}
