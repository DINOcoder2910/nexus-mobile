// covers: Sources/Calendar/{CalendarView,CalendarStore}.swift, NC/CalendarWords.swift
import XCTest

/// The Calendar's head on the iPad (this class) and the iPhone (CalendarHeadPhoneTests), as the laptop's since round 5: one line
/// at the foot (the Week's room, else "3 events today", "No events today") or, when something is wrong (no access yet, access refused, no calendar on
/// the device, every calendar switched off), a card of its own with the one button that fixes it, never both. The simulator
/// may or may not have allowed calendar access, so the test checks whichever shows. Screenshots "cal-head-…".
class CalendarHeadTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "phone-" : "") + name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testTheCalendarSaysTodayInOneLineOrShowsWhatIsWrong() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        if phone {
            let tab = app.tabBars.buttons["Calendar"]
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Calendar tab")
            tab.tap()
        } else {
            let row = app.staticTexts["Calendar"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "the sidebar has no Calendar")
            row.tap()
        }
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 15), "the Calendar didn't open")
        sleep(1)
        // (the iPhone's page has no foot line since Dec 30 2026: it stands at the top of Month and calendars)
        if phone { el("cal-left").tap(); sleep(1) }
        let lede = el("cal-sum")
        let problems: [String] = ["notAsked", "noAccess", "noCalendars", "allHidden"]
        var shown: [String] = []
        for p in problems where el("cal-problem-\(p)").exists { shown.append(p) }
        XCTAssertTrue(lede.exists || !shown.isEmpty, "neither today's line nor a problem card")
        XCTAssertFalse(lede.exists && !shown.isEmpty, "the line and a card at once: \(shown)")
        XCTAssertLessThanOrEqual(shown.count, 1, "one problem card at a time: \(shown)")
        if lede.exists {
            let words = lede.label
            // the Week says the room left in it, the other views today
            let week = words.contains("unplanned this week") || words.contains("free time is all planned")
            XCTAssertTrue(week || words.hasSuffix("today.") || words.contains("today ·"), "the line says neither the week nor today: \(words)")
            XCTAssertFalse(words.contains("\n"), "one line")
        } else {
            XCTAssertTrue(el("cal-problem-fix").exists, "the card has no button")
        }
        shot("cal-head")
    }
}

final class CalendarHeadPhoneTests: CalendarHeadTests {
    override class var forPhone: Bool { true }
}
