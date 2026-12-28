// covers: @today
import XCTest
import UIKit

/// Today in the one task order (NexusCore DayOrder.swift, the laptop's dayorder.js), on sample data with today's order dragged on the
/// laptop (-NexusTestDayOrder, TestHooks.dayOrder): by time, a time Claude suggests counting as one (NexusCore byTime, since Today was
/// redrawn, Dec 28 2026), so "Q1–5" (16:00) comes after what is suggested before it and before what has no time; and the dragged order,
/// which puts "Try the iPad planner" before "Redox worksheet" although the file has them the other way round. `ui-check.yml` runs this class on the iPad and
/// `DayOrderPhoneTests` on the iPhone; their "dayorder-…" / "phone-dayorder-…" screenshots are printed into its log.
class DayOrderTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestDayOrder"]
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

    /// The time on a title's row, its own or a suggested one, in minutes; nil when it has none. The app's day ends at 4 am, so what is
    /// before that counts as late.
    func time(of title: XCUIElement, in list: XCUIElement) -> Int? {
        let said = list.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ["row-time", "row-suggested"])).allElementsBoundByIndex
        // beside the title or right under it, never the row above's
        let top = title.frame.minY - 4, mid = title.frame.midY
        guard let near = said.filter({ $0.frame.midY >= top }).min(by: { abs($0.frame.midY - mid) < abs($1.frame.midY - mid) }),
              abs(near.frame.midY - mid) < 36,
              let r = near.label.range(of: "[0-9]{1,2}(:[0-9]{2})?[ap]m", options: .regularExpression) else { return nil }
        let words = near.label[r], parts = words.dropLast(2).split(separator: ":").compactMap { Int($0) }
        let m = (parts[0] % 12 + (words.hasSuffix("pm") ? 12 : 0)) * 60 + (parts.count > 1 ? parts[1] : 0)
        return m < 4 * 60 ? m + 24 * 60 : m
    }

    func testTodayFollowsTheDayOrder() {
        // in the list itself (Next up, the day's hours and Tomorrow can show the same titles)
        let list = app.otherElements["today-list"].firstMatch
        let timed = list.staticTexts["Q1–5"].firstMatch
        let dragged = list.staticTexts["Try the iPad planner"].firstMatch
        let other = list.staticTexts["Redox worksheet"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 20), "Today isn't up")
        // the system's notifications question (the reminders ask on a first launch) would cover the screenshot
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        sleep(2)
        XCTAssertTrue(timed.exists && dragged.exists, "the plan's rows aren't all there")
        let four = 16 * 60
        XCTAssertEqual(time(of: timed, in: list), four, "Q1–5 doesn't say 4pm")
        for (row, name) in [(dragged, "Try the iPad planner"), (other, "Redox worksheet")] {
            let at = time(of: row, in: list)
            if (at ?? .max) < four { XCTAssertLessThan(row.frame.minY, timed.frame.minY, "\(name), suggested before 4pm, is under Q1–5") }
            else { XCTAssertLessThan(timed.frame.minY, row.frame.minY, "Q1–5 is under \(name), which is later or has no time") }
        }
        XCTAssertLessThan(dragged.frame.minY, other.frame.minY, "the order dragged on the laptop wins over file order")
        shot("dayorder-today")
    }
}

final class DayOrderPhoneTests: DayOrderTests {
    override class var forPhone: Bool { true }
}
