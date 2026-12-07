// covers: Sources/Habits/**, NC/HabitBoard.swift
import XCTest
import UIKit

/// Habits on the iPad (this class) and the iPhone (HabitsPhoneTests), on the sample folder's three habits (Drink water, with three
/// glasses the laptop logged today; Read before bed; Study 3 hours): a press on Drink water makes it four of eight (this device's
/// line adds up with the laptop's), ⋯ › Rest day today on Read before bed, and Log last night under Sleep and study. On a core
/// older than the laptop's (no habits commands yet) the page lists the habits' names and says so. "habits-…" / "phone-habits-…"
/// screenshots are in ui-check's log.
class HabitsTests: XCTestCase {
    let app = XCUIApplication()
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

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The sidebar's Habits row (under More on the iPhone), opened.
    func openHabits() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        XCTAssertTrue(element("today-list").waitForExistence(timeout: 20), "Today isn't up")
        if phone {
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
            more.tap()
        }
        var row = app.buttons["sidebar-habits"].firstMatch
        if !row.waitForExistence(timeout: 15) { row = app.buttons["Habits"].firstMatch }
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Habits row in the sidebar")
        row.tap()
    }

    func testHabits() {
        openHabits()
        XCTAssertTrue(element("habits-lede").waitForExistence(timeout: 15), "the Habits page")
        let water = element("habit-press-water")
        guard water.waitForExistence(timeout: 10) else {
            // this device's core is older than the laptop's: the names from habits.yaml, and why there are no rings
            XCTAssertTrue(element("habits-older-core").waitForExistence(timeout: 5), "neither rings nor the older-core note")
            XCTAssertTrue(app.staticTexts["Drink water"].exists, "the habits' names from the file")
            shot("habits-older-core")
            return
        }
        // the laptop's three glasses, and one press here makes four
        let meta = element("habit-meta-water")
        XCTAssertTrue(meta.label.contains("3 of 8"), "the laptop's glasses: \(meta.label)")
        shot("habits")
        water.tap()
        let four = NSPredicate(format: "label CONTAINS '4 of 8'")
        expectation(for: four, evaluatedWith: meta)
        waitForExpectations(timeout: 10)
        // a rest day on Read before bed keeps its streak
        let more = element("habit-more-read")
        XCTAssertTrue(more.waitForExistence(timeout: 5), "⋯ on Read before bed")
        more.tap()
        let rest = app.buttons["Rest day today"]
        XCTAssertTrue(rest.waitForExistence(timeout: 5), "Rest day today in its menu")
        rest.tap()
        let readMeta = element("habit-meta-read")
        expectation(for: NSPredicate(format: "label CONTAINS 'rest day'"), evaluatedWith: readMeta)
        waitForExpectations(timeout: 10)
        // last night, typed in, beside the hours studied
        let log = element("habit-sleep-log")
        var swipes = 0
        while !(log.exists && log.isHittable) && swipes < 4 {
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(log.exists, "Log last night under Sleep and study")
        log.tap()
        let save = element("habit-sleep-save")
        XCTAssertTrue(save.waitForExistence(timeout: 5), "the sleep sheet")
        shot("habits-sleep")
        save.tap()
        let sum = element("habit-ss-sum")
        expectation(for: NSPredicate(format: "label CONTAINS 'sleep 8h a night'"), evaluatedWith: sum)
        waitForExpectations(timeout: 10)
        shot("habits-logged")
    }
}

final class HabitsPhoneTests: HabitsTests {
    override class var forPhone: Bool { true }
}
