// covers: Sources/Web/{WebVoice,WebVoiceStrip,WebVoiceDemo,BrowserView}.swift, Sources/Tutor/Hearing.swift, NC/{HearingWords,VoiceLoop}.swift
import XCTest

/// Voice that acts while he is still speaking, in the Browser (Roadmap i653ligi, Dec 23 2026), on the iPad (this class) and the iPhone
/// (WebVoicePhoneTests). -NexusWebVoiceDemo says "Scroll down, click the lab report and write it is ready to Maya" word by word to a
/// small page, with a canned Claude: the first two steps are done while the sentence goes on, Send asks first, Allow sends it. Needs
/// the core with nexus webvoice.rs. The screenshots are "webvoice-…" and "phone-webvoice-…".
class WebVoiceTests: XCTestCase {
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

    func text(_ id: String) -> XCUIElement { app.staticTexts[id].firstMatch }
    func wait(_ id: String, has words: String, _ seconds: TimeInterval, _ why: String) {
        let e = app.staticTexts.matching(identifier: id).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: seconds), why)
    }

    func openBrowser() {
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            go.tap()
        }
        let row = app.descendants(matching: .any)["sidebar-browser"].firstMatch
        _ = row.waitForExistence(timeout: phone ? 4 : 15)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Browser in the sidebar")
        row.tap()
    }

    func testVoiceActsWhileHeSpeaks() {
        app.launchArguments = ["-NexusTestBrowser", "-NexusTestMail", "-NexusTestMotion", "-NexusWebVoiceDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "sample data didn't open on Today")
        openBrowser()
        let address = app.textFields["browser-address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        address.tap()
        address.typeText("https://lab.example.org/\n")
        XCTAssertTrue(app.webViews.staticTexts["Chemistry lab"].firstMatch.waitForExistence(timeout: 15), "the page didn't open")
        if phone {
            app.buttons["browser-menu"].firstMatch.tap()
            let item = app.buttons["browser-voice-menu"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "no Use by voice in the page's menu")
            item.tap()
        } else {
            app.buttons["browser-voice"].firstMatch.tap()
        }
        XCTAssertTrue(text("web-voice-words").waitForExistence(timeout: 5), "no strip")
        // both steps are done while the sentence is still going on
        wait("web-voice-steps", has: "lab report", 12, "the lab report wasn't clicked mid-sentence")
        // nothing of the app's own lies over Stop listening (the + on the iPhone, the feedback button on the iPad)
        let off = app.buttons["web-voice-off"].firstMatch
        for id in ["phone-add", "feedback-button"] {
            let over = app.buttons[id].firstMatch
            if over.exists { XCTAssertFalse(over.frame.intersects(off.frame), "\(id) covers Stop listening") }
        }
        shot("webvoice-midsentence")
        // Send asks first, with nothing sent yet
        XCTAssertTrue(text("web-voice-question").waitForExistence(timeout: 25), "it didn't ask before Send")
        shot("webvoice-question")
        XCTAssertFalse(app.webViews.staticTexts["Sent: It is ready"].firstMatch.exists, "it was sent before his yes")
        app.buttons["web-voice-allow"].firstMatch.tap()
        XCTAssertTrue(app.webViews.staticTexts["Sent: It is ready"].firstMatch.waitForExistence(timeout: 10), "Allow didn't send it")
        XCTAssertTrue(text("web-voice-answer").waitForExistence(timeout: 10), "no answer in the strip")
        shot("webvoice-done")
        app.buttons["web-voice-off"].firstMatch.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: text("web-voice-words"))
        wait(for: [gone], timeout: 5)
    }
}

/// The same on the iPhone, where the microphone is the first thing in the page's ⋯ menu.
final class WebVoicePhoneTests: WebVoiceTests {
    override class var forPhone: Bool { true }
}
