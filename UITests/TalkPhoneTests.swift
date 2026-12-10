// covers: Sources/Claude/TalkSession.swift
import XCTest

/// Talk to Claude on the iPhone (Roadmap n02tlk03): the microphone button by the box in the conversation sheet, the strip, "go",
/// the change cards and "accept all" said. -NexusClaudeDemo and -NexusTalkDemo as TalkUITests. The screenshots are
/// "phone-talk-…". Skips itself on the iPad (TalkUITests).
final class TalkPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testTalkToClaudeInTheSheet() {
        app.launchArguments = ["-NexusClaudeDemo", "-NexusTalkDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let menu = el("today-claude")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "no ✦ menu on Today")
        menu.tap()
        app.buttons["Ask Claude about today"].firstMatch.tap()
        let talk = app.buttons["claude-talk"].firstMatch
        XCTAssertTrue(talk.waitForExistence(timeout: 10), "no microphone button by the box")
        talk.tap()
        XCTAssertTrue(el("talk-said").waitForExistence(timeout: 8), "what was said isn't shown")
        shot("phone-talk-listening")
        // the demo's "accept all" can follow so fast that the card is already Saved when we look (train 4 run 14): either will do
        let pending = app.buttons["change-accept"].firstMatch
        let saved = app.buttons["change-undo"].firstMatch
        var looked = 0
        while !(pending.exists || saved.exists) && looked < 30 { sleep(1); looked += 1 }
        XCTAssertTrue(pending.exists || saved.exists, "no change card after go")
        if pending.exists {
            let waits = NSPredicate(format: "label BEGINSWITH 'Claude wants to'")
            // the demo's accept all can land while we wait (train 9 run 2): then the card is Saved and the strip has gone
            let strip = app.staticTexts.containing(waits).firstMatch
            var t = 0
            while !strip.exists && !saved.exists && t < 15 { sleep(1); t += 1 }
            XCTAssertTrue(strip.exists || saved.exists, "the strip doesn't say what waits")
            if strip.exists { shot("phone-talk-waiting") }
        }
        XCTAssertTrue(app.buttons["change-undo"].firstMatch.waitForExistence(timeout: 20), "accept all didn't accept")
        shot("phone-talk-accepted")
        el("talk-stop").tap()
    }
}
