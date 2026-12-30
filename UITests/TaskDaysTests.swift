// covers: Sources/Screens/TaskDays.swift, Sources/Screens/TasksView.swift, NC/TaskWhen.swift, NC/TaskSpot.swift
import XCTest
import UIKit

/// Tasks' line of days and its one row of controls (Dec 23 2026; the laptop's twin is nexus `desktop/tests/taskdays.mjs`), on sample
/// data: every open task stands on its day, pressing today keeps only today's under its name, a second press shows them all, a day of
/// the week ahead does the same and its chip takes it off; the filters are one panel, what is in use a chip under the controls.
/// Screenshots "days-…" (light and dark); `TaskDaysPhoneTests` runs it on the iPhone, where Later and No day slide in.
class TaskDaysTests: XCTestCase {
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

    func openTasks(dark: Bool) {
        app = XCUIApplication()
        // cards, by day, as a new device has them, whatever an earlier class left
        app.launchArguments = (dark ? ["-NexusTestDark"] : []) + ["-tasksGroup", "when", "-tasksView", "cards"]
        if phone { app.launchArguments += PhoneFolds.open }
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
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
            if !el("tasks").waitForExistence(timeout: 8) { app.buttons["sidebar-Tasks"].firstMatch.tap() }
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        openTasks(dark: dark)
        let line = el("task-days")
        XCTAssertTrue(line.waitForExistence(timeout: 8), "no line of days on Tasks")
        let today = el("days-today")
        XCTAssertTrue(today.exists && today.isHittable, "today isn't on the line")
        XCTAssertTrue(el("days-late").exists, "late isn't on the line")
        XCTAssertTrue(today.label.hasPrefix("Today, "), "today doesn't say how many: \(today.label)")
        if !phone { XCTAssertLessThanOrEqual(el("days-none").frame.maxX, line.frame.maxX + 1, "the iPad doesn't show the whole line") }
        shot("days-line-\(mode)")

        // today: only its tasks, under its name; again, and all are back
        today.tap()
        sleep(1)
        XCTAssertTrue(today.isSelected, "today isn't marked as pressed")
        XCTAssertTrue(el("used-day").waitForExistence(timeout: 4), "no chip for the pressed day")
        XCTAssertTrue(app.groupHead("when-today").exists, "the list isn't headed Today")
        XCTAssertFalse(app.groupHead("when-none").exists, "No day's tasks are still there")
        shot("days-today-\(mode)")
        today.tap()
        sleep(1)
        XCTAssertFalse(el("used-day").exists, "a second press didn't show every day again")

        // a day of the week ahead (the Unit test is planned in three days); its chip takes it off
        let ahead = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT label ENDSWITH ', 0 tasks'", "days-day-")).firstMatch
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label ENDSWITH ', 0 tasks'", "days-day-")).firstMatch.isEnabled, "a day without tasks says it can be pressed")
        XCTAssertTrue(ahead.waitForExistence(timeout: 4), "no day of the week ahead has a task")
        ahead.tap()
        sleep(1)
        let chip = el("used-day")
        XCTAssertTrue(chip.waitForExistence(timeout: 4), "no chip for the pressed day")
        shot("days-ahead-\(mode)")
        chip.tap()
        sleep(1)
        XCTAssertFalse(el("used-day").exists, "the chip didn't take the day off")

        // later and no day: beside the week on the iPad, slid in on the iPhone
        let none = el("days-none")
        if phone {
            line.swipeLeft()
            sleep(1)
            shot("days-later-\(mode)")
        }
        XCTAssertTrue(none.isHittable, "No day can't be reached")
        none.tap()
        sleep(1)
        XCTAssertTrue(app.groupHead("when-none").waitForExistence(timeout: 4), "the list isn't headed No day")
        XCTAssertFalse(app.groupHead("when-today").exists, "Today's tasks are still there")
        none.tap()
        sleep(1)

        // the filters: one panel, what is in use as a chip
        el("tasks-filter").tap()
        let chem = el("filter-ws-chemistry-hl")
        XCTAssertTrue(chem.waitForExistence(timeout: 5), "the Filter panel has no Chemistry HL")
        chem.tap()
        sleep(1)
        shot("days-filter-\(mode)")
        el("filter-done").tap()
        sleep(1)
        let used = el("used-ws-chemistry-hl")
        XCTAssertTrue(used.waitForExistence(timeout: 4), "no chip for the filter in use")
        shot("days-filtered-\(mode)")
        used.tap()
        sleep(1)
        XCTAssertFalse(el("used-ws-chemistry-hl").exists, "the chip didn't take the filter off")
    }

    func testTheLineOfDaysLight() { run(dark: false) }
    func testTheLineOfDaysDark() { run(dark: true) }
}

final class TaskDaysPhoneTests: TaskDaysTests {
    override class var forPhone: Bool { true }
}
