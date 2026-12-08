// covers: Sources/Habits/*.swift, Sources/Store/NexusStore.swift, NC/HabitBoard.swift
import XCTest
import UIKit

/// Habits and Capture anything (Dec 7 2026, the laptop's Habits screen and Capture › Sort it brought over), on sample data: a
/// starter habit added and pressed twice (2 of 8 glasses), last night's sleep logged beside the day's study, and a typed thing
/// sorted into a task and taken back with one Undo (-NexusClaudeDemo: a made-up plan, Claude never called). Screenshots are
/// "habits-…" (iPad) and "phone-habits-…" (iPhone) in the ui-check log.
class HabitsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusClaudeDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-habits-" : "habits-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    var field: XCUIElement { app.textFields["go-field"].firstMatch }

    /// Go anywhere (the iPhone's row on Subjects, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["go-anywhere-row"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Go anywhere row on Subjects")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "the box stayed open")
        sleep(1)
    }

    func waitLabel(_ e: XCUIElement, _ words: String, _ why: String) {
        let has = NSPredicate(format: "label CONTAINS %@", words)
        let x = expectation(for: has, evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 10), .completed, why + " (\(e.exists ? e.label : "not there"))")
    }

    func testHabitsStarterPressesAndSleep() {
        go("habits", "go-p-habits")
        let starter = app.buttons.matching(identifier: "habit-starter").matching(NSPredicate(format: "label CONTAINS %@", "Drink water")).firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 10), "no Drink water starter on an empty Habits")
        shot("start")
        starter.tap()
        let press = app.buttons["habit-press-drink-water"].firstMatch
        XCTAssertTrue(press.waitForExistence(timeout: 10), "Drink water didn't become a habit")
        press.tap()
        sleep(1)
        press.tap()
        waitLabel(el("habit-sub-drink-water"), "2 of 8", "two presses are 2 of 8 glasses")
        shot("pressed")
        let log = el("habit-sleep-log")
        XCTAssertTrue(log.waitForExistence(timeout: 5), "no Log last night")
        log.tap()
        let save = app.buttons["habit-sleep-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Log last night didn't open")
        save.tap()
        XCTAssertTrue(el("habit-bars").waitForExistence(timeout: 10), "no sleep bars after logging a night")
        waitLabel(el("habit-bars"), "8h", "last night is 23:00 to 07:00")
        shot("sleep")
    }

    func testCaptureAnythingSortsAndUndoes() {
        if phone {
            let camera = app.buttons["phone-sortit"].firstMatch
            XCTAssertTrue(camera.waitForExistence(timeout: 8), "no Capture anything button over the +")
            camera.tap()
        } else {
            go("capture anything", "go-sort-it")
        }
        let words = el("sortit-field")
        XCTAssertTrue(words.waitForExistence(timeout: 8), "Capture anything didn't open")
        words.tap()
        words.typeText("physics sheet by friday")
        shot("sortit")
        app.buttons["sortit-go"].firstMatch.tap()
        let filed = el("sortit-filed")
        XCTAssertTrue(filed.waitForExistence(timeout: 15), "nothing was filed")
        // (the id lands on the List row, whose label is its state, "Selected": the row's words are read as a static text)
        let task = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Task: ")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10), "the sheet didn't become a task")
        shot("sortit-filed")
        let undo = app.buttons["sortit-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(el("sortit-undone").waitForExistence(timeout: 8), "Undo didn't take it back")
        shot("sortit-undone")
    }
}

final class HabitsPhoneTests: HabitsPadTests {
    override class var forPhone: Bool { true }
}
