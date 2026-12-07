// covers: Sources/Claude/**, NC/{ClaudeChat,ClaudeRules,ClaudeTypes,DayBrief,TalkWords,LaptopChats}.swift
import XCTest

/// Claude on the iPad (Nov 16 2026): Plan with Claude on Today, the conversation as the column beside a screen and as its own screen,
/// a look-up, a change card accepted and undone. Launched with -NexusClaudeDemo (canned replies made from what the app sends, on the
/// sample data). The screenshots ("claude-…") are printed in the claude-check log. Skips itself on the iPhone (ClaudeChatPhoneTests).
final class ClaudeChatUITests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func launch() {
        app.launchArguments = ["-NexusClaudeDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testPlanWithClaudeOnToday() {
        launch()
        let plan = app.buttons["plan-with-claude"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 15), "no Plan with Claude on Today")
        shot("claude-ipad-today")
        plan.tap()
        XCTAssertTrue(el("plan-result").waitForExistence(timeout: 30), "Plan with Claude didn't finish")
        sleep(1)
        shot("claude-ipad-plan-placed")
        // the placement is saved at once; Undo puts the run back
        let undo = app.buttons["plan-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after placing")
        undo.tap()
        sleep(1)
        shot("claude-ipad-plan-undone")
    }

    func testTheConversationBesideAScreen() {
        launch()
        let column = app.buttons["claude-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 15), "no Claude button in the toolbar")
        column.tap()
        let input = el("claude-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the Claude column didn't open")
        XCTAssertTrue(el("claude-picture").exists, "no picture button beside the box")
        sleep(2)
        shot("claude-ipad-column-empty")

        input.tap()
        input.typeText("What's in my Inbox? Give the field trip form a deadline.")
        app.buttons["claude-send"].firstMatch.tap()
        // the simulator's on-screen keyboard (a real iPad usually has its keyboard attached): put it away for the screenshots
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.waitForExistence(timeout: 2) { hide.tap() }
        let accept = app.buttons["change-accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 30), "no change card")
        sleep(1)
        shot("claude-ipad-column-change")
        accept.tap()
        XCTAssertTrue(app.buttons["change-undo"].firstMatch.waitForExistence(timeout: 10), "the change wasn't saved")
        shot("claude-ipad-column-saved")
    }

    func testTheClaudeScreen() {
        launch()
        let row = el("sidebar-claude")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Claude row in the sidebar")
        row.tap()
        let commands = el("command-file-inbox")
        XCTAssertTrue(commands.waitForExistence(timeout: 10), "no commands on an empty conversation")
        sleep(2)
        shot("claude-ipad-screen-empty")
        commands.tap()
        XCTAssertTrue(app.buttons["change-accept"].firstMatch.waitForExistence(timeout: 30), "File my Inbox proposed nothing")
        sleep(1)
        shot("claude-ipad-screen-file-inbox")
        app.buttons["change-reject"].firstMatch.tap()
        sleep(1)
        shot("claude-ipad-screen-rejected")
        el("claude-menu").tap()
        sleep(1)
        // the laptop's Claude panel chats (claude/chats, round 4): listed under Earlier conversations, read-only
        app.buttons["Earlier conversations"].firstMatch.tap()
        let laptopChat = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'laptop-chat-c'")).firstMatch
        XCTAssertTrue(laptopChat.waitForExistence(timeout: 10), "Earlier conversations has no chat from the laptop")
        if !laptopChat.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(laptopChat.isHittable, "the laptop's chat row isn't on screen")
        sleep(1)
        shot("claude-ipad-earlier-laptop")
        laptopChat.tap()
        let chatText = el("laptop-chat-text")
        XCTAssertTrue(chatText.waitForExistence(timeout: 10), "the laptop chat didn't open")
        XCTAssertTrue(chatText.label.contains("Plan the physics homework"), "the laptop chat reads \(chatText.label)")
        shot("claude-ipad-laptop-chat")
    }

    /// Talk to Claude: what is said gathers on the strip, "go" sends it all as one message, the answer comes and it listens on
    /// (the demo feeds the stretches: no microphone, no voice)
    func testTalkToClaude() {
        launch()
        let row = el("sidebar-claude")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Claude row in the sidebar")
        row.tap()
        let talk = el("claude-talk")
        XCTAssertTrue(talk.waitForExistence(timeout: 10), "no Talk to Claude by the box")
        talk.tap()
        XCTAssertTrue(el("talk-strip").waitForExistence(timeout: 10), "talking didn't start")
        XCTAssertTrue(el("talk-part").waitForExistence(timeout: 10), "what was said doesn't show on the strip")
        shot("claude-ipad-talk")
        let sent = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'start tonight'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 15), "\"go\" didn't send what was said")
        sleep(4)
        shot("claude-ipad-talk-answered")
        el("talk-stop").tap()
        XCTAssertTrue(el("talk-strip").waitForNonExistence(timeout: 5), "Stop talking left the strip up")
    }
}
