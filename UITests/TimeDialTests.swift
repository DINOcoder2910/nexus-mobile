// covers: Sources/Time/**, NC/{TimeDial,TimeLog,TimeMap}.swift
import XCTest
import UIKit

extension XCUIApplication {
    /// The page moved up by a drag at its right edge: one across the dial's ring would turn the dial instead.
    func swipeUpBesideTheDial() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.75))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    /// Time's tabs in its bar (over the page on the iPhone): "Timer", "Sessions", "Goals".
    func timeTab(_ name: String) {
        let tab = segmentedControls.buttons[name].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 8), "Time has no \(name) tab")
        tab.tap()
    }

    /// Hours into one of Goals' boxes in place of what it says ("" for none), kept with Return.
    func typeHours(_ hours: String, in box: XCUIElement) {
        for _ in 0..<4 where !((box.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) {
            // (at its right end, so the caret lands after what stands there)
            box.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            _ = keyboards.firstMatch.waitForExistence(timeout: 8)
        }
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + hours + "\n")
        _ = keyboards.firstMatch.waitForNonExistence(timeout: 5)
    }

    /// A focus another test ended with no note asks what got done where the dial stands: Skip.
    func skipFocusQuestion() {
        let skip = buttons["focus-skip"].firstMatch
        var asked = 0
        while skip.waitForExistence(timeout: 2) && asked < 4 { skip.tap(); asked += 1 }
    }
}

