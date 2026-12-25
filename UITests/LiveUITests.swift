// covers: Sources/Claude/LiveSession.swift, Sources/Web/WebVoice.swift, NC/LiveLoop.swift
import XCTest

/// Nexus Live outside the Browser (Roadmap i653ligi, Dec 23 2026), on the iPad (this class) and the iPhone (LivePhoneTests). -NexusLiveDemo
/// says "Open planner and show me my tasks", then asks about the Inbox: both places open with no Claude, the pill stays up, the canned
/// Claude's change waits in it and Accept answers it. Needs the core with nexus webvoice.rs. The screenshots are "live-…" and "phone-live-…".
class LiveUITests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-" : "") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func testLiveOpensPlacesAndAsks() {
        app.launchArguments = ["-NexusClaudeDemo", "-NexusLiveDemo", "-NexusTestMotion"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "sample data didn't open on Today")
        if phone {
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 10), "no + to hold")
            add.press(forDuration: 1)
            let live = app.buttons["Nexus Live"].firstMatch
            XCTAssertTrue(live.waitForExistence(timeout: 5), "no Nexus Live in the +'s menu")
            live.tap()
        } else {
            let live = app.buttons["live-button"].firstMatch
            XCTAssertTrue(live.waitForExistence(timeout: 10), "no Live button at the end of the tab row")
            live.tap()
        }
        let stop = app.buttons["live-stop"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "no pill")
        XCTAssertTrue(app.staticTexts["live-words"].firstMatch.waitForExistence(timeout: 5), "his words don't show")
        shot("live-words")
        // the second place he named is the one left showing
        XCTAssertTrue(app.navigationBars["Tasks"].firstMatch.waitForExistence(timeout: 10) || app.staticTexts["Tasks"].firstMatch.exists, "Tasks didn't open")
        shot("live-tasks")
        let accept = app.buttons["live-accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 30), "Claude's change doesn't wait in the pill")
        shot("live-asks")
        while accept.exists && accept.isHittable { accept.tap(); sleep(1) }
        XCTAssertTrue(stop.exists, "Live went off by itself")
        shot("live-accepted")
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5), "Stop left the pill up")
    }
}

final class LivePhoneTests: LiveUITests {
    override class var forPhone: Bool { true }
}
