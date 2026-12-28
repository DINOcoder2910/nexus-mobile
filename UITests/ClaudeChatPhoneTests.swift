// covers: Sources/Claude/**, Sources/Calendar/CalendarClaude.swift, NC/{ClaudeChat,ClaudeDo,ClaudeRules,ClaudeTypes,DayBrief,LaptopChats}.swift
import XCTest

/// Claude on the iPhone (Nov 16 2026): Today's ✦ menu (Plan with Claude, Ask Claude about today), the conversation as a sheet with its
/// commands behind the / button and the model behind ⋯, a change card accepted, and the Claude row in More. Launched with
/// -NexusClaudeDemo (canned replies on the sample data). The screenshots ("phone-claude-…") are printed in the claude-check and
/// phone-check logs. Skips itself on the iPad (ClaudeChatUITests).
final class ClaudeChatPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func launch() {
        app.launchArguments = ["-NexusClaudeDemo"]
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

    func openMenu() {
        let menu = el("today-claude")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "no ✦ menu on Today")
        menu.tap()
    }

    func testPlanWithClaudeFromTodaysMenu() {
        launch()
        openMenu()
        sleep(2)
        shot("phone-claude-today-menu")
        app.buttons["Plan with Claude"].firstMatch.tap()
        XCTAssertTrue(el("plan-result").waitForExistence(timeout: 30), "Plan with Claude didn't finish")
        sleep(1)
        shot("phone-claude-plan-placed")
    }

    func testTheConversationSheet() {
        launch()
        openMenu()
        app.buttons["Ask Claude about today"].firstMatch.tap()
        let input = el("claude-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the conversation didn't open")
        sleep(2)
        shot("phone-claude-empty")

        // the commands behind the / button
        el("claude-commands").tap()
        sleep(1)
        shot("phone-claude-commands")
        app.buttons["File my Inbox"].firstMatch.tap()
        let accept = app.buttons["change-accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 30), "no change card")
        sleep(1)
        shot("phone-claude-change")
        accept.tap()
        XCTAssertTrue(app.buttons["change-undo"].firstMatch.waitForExistence(timeout: 10), "the change wasn't saved")
        shot("phone-claude-saved")

        // the model and the rest behind ⋯
        el("claude-menu").tap()
        sleep(1)
        shot("phone-claude-menu")

        // the laptop's Claude panel chats (claude/chats, round 4): listed under Earlier conversations, read-only
        app.buttons["Earlier conversations"].firstMatch.tap()
        let laptopChat = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'laptop-chat-c'")).firstMatch
        XCTAssertTrue(laptopChat.waitForExistence(timeout: 10), "Earlier conversations has no chat from the laptop")
        if !laptopChat.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(laptopChat.isHittable, "the laptop's chat row isn't on screen")
        sleep(1)
        shot("phone-claude-earlier-laptop")
        laptopChat.tap()
        let chatText = el("laptop-chat-text")
        XCTAssertTrue(chatText.waitForExistence(timeout: 10), "the laptop chat didn't open")
        XCTAssertTrue(chatText.label.contains("Plan the physics homework"), "the laptop chat reads \(chatText.label)")
        shot("phone-claude-laptop-chat")
    }

    func testClaudeInMore() {
        launch()
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        var taps = 0
        repeat { more.tap(); sleep(1); taps += 1 } while !more.isSelected && taps < 4
        let row = el("sidebar-claude")
        // More's places grew (Messages, YouTube): Claude, the last of them, can start below the fold, where the list makes no row
        _ = row.waitForExistence(timeout: 5)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 6 {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
            (list.exists ? list : app.windows.firstMatch).swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Claude row in More")
        shot("phone-claude-more")
        row.tap()
        // the tile opens the Claude place (Dec 21 2026) on Today: the conversation is its Chats tab
        app.claudeTab("chats")
        // the list and the chat take turns (Dec 28 2026)
        XCTAssertTrue(el("claude-chats-list").waitForExistence(timeout: 10), "no list of chats")
        shot("phone-claude-chats")
        app.buttons["claude-new-chat"].firstMatch.tap()
        XCTAssertTrue(el("claude-input").waitForExistence(timeout: 10))
        sleep(2)
        shot("phone-claude-screen")
        app.buttons["claude-chats-back"].firstMatch.tap()
        XCTAssertTrue(el("claude-chats-list").waitForExistence(timeout: 5), "no way back to the list")
    }

    /// Types a message and sends it, once Claude has finished the last one.
    func ask(_ words: String) {
        let input = el("claude-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the conversation didn't open")
        let send = app.buttons["claude-send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 20), "Claude is still busy")
        writeWords(words, in: "claude-input", app)
        XCTAssertTrue(boxHolds(String(words.split(separator: " ").last ?? ""), in: "claude-input", app), "the question isn't all in the box")
        send.tap()
    }

    func says(_ words: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 30)
    }

    /// Dec 23: Claude ticks a task at once, its card has Undo, and Undo puts the task back; a calendar event waits for Accept.
    func testClaudeActsWithUndo() {
        launch()
        openMenu()
        app.buttons["Ask Claude about today"].firstMatch.tap()
        ask("Tick the redox worksheet")
        let undo = app.buttons["change-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 40), "ticking the task gave no card with Undo")
        XCTAssertTrue(says("is ticked"), "Claude didn't hear that it worked")
        XCTAssertFalse(app.buttons["change-accept"].firstMatch.exists, "a task change asked for Accept")
        sleep(1)
        shot("phone-claude-did")
        undo.tap()
        XCTAssertTrue(el("change-undone").waitForExistence(timeout: 15), "Undo didn't put it back")
        shot("phone-claude-did-undone")
        ask("Is the redox worksheet still open?")
        XCTAssertTrue(says("it is still open"), "the task isn't open again after Undo")

        ask("Put the dentist in my calendar tomorrow at 3")
        XCTAssertTrue(app.buttons["change-accept"].firstMatch.waitForExistence(timeout: 30), "the event doesn't wait for Accept")
        XCTAssertTrue(says("on the card"), "Claude didn't finish")
        sleep(1)
        shot("phone-claude-did-event")
        app.buttons["change-reject"].firstMatch.tap()
        XCTAssertTrue(app.buttons["change-accept"].firstMatch.waitForNonExistence(timeout: 10), "Reject left the event waiting")
    }
}