/// The Time screen's dial (Dec 22 2026, as the laptop's): a length set on it starts a focus, no end a plain timer, and the same card
/// is then the clock, with a break and back. The iPhone's class says the same steps there; "time-dial-…" screenshots go in the log.
class TimeDialTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The Time screen with nothing running, through its link.
    private func openResting(dark: Bool = false) {
        openTime(["-NexusTestTime"] + (dark ? ["-NexusTestDark"] : []))
        let stop = app.buttons["time-stop"].firstMatch
        if stop.waitForExistence(timeout: 5) { stop.tap(); sleep(1) }
        app.skipFocusQuestion()
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForExistence(timeout: 8), "no dial to start from")
    }

    /// The Time screen through its link.
    private func openTime(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.alerts.firstMatch.answerIfAsked()
        sleep(1)
        app.open(URL(string: "nexus://time")!)
        let open = springboard.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3) { open.tap() }
        XCTAssertTrue(app.staticTexts["time-hero"].firstMatch.waitForExistence(timeout: 10), "the Time screen didn't open")
    }

    private var dial: XCUIElement { app.descendants(matching: .any)["time-dial"].firstMatch }

    /// A place on the ring, by the minute it stands at.
    private func onRing(_ minute: Double) -> XCUICoordinate {
        let a: Double = minute / 60 * 2 * Double.pi - Double.pi / 2
        let far: Double = 142.0 / 360.0
        return dial.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + far * cos(a), dy: 0.5 + far * sin(a)))
    }

    private func says(_ value: String) -> Bool {
        let p = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [expectation(for: p, evaluatedWith: dial)], timeout: 5) == .completed
    }

    /// What stands under the running clock.
    private func under(_ words: String) -> Bool {
        let p = NSPredicate(format: "identifier == 'time-dial-under' AND label BEGINSWITH %@", words)
        return app.staticTexts.matching(p).firstMatch.waitForExistence(timeout: 5)
    }

    func testTheDialStartsAFocus() {
        openResting()
        app.buttons["time-dial-25"].firstMatch.tap()
        XCTAssertTrue(says("25 minutes"), "the dial's value: \(String(describing: dial.value))")
        shot("time-dial-1-resting")

        // turned by its knob to 40; the page under it stays where it was
        let top = dial.frame.minY
        // (held before it lets go: a quick one ended a step short on the smaller ring)
        onRing(25).press(forDuration: 0.1, thenDragTo: onRing(40), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(says("40 minutes"), "turned to 40, the dial says \(String(describing: dial.value))")
        XCTAssertEqual(dial.frame.minY, top, accuracy: 2, "turning the dial scrolled the page")
        shot("time-dial-2-set")

        // a tap on the ring sets it there; a length under it; no end
        onRing(15).tap()
        XCTAssertTrue(says("15 minutes"), "a tap on the ring at 15 says \(String(describing: dial.value))")
        app.buttons["time-dial-0"].firstMatch.tap()
        XCTAssertTrue(says("No end"))
        app.buttons["time-dial-50"].firstMatch.tap()
        XCTAssertTrue(says("50 minutes"))

        app.buttons["time-dial-start"].firstMatch.tap()
        XCTAssertTrue(app.buttons["time-stop"].firstMatch.waitForExistence(timeout: 5), "Start started nothing")
        XCTAssertTrue(under("left of 50 minutes"), "a length on the dial isn't a focus")
        sleep(1)
        shot("time-dial-3-running")

        // a break, and back to the same thing with no end
        app.buttons["time-break"].firstMatch.tap()
        let back = app.buttons["time-break-back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back from the break")
        shot("time-dial-4-break")
        back.tap()
        XCTAssertTrue(app.buttons["time-stop"].firstMatch.waitForExistence(timeout: 5), "Back to it started nothing")
        XCTAssertTrue(under("since "), "back from a break is a plain timer")

        // the day's band and the week, under the stage
        for _ in 0..<(phone ? 3 : 1) { app.swipeUpBesideTheDial(); sleep(1) }
        shot("time-dial-5-week")
        // (the iPhone's pill rests while the dial shows what runs: Stop is on the dial)
        if phone {
            let stop = app.buttons["time-stop"].firstMatch
            for _ in 0..<6 where !(stop.exists && stop.isHittable) { app.swipeDown(); sleep(1) }
            stop.tap()
        } else {
            app.buttons["Stop the timer"].firstMatch.tap()
        }
    }

    /// The school year in squares, with five weeks of sessions; a square puts its day in the band.
    func testTheYear() {
        for dark in [false, true] {
            openTime(["-NexusTestFresh", UUID().uuidString, "-NexusTestTimeWeeks"] + (dark ? ["-NexusTestDark"] : []))
            // the month's line stands under the squares: clear of the foot, they are too
            let month = app.staticTexts["time-month"].firstMatch
            XCTAssertTrue(month.waitForExistence(timeout: 10), "no squares")
            var swipes = 0
            while month.frame.maxY > app.frame.height * 0.86 && swipes < 9 { scroll(); swipes += 1 }
            let squares = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'time-square-'"))
            XCTAssertGreaterThan(squares.count, 28, "four whole weeks and this one's days so far")
            let yesterday = squares.element(boundBy: squares.count - 2)
            XCTAssertFalse(yesterday.label.hasSuffix("nothing tracked"), "yesterday's sessions aren't on its square: \(yesterday.label)")
            yesterday.tap()
            XCTAssertTrue(yesterday.isSelected, "the tapped day isn't the one shown")
            XCTAssertTrue(app.buttons["time-band-today"].firstMatch.waitForExistence(timeout: 5), "the band doesn't show the tapped day")
            sleep(1)
            shot("time-year-" + (dark ? "dark" : "light"))
        }
    }

    private func scroll() {
        // (the iPad's dial is smaller since Dec 27 and its ring stands where a swipe up the middle starts: it turned to 60)
        app.swipeUpBesideTheDial()
        sleep(1)
    }

    func testDark() {
        openResting(dark: true)
        app.buttons["time-dial-90"].firstMatch.tap()
        XCTAssertTrue(says("90 minutes"))
        shot("time-dial-6-dark")
        app.buttons["time-dial-start"].firstMatch.tap()
        XCTAssertTrue(app.buttons["time-stop"].firstMatch.waitForExistence(timeout: 5), "Start started nothing")
        sleep(1)
        shot("time-dial-7-dark-running")
        app.buttons["time-stop"].firstMatch.tap()
        app.skipFocusQuestion()
    }
}

final class TimeDialPhoneTests: TimeDialTests {
    override class var forPhone: Bool { true }
}
