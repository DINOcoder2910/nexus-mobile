// covers: @tasks, @today, Sources/Common/TaskDetailView.swift, Sources/Screens/{TodayView,TasksView}.swift, Packages/NexusCore/Sources/NexusCore/{Sometime,TodayPlan,TaskLenses}.swift
import XCTest
import UIKit

/// Plan for a week or a month with no day (Dec 17 2026, the laptop's Sometime): a task captured with no date gets "This week" in
/// its panel, shows on Tasks' Sometime lens, waits in Today's "This week" fold, and the fold's Today plans it today (it leaves the
/// fold). Screenshots "sometime-…" ("phone-sometime-…" on the iPhone, `SometimePhoneTests`) are printed in the UI check log.
/// The capture line has no date words, so it doesn't lean on the Rust core's capture reading this week.
class SometimeTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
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

    func openTasks() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Tasks"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
    }

    func openToday() {
        if phone {
            let tab = app.tabBars.buttons["Today"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 8), "no Today tab")
            tab.tap()
        } else {
            let row = app.staticTexts["Today"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Today in the sidebar")
            row.tap()
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        sleep(2)
    }

    func testWeekWithNoDay() {
        openTasks()
        // a new task (the sample folder is shared by the tests on one simulator, so the title carries the run's time)
        let title = "Sort the desk drawer \(Int(Date().timeIntervalSince1970) % 100000)"
        el("new-task").tap()
        let field = el("capture-field")
        XCTAssertTrue(field.waitForExistence(timeout: 8), "capture didn't open")
        field.tap()
        field.typeText("task: " + title)
        sleep(1)
        app.buttons["Add"].firstMatch.tap()
        sleep(1)
        let close = app.buttons["Close"].firstMatch
        if close.waitForExistence(timeout: 4) { close.tap() }
        sleep(1)

        // its panel: This week
        let card = app.staticTexts[title].firstMatch
        var swipes = 0
        while !(card.waitForExistence(timeout: 2) && card.isHittable) && swipes < 10 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(card.exists, "the new task's card isn't on Tasks")
        card.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")
        let row = el("panel-sometime")
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { app.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(row.exists, "no Sometime row in the panel")
        let week = row.buttons["This week"].firstMatch
        XCTAssertTrue(week.exists, "no This week choice")
        week.tap()
        sleep(1)
        shot("sometime-panel")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)

        // Tasks' Sometime lens lists it
        let lens = el("lens-Sometime")
        XCTAssertTrue(lens.waitForExistence(timeout: 5), "no Sometime lens")
        var drags = 0
        while !lens.isHittable && drags < 3 { el("lens-All").swipeLeft(); drags += 1 }
        lens.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5), "the Sometime lens doesn't list it")
        shot("sometime-lens")

        // Today's This week fold holds it; Today plans it today and it leaves the fold
        openToday()
        let toggle = el("sometime-toggle")
        var ups = 0
        while !(toggle.exists && toggle.isHittable) && ups < 8 { app.scrollViews.firstMatch.swipeUp(velocity: .slow); ups += 1 }
        XCTAssertTrue(toggle.exists, "no This week fold on Today")
        toggle.tap()
        sleep(1)
        // a row's title is its button's label (with the list's name and "this week" after it)
        let mine = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "the fold doesn't list it")
        shot("sometime-today")
        let plan = app.descendants(matching: .any).matching(identifier: "sometime-row")
            .containing(NSPredicate(format: "label CONTAINS %@", title)).descendants(matching: .any)["sometime-today"].firstMatch
        let anyPlan = el("sometime-today")
        (plan.exists ? plan : anyPlan).tap()
        sleep(2)
        let still = app.descendants(matching: .any).matching(identifier: "sometime-row")
            .containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertFalse(still.exists, "planned today, it is still in the This week fold")
        shot("sometime-today-planned")
    }
}

final class SometimePhoneTests: SometimeTests {
    override class var forPhone: Bool { true }
}
