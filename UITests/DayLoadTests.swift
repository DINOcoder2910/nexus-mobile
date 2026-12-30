// covers: Sources/Calendar/{DayLoad,CalendarGrids,CalendarView}.swift, Sources/Screens/PlannerView.swift, NC/DayLayout.swift
import XCTest

/// How full each day is, in the Calendar's and the Planner's heads (the iPad's and iPhone's half of the laptop's Dec 22 2026 change),
/// on a school week with planned work on every day from today (`-NexusTestFullDays`): the Calendar's day heads and Month say the
/// planned time, the same as the Planner's; a block that starts well after another lies over it at nearly the day's width; the
/// Planner's day heads stay in sight while its lanes go by, and what comes back every day is a quiet line. Screenshots "load-…".
class DayLoadTests: XCTestCase {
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

    func all(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }
    func el(_ id: String) -> XCUIElement { all(id).firstMatch }

    /// More launch arguments, for a class of its own.
    var more: [String] = []

    func launch(dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestFullDays"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func go(_ place: String) {
        if phone && place == "Calendar" {
            app.footBack()
            let tab = app.tabBars.buttons[place].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no \(place) tab")
            tab.tap()
        } else if phone {
            app.footBack()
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

    func view(_ name: String) {
        let menu = el("calendar-view")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "the Calendar didn't open")
        // the bar above has an Agenda too, which a menu would cover: that one is pressed
        if name == "Agenda" && !phone {
            app.segmentedControls["plan-switch"].buttons[name].tap()
            sleep(2)
            return
        }
        // (where the iPad's five views stand side by side, this presses the one in the middle, and the next line the one asked for)
        let pick = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'calendar-view'", name)).firstMatch
        menu.tap()
        if !pick.waitForExistence(timeout: 4) { menu.tap() }
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "no \(name) in the view menu")
        pick.tap()
        sleep(2)
    }

    /// How full today is: in its head on the iPad, in the week strip on the iPhone ("Wed 30 Dec, today, 8h planned of about 3h free").
    private func todaysLoad() -> String {
        guard phone else { return el("cal-day-load").label }
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-' AND label CONTAINS ', today'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "the week strip has no today")
        return day.label.components(separatedBy: ", today, ").last ?? day.label
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)

        go("Calendar")
        view("3 days")
        if phone {
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'")).count, 7, "the week strip hasn't seven days")
        } else {
            XCTAssertEqual(all("cal-day-load").count, 3, "not every day of the three says how full it is")
        }
        let today = todaysLoad()
        XCTAssertTrue(today.contains("planned of") && today.contains("more than fits"), "today's eight hours aren't more than fits: \(today)")
        // the evening's blocks: the one that starts at 18:30 lies over the one from 17:00, a step in, not in half the width
        let long = app.staticTexts["Past paper 2, timed"].firstMatch, over = app.staticTexts["Reaction rates questions"].firstMatch
        XCTAssertTrue(long.exists && over.exists, "the evening's two blocks aren't both there")
        XCTAssertLessThan(over.frame.minX - long.frame.minX, 40, "the later block isn't over the earlier one, a step in")
        XCTAssertGreaterThan(over.frame.minX, long.frame.minX, "the later block isn't set in")
        let hours = app.scrollViews.allElementsBoundByIndex.first { $0.frame.height > 300 && $0.staticTexts["Past paper 2, timed"].exists }
        var ups = 0
        while let hours, !over.isHittable, ups < 5 { hours.swipeUp(velocity: .slow); ups += 1 }
        shot("load-calendar-3days-\(mode)")

        view("Day")
        // only the planned part: the free time shrinks as the clock goes on between the two looks
        func planned(_ s: String) -> String { s.components(separatedBy: " planned").first ?? s }
        XCTAssertEqual(planned(todaysLoad()), planned(today), "the day alone says something else")
        shot("load-calendar-day-\(mode)")
        view("Month")
        XCTAssertGreaterThanOrEqual(all("cal-month-load").count, 7, "the Month's days don't say how full they are")
        shot("load-calendar-month-\(mode)")
        view("Week")
        XCTAssertGreaterThan(all("cal-day-load").count, 0, "no day of the week says how full it is")
        shot("load-calendar-week-\(mode)")

        go("Planner")
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        app.planSpan("Week")
        let head = phone ? app.planDays.firstMatch : el("day-head")
        XCTAssertTrue(head.waitForExistence(timeout: 5), "no day head")
        // (the minute may have turned since the Calendar said it: the planned time is what must agree)
        let planned = today.components(separatedBy: " planned").first ?? today
        XCTAssertTrue(head.label.contains(planned), "the Planner and the Calendar disagree: \(head.label) / \(today)")
        shot("load-planner-\(mode)")
        let page = app.scrollViews.allElementsBoundByIndex.first { $0.frame.height > 300 } ?? app.scrollViews.firstMatch
        let before = head.frame.minY
        page.swipeUp(velocity: .slow)
        sleep(1)
        // (the iPad's heads don't move at all, only the lanes under them)
        if phone { XCTAssertLessThan(head.frame.minY, before, "the page didn't scroll") } else { XCTAssertEqual(head.frame.minY, before, accuracy: 2, "the heads went with the lanes") }
        // (the iPhone's days fold: their week stays in the strip)
        XCTAssertTrue(phone ? app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-day-'")).firstMatch.isHittable : head.isHittable, "the days left the screen")
        shot("load-planner-scrolled-\(mode)")
    }

    func testDayLoadLight() { run(dark: false) }
    func testDayLoadDark() { run(dark: true) }
}

final class DayLoadPhoneTests: DayLoadTests {
    override class var forPhone: Bool { true }
}
