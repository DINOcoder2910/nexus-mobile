// covers: Sources/Common/TaskDetailView.swift, NC/TaskFields.swift
import XCTest

/// Changing a saved thing later on the iPad (Dec 5 2026, the laptop's "change later" round): a task's Repeats sets the days a weekly
/// one falls on and the day it ends, then takes the end off and goes back to Never, so the shared sample folder ends as it began.
/// Decisions (Change… / Remove) are in WorkstreamsAndPlannerTests, a grade's fix and hide in EconTests. Screenshots "change-…".
/// Skips itself on the iPhone.
final class ChangeLaterPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSlowToast"]  // the Undo bar stays 12 s, so the checks before Undo don't outlast it
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    /// Scrolls the task panel until the element can be tapped, clear of the foot (the Undo bar sits there).
    func reach(_ e: XCUIElement, _ why: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 8), why)
        let panels = app.scrollViews.containing(.any, identifier: "panel-title").allElementsBoundByIndex
        let panel = panels.last ?? app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch
        var swipes = 0
        while !(e.isHittable && e.frame.maxY < app.frame.height * 0.8) && swipes < 8 { panel.swipeUp(velocity: .slow); sleep(1); swipes += 1 }
        XCTAssertTrue(e.isHittable, why)
    }

    func tap(_ id: String, _ why: String) {
        reach(el(id), why)
        el(id).tap()
        sleep(1)
    }

    func testRepeatDaysAndEnd() {
        launch()
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
        let lab = app.staticTexts["Lab report"].firstMatch
        var swipes = 0
        while !(lab.waitForExistence(timeout: 2) && lab.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(lab.exists, "no Lab report card")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")

        // weekly: the days it falls on appear; Tue and Thu
        tap("repeat-week", "no Weekly under Repeats")
        XCTAssertTrue(el("repeat-days").waitForExistence(timeout: 8), "no days for a weekly repeat")
        tap("repeat-on-tue", "no Tu")
        tap("repeat-on-thu", "no Th")
        XCTAssertTrue(el("repeat-on-thu").isSelected, "Th isn't on")
        XCTAssertTrue(el("repeat-on-tue").isSelected, "Tu isn't on")
        // Undo on the bar takes the last day back off
        // two Undo bars can show: the task sheet's own and the Tasks screen's behind the sheet (train 3 run 3: firstMatch took
        // the one behind, which can't be tapped): tap the one that can be
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "no Undo after a repeat day")
        let undo = app.buttons.matching(NSPredicate(format: "label == 'Undo'")).allElementsBoundByIndex.first(where: { $0.isHittable }) ?? app.buttons["Undo"].firstMatch
        undo.tap()
        sleep(1)
        XCTAssertFalse(el("repeat-on-thu").isSelected, "Undo left Th on")
        XCTAssertTrue(el("repeat-on-tue").isSelected, "Undo took Tu off too")
        tap("repeat-on-thu", "no Th")

        // and the day it ends
        tap("repeat-until-in", "no box for the day it ends")
        el("repeat-until-in").typeText("19 dec\n")
        XCTAssertTrue(el("repeat-until").waitForExistence(timeout: 8), "the end day isn't shown")
        reach(el("repeat-until"), "the end day can't be seen")
        shot("change-repeat-days")
        tap("repeat-until-clear", "no way to keep repeating")
        XCTAssertTrue(el("repeat-until-in").waitForExistence(timeout: 8), "the end day stayed on")

        // back as it was
        tap("repeat-never", "no Never")
        XCTAssertTrue(el("repeat-days").waitForNonExistence(timeout: 8), "the days stayed after Never")
    }
}
