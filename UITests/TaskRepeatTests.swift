// covers: Sources/Common/{TaskFactLines,TaskRow}.swift, Sources/Screens/{TodayView,TodayParts}.swift, NC/{Repeat,TaskFact,TodayPlan}.swift
import XCTest

/// Tasks that repeat every few weeks, monthly and yearly (Jan 2 2027, the laptop's Repeats): setting every 2 weeks and a month's day,
/// and a missed one that stays on Today, saying its day, until it is ticked. Screenshots "repeat-…" ("phone-repeat-…" on the iPhone).
class TaskRepeatTests: XCTestCase {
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

    func launch(_ more: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-taskOpen", phone ? "overlay" : "side"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 40), "Today isn't up")
    }

    func press(_ id: String) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(slideTask(to: b, in: app), "no \(id)")
        b.tap()
        usleep(700_000)
    }

    /// What the Repeats line says comes to hold these words.
    func says(_ words: String, _ why: String) {
        let line = app.buttons.matching(identifier: "fact-every").matching(NSPredicate(format: "value CONTAINS %@", words)).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8), "\(why): \(app.buttons["fact-every"].firstMatch.value ?? "")")
    }

    func testEveryTwoWeeksAndMonthly() {
        launch(["-NexusTestDark"])
        XCTAssertTrue(app.goStraight(to: "nexus://task/smap6", until: el("panel-title")), "the task didn't open")
        openFact("every", in: app)
        press("repeat-week")
        press("repeat-more")
        says("Every 2 weeks on ", "one further apart isn't every 2 weeks")
        XCTAssertTrue(el("repeat-next").waitForExistence(timeout: 5), "its next day isn't said")
        for id in ["repeat-less", "repeat-more"] {
            let size = app.buttons[id].firstMatch.frame.size
            XCTAssertTrue(size.width >= 43.5 && size.height >= 43.5, "\(id) is too small to press: \(size)")
        }
        shot("repeat-two-weeks-dark")
        press("repeat-months")
        says("Monthly on the ", "Monthly didn't set it")
        press("repeat-on-last")
        says("Monthly on the last day", "the last day wasn't taken")
        shot("repeat-month-dark")
        press("repeat-never")
        says("Never", "Never left it repeating")
    }

    func testAMissedOneStaysOnToday() {
        launch(["-NexusTestDark", "-NexusTestMissedRepeat"])
        let chip = app.descendants(matching: .any).matching(identifier: "tl-chip-missed").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 20), "the missed rent isn't on Today with its day")
        XCTAssertTrue(chip.label.contains("for "), "the chip says \(chip.label)")
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Pay the hall rent'")).firstMatch
        XCTAssertTrue(title.exists, "no Pay the hall rent on Today")
        shot("repeat-missed-today-dark")
        // ticked late it is that day's, so nothing waits any more; unticked, it waits again
        title.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 10), "the task didn't open")
        factLine("every", in: app)
        says("  for ", "the opened task doesn't say the missed day")
        shot("repeat-missed-open-dark")
        let done = app.buttons["panel-tick"].firstMatch
        done.tap()
        let waits = app.buttons.matching(identifier: "fact-every").matching(NSPredicate(format: "value CONTAINS '  for '")).firstMatch
        XCTAssertTrue(waits.waitForNonExistence(timeout: 8), "ticked, the missed day still waits")
        done.tap()
        XCTAssertTrue(waits.waitForExistence(timeout: 8), "unticked, the missed day didn't come back")
    }
}

final class TaskRepeatPhoneTests: TaskRepeatTests {
    override class var forPhone: Bool { true }
}
