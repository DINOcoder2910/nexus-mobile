// covers: Sources/Claude/TalkSession.swift
import XCTest

/// Talk to Claude on the iPad (Roadmap n02tlk03, Dec 6 2026): the microphone button in the Claude column, the strip with what was
/// said, "go" sending it, the answer's change cards read out and "accept all" said answering them. Launched with -NexusClaudeDemo
/// (canned replies) and -NexusTalkDemo (instead of the microphone: a question, "go", then "accept all"). Needs the core with nexus
/// talk.rs (`talkRead`). The screenshots are "talk-…". Skips itself on the iPhone (TalkPhoneTests).
final class TalkUITests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testTalkToClaudeInTheColumn() {
        app.launchArguments = ["-NexusClaudeDemo", "-NexusTalkDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let column = app.buttons["claude-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 15), "no Claude button in the toolbar")
        column.tap()
        let talk = app.buttons["claude-talk"].firstMatch
        XCTAssertTrue(talk.waitForExistence(timeout: 10), "no microphone button by the box")
        talk.tap()
        let doing = el("talk-doing")
        XCTAssertTrue(doing.waitForExistence(timeout: 5), "no talk strip")
        // the demo can answer before the said line is caught (train 4 run 9): the strip has then moved on to the change
        let said = el("talk-said").waitForExistence(timeout: 8)
        // (run 15: or past that too, the card already accepted)
        XCTAssertTrue(said || doing.label.hasPrefix("Claude wants") || app.buttons["change-undo"].firstMatch.exists
                      || app.buttons["change-accept"].firstMatch.exists, "what was said isn't shown")
        shot("talk-ipad-listening")
        // "Go." sends it: the question shows as your message, the change cards come with the answer
        // the demo's "accept all" can follow so fast that the card is already Saved when we look (train 4 run 14): either will do
        let pending = app.buttons["change-accept"].firstMatch
        let saved = app.buttons["change-undo"].firstMatch
        var looked = 0
        while !(pending.exists || saved.exists) && looked < 30 { sleep(1); looked += 1 }
        XCTAssertTrue(pending.exists || saved.exists, "no change card after go")
        if pending.exists {
            let waits = NSPredicate(format: "label BEGINSWITH 'Claude wants to'")
            // the demo's "accept all" can come while we look (train 14 run 2): a Saved card is past the waiting line, which is fine
            let said = app.staticTexts.containing(waits).firstMatch
            var n = 0
            while !said.exists && !saved.exists && n < 15 { sleep(1); n += 1 }
            XCTAssertTrue(said.exists || saved.exists, "the strip doesn't say what waits")
            if said.exists { shot("talk-ipad-waiting") }
        }
        // "Accept all." said: every card accepted
        XCTAssertTrue(app.buttons["change-undo"].firstMatch.waitForExistence(timeout: 20), "accept all didn't accept")
        XCTAssertFalse(app.buttons["change-accept"].firstMatch.exists, "a card still waits")
        shot("talk-ipad-accepted")
        el("talk-stop").tap()
        XCTAssertFalse(el("talk-doing").waitForExistence(timeout: 2), "the strip stays after Stop talking")
    }
}
