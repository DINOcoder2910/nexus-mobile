// covers: Sources/Calendar/{CalendarView,CalendarLeft,CalendarGrids,CalendarStore,PlaceTasks,PlanColumns,OpenTime}.swift, NC/{CalendarDays,PlanColumnsPlan,OpenDay}.swift
import XCTest

/// The Calendar's layout of Dec 28 2026 (the laptop's): one bar, the days down to the foot, the month, calendars and what shows in a
/// column at the left that folds away (a sheet on the iPhone, CalendarLayoutPhoneTests), Place tasks at the right.
/// Screenshots "layout-…".
class CalendarLayoutTests: DayLoadTests {
    func openLeft() {
        if !el("cal-small-month").exists {
            let fold = el("cal-left")
            XCTAssertTrue(fold.waitForExistence(timeout: 10), "no button for the month and calendars")
            fold.tap()
        }
        XCTAssertTrue(el("cal-small-month").waitForExistence(timeout: 5), "the month and calendars didn't open")
    }

    func closeLeft() {
        if phone { app.buttons["Done"].firstMatch.tap() } else { el("cal-left").tap() }
        XCTAssertTrue(el("cal-small-month").waitForNonExistence(timeout: 5), "the month and calendars stayed")
    }

    /// Presses a line of the left column, checks that it turned, and folds the column so the days are to be seen.
    func flip(_ id: String) {
        openLeft()
        let line = el(id)
        XCTAssertTrue(line.waitForExistence(timeout: 5), "no \(id)")
        let was = line.value as? String
        line.tap()
        sleep(1)
        XCTAssertNotEqual(el(id).value as? String, was, "\(id) didn't switch")
        closeLeft()
    }

    /// Run by the two tests every class of these has (DayLoadTests: light and dark).
    override func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        go("Calendar")
        view("3 days")
        openLeft()
        shot("layout-left-\(mode)")
        if el("cal-calendar").exists { // (none where the simulator has no calendar, or didn't let Nexus see them)
            closeLeft()
            flip("cal-calendar")
            flip("cal-calendar")
        } else {
            closeLeft()
        }

        XCTAssertGreaterThan(all("cal-open").count, 0, "no open time is lit")
        flip("cal-show-open")
        XCTAssertEqual(all("cal-open").count, 0, "the open time is still lit")
        flip("cal-show-open")
        XCTAssertGreaterThan(all("cal-open").count, 0, "the open time didn't come back")

        view("Week")
        // (on the iPhone the words are inside the button that opens the month)
        XCTAssertTrue(el("cal-range").exists || (phone && !el("cal-left").label.isEmpty), "the bar doesn't say which days these are")
        shot("layout-week-\(mode)")
        XCTAssertEqual(all("cal-ribbon").count, 7, "the week isn't seven days")
        flip("cal-show-weekends")
        XCTAssertEqual(all("cal-ribbon").count, 5, "the weekend is still in the week")
        flip("cal-show-weekends")
        XCTAssertEqual(all("cal-ribbon").count, 7, "the weekend didn't come back")

        let place = app.buttons["Place tasks"].firstMatch
        // (beside a long range of days the iPhone keeps it in the bar's ⋯)
        if phone && !place.waitForExistence(timeout: 2) { el("cal-more").tap() }
        XCTAssertTrue(place.waitForExistence(timeout: 5), "no Place tasks")
        place.tap()
        XCTAssertTrue(el("place-open").waitForExistence(timeout: 8), "Place tasks has no rows")
        shot("layout-place-\(mode)")
        app.buttons[phone ? "Close" : "Close Place tasks"].firstMatch.tap()
        XCTAssertTrue(el("place-open").waitForNonExistence(timeout: 5), "Place tasks stayed")

        view("Month")
        shot("layout-month-\(mode)")
        // a day in the small month opens that day
        openLeft()
        el("cal-small-day").tap()
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 5) && el("calendar-view").label.contains("Day"), "a day of the small month didn't open")
    }

    func testCompact() {
        more = ["-NexusTestLayoutCompact"]
        launch(dark: true)
        go("Calendar")
        view("Week")
        XCTAssertTrue(el("cal-day-load").waitForExistence(timeout: 5), "the days don't say how full they are")
        shot("layout-compact-week")
        openLeft()
        shot("layout-compact-left")
        closeLeft()
    }
}
