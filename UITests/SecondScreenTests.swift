// covers: Sources/Screens/SecondScreenView.swift, Sources/Shell/ScreenNames.swift
import XCTest
import UIKit

/// The Second screen on the iPad and iPhone (Dec 16 2026): the laptop's calm page for a device propped beside it, made of Today's
/// own parts. Go anywhere › Second screen opens it; the day shows the time, tasks done of today and Today's list (a row ticks and
/// opens its task); Next up's Start turns it to the timer in focus (its clock inside a big ring, the task, Stop), and Stop turns it back to the day.
/// Screenshots are "second-…" (iPad) and "phone-second-…" (iPhone) in the ui-check log.
class SecondScreenPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-second-" : "second-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
    }

    /// The first task title in the Second screen's list (not its head words).
    func firstRowTitle() -> XCUIElement? {
        let texts = el("s2-list").staticTexts.allElementsBoundByIndex
        // a row now carries chips and a time beside its title (the one task row): the title is the longest words in the list
        return texts.filter { t in
            let l = t.label
            return !l.isEmpty && l != "Today's list" && !l.hasSuffix(" left") && !l.hasSuffix(" more on Today")
        }.max { $0.label.count < $1.label.count }
    }

    func testTheDayAndTheTimerFromTodaysOwnParts() {
        go("second screen", "go-p-second")
        XCTAssertTrue(el("s2-time").waitForExistence(timeout: 10), "the Second screen's time")
        // a timer another test left running: stop it, so the page is the day
        if el("s2-stop").waitForExistence(timeout: 2) { el("s2-stop").tap() }
        XCTAssertTrue(el("s2-tasks").waitForExistence(timeout: 10), "tasks done of today")
        XCTAssertTrue(el("s2-list").waitForExistence(timeout: 10), "Today's list")
        XCTAssertTrue(el("s2-capture").exists, "Capture in the head")
        shot("day")

        // Next up's Start: the page turns to the timer, with Stop
        let start = el("next-start")
        var swipes = 0
        while start.exists && !start.isHittable && swipes < 4 { app.swipeUp(velocity: .slow); swipes += 1 }
        if start.waitForExistence(timeout: 4) {
            start.tap()
            XCTAssertTrue(el("s2-clock").waitForExistence(timeout: 10), "the timer's clock")
            XCTAssertTrue(el("s2-timer-task").exists, "the task on the clock")
            // in focus (Dec 21): the clock sits inside the big ring in the middle of the page
            let ringBox: CGRect = el("s2-ring").frame
            let clockBox: CGRect = el("s2-clock").frame
            XCTAssertTrue(ringBox.height >= 200, "the ring is the biggest thing on the page: \(ringBox)")
            XCTAssertTrue(ringBox.contains(CGPoint(x: clockBox.midX, y: clockBox.midY)), "the clock is inside the ring: \(ringBox) \(clockBox)")
            shot("timer")
            el("s2-stop").tap()
            XCTAssertTrue(el("s2-tasks").waitForExistence(timeout: 10), "Stop turns it back to the day")
        }

        // a row of Today's list opens its task, as on Today
        var tries = 0
        while firstRowTitle().map({ !$0.isHittable }) ?? true, tries < 6 { app.swipeUp(velocity: .slow); tries += 1 }
        guard let row = firstRowTitle() else { XCTFail("no task in the Second screen's list"); return }
        row.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "a row didn't open its task")
        shot("task")
    }
}

final class SecondScreenPhoneTests: SecondScreenPadTests {
    override class var forPhone: Bool { true }
}
