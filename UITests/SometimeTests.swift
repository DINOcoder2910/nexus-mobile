// covers: @tasks, @today, Sources/Common/{TaskDetailView,TaskFactLines}.swift, Sources/Screens/{TodayView,TasksView,TaskViewsMenu}.swift, Packages/NexusCore/Sources/NexusCore/{Sometime,TodayPlan,TaskLenses,TaskViews}.swift
import XCTest
import UIKit

/// Plan for a week or a month with no day (Dec 17 2026, the laptop's Sometime): a task captured with no date gets "This week" in
/// its panel, shows on Tasks' Sometime lens, waits in Today's "This week" fold, and the fold's Today plans it today (it leaves the
/// fold). Screenshots "sometime-…" ("phone-sometime-…" on the iPhone, `SometimePhoneTests`) are printed in the UI check log.
/// The capture line has no date words, so it doesn't lean on the Rust core's capture reading this week. `testViewsShared`: Tasks'
/// Views saves the lens under a name in the data folder (the laptop's views/tasks.json, backend taskViews) and brings it back.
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
        // (train 19: there, then gone by the tap on a Mac that ran two tests at once: opened again)
        sleep(1)
        if !field.exists { el("new-task").tap(); _ = field.waitForExistence(timeout: 8) }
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
        openFact("sometime", in: app)
        let row = el("panel-sometime")
        XCTAssertTrue(slideTask(to: row, in: app), "no Sometime row in the panel")
        let week = row.buttons["This week"].firstMatch
        XCTAssertTrue(week.exists, "no This week choice")
        week.tap()
        sleep(1)
        shot("sometime-panel")
        closePanel(in: app)
        sleep(1)

        // Tasks' Sometime lens lists it
        let lens = el("lens-Sometime")
        XCTAssertTrue(lens.waitForExistence(timeout: 5), "no Sometime lens")
        var drags = 0
        // swipe the strip by a lens that is on screen: lens-All can already be scrolled out of it (train 18 run 1: "visible frame is empty")
        while !lens.isHittable && drags < 6 {
            var grip: XCUIElement?
            for name in ["All", "Deadlines", "Waiting on", "No date", "Slipped", "Untouched", "Done"] where grip == nil {
                let b = el("lens-" + name)
                if b.exists && b.isHittable { grip = b }
            }
            grip?.swipeLeft(velocity: .slow)
            drags += 1
        }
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

    /// Views (Dec 17 2026): Slipped saved as a view, back to All, the view brings Slipped back; Forget takes it off again
    func testViewsShared() {
        openTasks()
        let name = "Catch up \(Int(Date().timeIntervalSince1970) % 100000)"
        let slipped = el("lens-Slipped")
        XCTAssertTrue(slipped.waitForExistence(timeout: 5), "no Slipped lens")
        slipped.tap()
        sleep(1)
        shot("slipped-lens") // the missed plans too, as Today's Slipped and Home's count have them
        let menu = el("tasks-views")
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "no Views menu (the core needs taskViews: nexus taskviews.rs)")
        menu.tap()
        let save = app.buttons["Save this view…"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 4), "Views has no Save this view")
        save.tap()
        let field = app.alerts["Name this view"].textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4), "no name box")
        field.typeText(name)
        app.alerts["Name this view"].buttons["Save"].tap()
        sleep(1)
        el("lens-All").tap()
        sleep(1)
        menu.tap()
        let saved = app.buttons[name].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 4), "the saved view isn't in Views")
        shot("views-menu")
        saved.tap()
        sleep(1)
        XCTAssertTrue(el("lens-Slipped").isSelected, "the view didn't bring Slipped back")
        shot("views-applied")
        menu.tap()
        let forget = app.buttons["Forget"].firstMatch
        XCTAssertTrue(forget.waitForExistence(timeout: 4), "no Forget")
        forget.tap()
        let gone = app.buttons[name].firstMatch
        XCTAssertTrue(gone.waitForExistence(timeout: 4), "Forget doesn't list the view")
        gone.tap()
        // Forget is written to the data folder first, then Views is read again: a slow Mac takes a while, so look a few times
        var left = true
        var looks = 0
        while left && looks < 5 {
            looks += 1
            sleep(2)
            menu.tap()
            left = app.buttons[name].firstMatch.waitForExistence(timeout: 2)
            // (close the menu: a tap beside it)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        }
        XCTAssertFalse(left, "Forget left it in Views")
    }
}

final class SometimePhoneTests: SometimeTests {
    override class var forPhone: Bool { true }
}
