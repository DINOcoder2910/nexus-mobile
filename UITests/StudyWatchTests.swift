// covers: Sources/Time/{StudyWatchCard,TimeTracker,TimeView,TimeTimerTab}.swift, Resources/Tools/studywatch.html, NC/{StudyWatch,TimeLog}.swift
import XCTest
import UIKit

/// The study watch on the Time screen (Dec 26 2026, the laptop's own picture in a web view): it stands beside the timer (under it on the iPhone) at its step, the
/// page scrolls with a drag over it, a tap opens it over the screen, and a finished one offers another, with Undo. The picture itself is
/// tested in nexus. Screenshots are "study-watch-…" (iPad) and "phone-study-watch-…" (iPhone).
class StudyWatchPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func shot(_ base: String) {
        let name = (phone ? "phone-study-watch-" : "study-watch-") + base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The Time screen through its link, on sample data in a folder of its own, with the watch on screen and drawn.
    private func openTime(_ hook: String, dark: Bool) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, hook] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.alerts.firstMatch.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        app.open(URL(string: "nexus://time")!)
        let open = springboard.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3) { open.tap() }
        XCTAssertTrue(app.staticTexts["time-hero"].firstMatch.waitForExistence(timeout: 10), "the Time screen didn't open")
        reveal("study-watch-open")
        XCTAssertTrue(el("study-watch-ready").waitForExistence(timeout: 30), "the watch's page didn't come up")
        // what was built since it was last looked at is carried in
        sleep(5)
    }

    /// Up by short drags at the right edge (one across the dial's ring would turn the dial) until it can be tapped clear of the foot.
    private func reveal(_ id: String) {
        var n = 0
        while !(el(id).exists && el(id).isHittable && el(id).frame.maxY < app.frame.height * 0.86) && n < 8 {
            app.swipeUpBesideTheDial()
            sleep(1)
            n += 1
        }
        XCTAssertTrue(el(id).exists, "no \(id) on the Time screen")
    }

    func testTheWatch() {
        for dark in [false, true] {
            openTime("-NexusTestStudyWatch", dark: dark)
            XCTAssertTrue(el("study-watch").label.hasSuffix("step 7 of 14"), "the watch says \(el("study-watch").label)")
            XCTAssertFalse(app.buttons["study-watch-new"].exists, "another watch is offered before this one is finished")
            shot(dark ? "2-dark" : "1-light")
        }
        // a drag over the picture scrolls the page
        let was = el("study-watch").frame.minY
        let middle = el("study-watch").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -160)))
        sleep(1)
        XCTAssertGreaterThan(abs(el("study-watch").frame.minY - was), 40, "a drag over the watch didn't scroll the page")
        // and back (beside the dial the watch begins at the page's top)
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 200)))
        sleep(1)
        reveal("study-watch-open")
        app.buttons["study-watch-open"].firstMatch.tap()
        XCTAssertTrue(el("study-watch-full-ready").waitForExistence(timeout: 30), "the watch didn't open over the screen")
        sleep(5)
        shot("3-open-dark")
        app.buttons["study-watch-done"].firstMatch.tap()
        XCTAssertTrue(el("study-watch-full-ready").waitForNonExistence(timeout: 8), "Done didn't close it")
        XCTAssertTrue(el("study-watch-ready").waitForExistence(timeout: 30), "the picture didn't come back in the list")
    }

    func testAnother() {
        openTime("-NexusTestStudyWatchDone", dark: false)
        XCTAssertTrue(el("study-watch").label.contains("finished"), "the watch says \(el("study-watch").label)")
        reveal("study-watch-new")
        shot("4-finished")
        app.buttons["study-watch-new"].firstMatch.tap()
        XCTAssertTrue(app.buttons["study-watch-new"].firstMatch.waitForNonExistence(timeout: 12), "still finished after Build another")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(app.buttons["study-watch-new"].firstMatch.waitForExistence(timeout: 30), "Undo didn't bring the finished watch back")
    }
}

final class StudyWatchPhoneTests: StudyWatchPadTests {
    override class var forPhone: Bool { true }
}
