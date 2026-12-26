// covers: Sources/Writing/MyVoiceView.swift, Sources/Writing/MyVoiceModel.swift, Sources/Claude/BackendClaude.swift, NC/WritingVoice.swift
import XCTest
import UIKit

/// My writing voice (Dec 23 2026, the laptop's page): learned from ticked writing, a draft written in it and made to sound human, the
/// Never list and a tone changed, the last version back. `-NexusVoiceDemo` answers for Claude and `-NexusTestMail` for Gmail, so
/// neither real one is asked. Screenshots are "voice-…" (iPad) and "phone-voice-…" (iPhone).
class MyVoicePadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusVoiceDemo", "-NexusTestMail"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up after the sample data")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func shot(_ name: String) {
        let full = (phone ? "phone-voice-" : "voice-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    /// The page moved up (or down) until the element can be pressed.
    @discardableResult
    func reach(_ id: String, up: Bool = true, _ why: String) -> XCUIElement {
        let e = el(id)
        for _ in 0..<14 {
            if e.waitForExistence(timeout: 1), e.isHittable { return e }
            // (with the iPad's keyboard up, half way down the screen is on its keys, and a drag from there scrolls nothing)
            let low = app.keyboards.firstMatch.exists ? 0.42 : 0.5
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: up ? low : 0.25))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: up ? 0.2 : 0.55))
            // (held at the end: a drag let go in motion runs on, past a line as short as the check's)
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .default, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
        return e
    }

    func openFromTheBox() {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("writing voice")
        let row = app.buttons["go-p-voice"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list My writing voice")
        row.tap()
    }

    func testLearnWriteAndChangeIt() {
        openFromTheBox()

        // nothing learned yet: his essay and the email he sent are there to tick
        XCTAssertTrue(el("voice-learn-go").waitForExistence(timeout: 15), "no Learn on a page with no voice")
        reach("voice-piece-Notes from Tuesday", "the email he sent isn't listed")
        reach("voice-piece-Personal statement", "his essay isn't listed")
        shot("learn")
        reach("voice-learn-go", up: false, "Learn is gone").tap()
        XCTAssertTrue(el("voice-learned").waitForExistence(timeout: 30), "nothing was learned")
        shot("learned")

        // a draft in his voice: Check marks the stock phrase, Make it sound human takes it out
        let ask = reach("voice-ask", "no box for what to write")
        ask.tap()
        ask.typeText("Ask Ms Rao for Friday")
        reach("voice-write-go", "no Write").tap()
        XCTAssertTrue(el("voice-fix").waitForExistence(timeout: 20), "no draft came")
        reach("voice-summary", "the check found nothing in the draft")
        shot("check")
        reach("voice-fix", up: false, "no Make it sound human").tap()
        XCTAssertTrue(el("voice-summary").waitForNonExistence(timeout: 20), "the draft still reads as AI")
        reach("voice-fits", "the check doesn't say the draft reads like him")
        shot("human")

        // a tone of his own
        reach("voice-add-tone", "no Add a tone").tap()
        let name = app.textFields["voice-tone-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "the new tone's sheet didn't open")
        name.tap()
        name.typeText("Club")
        let words = app.webViews["voice-tone-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 15), "no box for the tone's words")
        words.tap()
        app.typeText("To the robotics club.")
        shot("tone")
        app.buttons["voice-tone-save"].firstMatch.tap()
        XCTAssertTrue(words.waitForNonExistence(timeout: 10), "the tone wasn't saved")
        reach("voice-edit-Club", up: false, "the new tone isn't on the page")

        // the Never list, and the last version back
        let never = reach("voice-never-field", "no Never list")
        never.tap()
        never.typeText("kindly\n")
        XCTAssertTrue(app.staticTexts["kindly"].firstMatch.waitForExistence(timeout: 10), "the word isn't on Never")
        shot("never")
        reach("voice-restore", up: false, "no way back to the last version").tap()
        XCTAssertTrue(el("voice-restore").waitForNonExistence(timeout: 10), "the last version didn't come back")
    }

    func testSettingsHasIt() {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("settings")
        let row = app.buttons["go-p-settings"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list Settings")
        row.tap()
        // (the wide Settings is two lists: its sections' own is the one to move)
        XCTAssertTrue(el("settings-section-voice").waitForExistence(timeout: 15), "Settings has no My writing voice")
        shot("settings")
        app.openSettingsSection("voice")
        XCTAssertTrue(el("voice-learn-go").waitForExistence(timeout: 15), "the row didn't open My writing voice")
    }
}

final class MyVoicePhoneTests: MyVoicePadTests {
    override class var forPhone: Bool { true }
}
