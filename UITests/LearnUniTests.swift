// covers: Sources/Learn/{LearnWeb,LearnMap}.swift, Resources/Tools/learn.html, Sources/Common/TestHooks+Syllabus.swift
import XCTest

/// The university courses in Learn, on two classes not started (`-NexusTestTaught`): a program in a Python lesson is
/// run here, in the page's own Python (from Pyodide's CDN the first time, so this needs the internet), and a circuits lesson opens with
/// its picture. Screenshots are "uni-…" (iPad) and "phone-uni-…" (iPhone, LearnUniPhoneTests).
class LearnUniTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestTaught"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-uni-" : "uni-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func press(_ id: String, _ what: String, timeout: TimeInterval = 12) {
        let e = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    func webText(_ words: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
    }

    /// the course's first lesson, from Go anywhere
    func openFirstLesson(_ words: String, _ course: String, _ title: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            press("go-anywhere", "Go anywhere button over the sidebar", timeout: 30)
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText(words)
        press("go-t-\(course)-learn", "\(words) in the box")
        let start = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Start here'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 30), "the course map has no Start here")
        sleep(1)
        shot("\(course)-map")
        start.tap()
        let done = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Mark this lesson done'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20), "the first lesson didn't open")
        XCTAssertTrue(webText(title).exists, "it isn't \(title)")
    }

    func testAProgramRunsInItsLesson() {
        openFirstLesson("python learn", "programming-in-python", "Values, names and expressions")
        let run = app.webViews.buttons.matching(NSPredicate(format: "label == 'Run'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 20), "no Run beside the program")
        // (the word over the output alone: the lesson's own sentences say "It printed 9" too)
        let ran = app.webViews.staticTexts.matching(NSPredicate(format: "label ==[c] 'It printed'")).firstMatch
        XCTAssertFalse(ran.exists, "nothing has run yet")
        for _ in 0..<6 where !(run.isHittable && run.frame.maxY < app.frame.height * 0.75) { app.webViews.firstMatch.swipeUp(velocity: .slow) }
        run.tap()
        XCTAssertTrue(ran.waitForExistence(timeout: 120), "the program didn't run: \(webText("Python").exists ? webText("Python").label : "")")
        XCTAssertTrue(webText("86400").exists, "what it printed")
        shot("python-ran")
    }

    func testACircuitsLesson() {
        openFirstLesson("circuits learn", "circuits-and-electronics", "Charge, voltage and power")
        sleep(2)
        shot("circuits-lesson")
        app.webViews.firstMatch.swipeUp()
        sleep(1)
        shot("circuits-lesson-down")
    }
}

final class LearnUniPhoneTests: LearnUniTests {
    override class var forPhone: Bool { true }
}
