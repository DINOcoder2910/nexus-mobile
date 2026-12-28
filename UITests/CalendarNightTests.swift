// covers: Sources/Calendar/{CalendarView,CalendarGrids}.swift, NC/{Planning,Days}.swift
import XCTest

/// The Calendar after midnight (Dec 28 2026): the app's day is still the day before's until 4 am, but a calendar shows real dates, so
/// the time line, today's mark and the days shown are the clock's. The app runs in a time zone where it is past 2 at night now.
/// Screenshots "night-…".
class CalendarNightPadTests: DayLoadTests {
    /// Hours from UTC to a place where the clock says two at night.
    private let offset: Int = {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let n = 2 - utc.component(.hour, from: Date())
        return n < -12 ? n + 24 : n
    }()

    override func launch(dark: Bool) {
        app = XCUIApplication()
        // (a zone's name has its sign the other way round: Etc/GMT-5 is five hours ahead)
        app.launchEnvironment["TZ"] = offset == 0 ? "Etc/GMT" : "Etc/GMT\(offset > 0 ? "-" : "+")\(abs(offset))"
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-NexusTestSchoolWeek", "-NexusTestFullDays"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    override func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        go("Calendar")
        view("3 days")
        var there = Calendar(identifier: .gregorian)
        there.timeZone = TimeZone(secondsFromGMT: offset * 3600)!
        let day = there.component(.day, from: Date())
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ', today'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "no day is marked as today")
        XCTAssertTrue(today.label.split(whereSeparator: { !$0.isNumber }).contains { Int($0) == day }, "today is \(today.label), the clock's date is the \(day)")
        XCTAssertTrue(el("cal-now").waitForExistence(timeout: 5), "no time line after midnight")
        shot("night-3days-\(mode)")
        view("Week")
        XCTAssertTrue(el("cal-now").waitForExistence(timeout: 5), "no time line in the week")
        shot("night-week-\(mode)")
    }
}

final class CalendarNightPhoneTests: CalendarNightPadTests {
    override class var forPhone: Bool { true }
}
