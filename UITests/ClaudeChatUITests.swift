// covers: Sources/Claude/**, Sources/Calendar/CalendarClaude.swift, NC/{ChatDays,ClaudeChat,ClaudeDo,ClaudeParts,ClaudeRules,ClaudeTypes,DayBrief,LaptopChats}.swift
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

    func launch(_ more: [String] = []) {
        app.launchArguments = ["-NexusClaudeDemo"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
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

        writeWords("What's in my Inbox? Give the field trip form a deadline.", in: "claude-input", app)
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

    /// Dec 15: Claude's answers with Nexus parts: a table, a chart, numbers and choices in the reply; a choice is sent as the reply.
    func testAnswersWithNexusParts() {
        launch()
        let column = app.buttons["claude-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 15), "no Claude button in the toolbar")
        column.tap()
        let input = el("claude-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the Claude column didn't open")
        writeWords("How did my week go?", in: "claude-input", app)
        app.buttons["claude-send"].firstMatch.tap()
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.waitForExistence(timeout: 2) { hide.tap() }
        XCTAssertTrue(el("claude-parts").waitForExistence(timeout: 30), "no parts in the reply")
        XCTAssertTrue(el("claude-parts-table").exists, "no table")
        XCTAssertTrue(el("claude-parts-chart").exists, "no chart")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'root ='")).firstMatch.exists, "the block's code shows")
        sleep(1)
        shot("claude-ipad-parts")
        app.buttons["Plan next week"].firstMatch.tap()
        // the demo's answer is photographed, not queried: any query of the window after the press timed out on CI twice (Dec 15,
        // "Failed to get matching snapshots", the app idle), whether CONTAINS over every text or one whole label
        sleep(4)
        shot("claude-ipad-parts-chosen")
    }

    /// Dec 10: the Plan · API slider lights the one in use (never the one a tap switches to); its gear opens Settings › Claude over the screen.
    func testTheModeSliderShowsTheOneInUse() {
        launch()
        let row = el("sidebar-claude")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Claude row in the sidebar")
        row.tap()
        // the row opens the Claude place (Dec 21 2026) on Today: the conversation is its Chats tab
        app.claudeTab("chats")
        let plan = app.buttons["claude-mode-plan"].firstMatch
        let api = app.buttons["claude-mode-api"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "no Plan side on the slider")
        XCTAssertTrue(api.exists, "no API side on the slider")
        XCTAssertTrue(plan.isSelected != api.isSelected, "exactly one side is lit")
        sleep(1)
        shot("claude-ipad-mode-slider")
        app.buttons["claude-mode-settings"].firstMatch.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "the gear didn't open Settings › Claude")
        sleep(1)
        shot("claude-ipad-mode-settings")
        // Dec 15: Answers with Nexus parts (on unless turned off); photographed when Settings › Claude shows it without scrolling
        let partsSwitch = app.switches["pref-claudeParts"].firstMatch
        if partsSwitch.waitForExistence(timeout: 3) {
            // it sits under the fold of Settings › Claude: drag the form up from the section's header (a point taken from an element)
            let header = app.staticTexts["Claude chat"].firstMatch
            for _ in 0..<3 where !partsSwitch.isHittable && header.exists {
                let from = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)))
            }
            sleep(1)
            shot("claude-ipad-parts-switch")
        }
        done.tap()
    }

    func testTheClaudeScreen() {
        launch()
        let row = el("sidebar-claude")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Claude row in the sidebar")
        row.tap()
        // the row opens the Claude place (Dec 21 2026) on Today: the conversation is its Chats tab
        app.claudeTab("chats")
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
        // the laptop's Claude panel chats (claude/chats, round 4) stand in the list beside it, read-only
        let laptopChat = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'laptop-chat-c'")).firstMatch
        XCTAssertTrue(laptopChat.waitForExistence(timeout: 10), "the list has no chat from the laptop")
        XCTAssertTrue(laptopChat.isHittable, "the laptop's chat row isn't on screen")
        sleep(1)
        shot("claude-ipad-earlier-laptop")
        laptopChat.tap()
        let chatText = el("laptop-chat-text")
        XCTAssertTrue(chatText.waitForExistence(timeout: 10), "the laptop chat didn't open")
        XCTAssertTrue(chatText.label.contains("Plan the physics homework"), "the laptop chat reads \(chatText.label)")
        shot("claude-ipad-laptop-chat")
    }

    /// Dec 28 2026: the chats by day beside the open one; a new chat, and a laptop chat read in its place and closed again.
    func testTheListBesideTheChat() {
        launch(["-NexusTestDark"])
        let row = el("sidebar-claude")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Claude row in the sidebar")
        row.tap()
        app.claudeTab("chats")
        let list = el("claude-chats-list"), box = el("claude-input")
        XCTAssertTrue(list.waitForExistence(timeout: 10), "no list of chats")
        XCTAssertTrue(box.waitForExistence(timeout: 10), "the open chat isn't beside the list")
        XCTAssertLessThanOrEqual(list.frame.maxX, box.frame.minX, "the list and the chat lie over each other")
        ask("Is the redox worksheet still open?")
        let now = app.buttons["claude-chat-now"].firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 15), "the open chat isn't in the list")
        XCTAssertTrue(now.label.contains("1 question"), "how many he asked: \(now.label)")
        XCTAssertTrue(app.buttons["claude-send"].firstMatch.waitForExistence(timeout: 30), "Claude is still busy")
        sleep(1)
        shot("claude-ipad-chats-dark")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'laptop-chat-c'")).firstMatch.tap()
        XCTAssertTrue(el("laptop-chat-text").waitForExistence(timeout: 10), "the laptop's chat didn't open beside the list")
        shot("claude-ipad-chats-laptop-dark")
        now.tap()
        XCTAssertTrue(box.waitForExistence(timeout: 5), "the open chat didn't come back")
        app.buttons["claude-new-chat"].firstMatch.tap()
        XCTAssertTrue(el("command-file-inbox").waitForExistence(timeout: 10), "New chat isn't an empty one")
    }

    /// the keyboard was put away by `ask`
    private var keysHidden = false

    /// Types a message and sends it, once Claude has finished the last one.
    func ask(_ words: String) {
        let input = el("claude-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the conversation didn't open")
        let send = app.buttons["claude-send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 20), "Claude is still busy")
        writeWords(words, in: "claude-input", app, keysHidden: keysHidden)
        send.tap()
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.waitForExistence(timeout: 2) { hide.tap(); keysHidden = true }
    }

    func says(_ words: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 30)
    }

    /// Dec 23: Claude ticks a task at once, its card has Undo, and Undo puts the task back; a calendar event waits for Accept.
    func testClaudeActsWithUndo() {
        launch()
        let column = app.buttons["claude-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 15), "no Claude button in the toolbar")
        column.tap()
        ask("Tick the redox worksheet")
        let undo = app.buttons["change-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 40), "ticking the task gave no card with Undo")
        XCTAssertTrue(says("is ticked"), "Claude didn't hear that it worked")
        XCTAssertFalse(app.buttons["change-accept"].firstMatch.exists, "a task change asked for Accept")
        sleep(1)
        shot("claude-ipad-did")
        undo.tap()
        XCTAssertTrue(el("change-undone").waitForExistence(timeout: 15), "Undo didn't put it back")
        shot("claude-ipad-did-undone")
        ask("Is the redox worksheet still open?")
        XCTAssertTrue(says("it is still open"), "the task isn't open again after Undo")

        ask("Put the dentist in my calendar tomorrow at 3")
        XCTAssertTrue(app.buttons["change-accept"].firstMatch.waitForExistence(timeout: 30), "the event doesn't wait for Accept")
        XCTAssertTrue(says("on the card"), "Claude didn't finish")
        sleep(1)
        shot("claude-ipad-did-event")
        app.buttons["change-reject"].firstMatch.tap()
        XCTAssertTrue(app.buttons["change-accept"].firstMatch.waitForNonExistence(timeout: 10), "Reject left the event waiting")
    }
}
