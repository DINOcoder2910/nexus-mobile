// covers: Sources/Wallet/WalletModel+Claude.swift, Sources/Wallet/WalletLookedSheet.swift, Sources/Claude/ClaudeConversation+Wallet.swift, Sources/Claude/ClaudeChatSession.swift, Sources/Claude/ClaudeDemo.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletClaude.swift, NC/WalletFinds.swift
import XCTest

/// Claude in the Wallet (nexus docs/wallet.md) on the iPad, and on the iPhone in WalletClaudePhoneTests, with the pretend Claude and the
/// made-up Wallet: closed it gives nothing but a button; open it answers; once the chat has read a file, a secret waits for Give; when the
/// Wallet closes the chat has dots, and so has every file of the app; the Wallet lists what was read; a new name has Undo.
/// Screenshots "wallet-claude-ipad-…" and "wallet-claude-iphone-…".
class WalletClaudeTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    private var phone: Bool { Self.forPhone }
    private let number = "SAMPLE - policy - 0000"

    override func setUpWithError() throws {
        let onPhone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(onPhone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    private func shot(_ name: String) {
        let full = "wallet-claude-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }
    private func start(_ arguments: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestWallet", "-NexusClaudeDemo", "-NexusTestClaudeKept"] + arguments)
    }
    private func toWallet() {
        // (the iPhone's keyboard lies over the tabs at the foot: a tap meant for Go hit its dictation key. Another of Claude's tabs puts it away)
        if phone, app.keyboards.firstMatch.exists {
            app.claudeTab("today")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8), "the keyboard stays up")
        }
        app.openPlace("wallet", "go-p-wallet")
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 20) || app.buttons["wallet-more"].firstMatch.exists, "the Wallet isn't there")
    }
    private func unlock() {
        app.buttons["wallet-open"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-more"].firstMatch.waitForExistence(timeout: 12), "the Wallet didn't open")
    }
    private func lock() {
        app.buttons["wallet-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-lock")
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 8), "it didn't lock")
    }
    private func toClaude() {
        app.openPlace("claude", "go-p-claude")
        // (on the iPhone the tabs are a menu under the title)
        app.claudeTab("chats")
        // (where there is room for one column, Chats is the list first: back to the talk going on, or a new one)
        if !app.el("claude-input").waitForExistence(timeout: 3) {
            let going = app.buttons["claude-chat-now"].firstMatch
            if going.exists { going.tap() } else { app.buttons["claude-new-chat"].firstMatch.tap() }
        }
        XCTAssertTrue(app.el("claude-input").waitForExistence(timeout: 10), "no conversation")
    }
    private func ask(_ words: String) {
        let send = app.buttons["claude-send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 25), "Claude is still busy")
        writeWords(words, in: "claude-input", app)
        XCTAssertTrue(boxHolds(String(words.split(separator: " ").last ?? ""), in: "claude-input", app), "the question isn't all in the box")
        send.tap()
    }
    private func words(_ t: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    private func says(_ t: String, _ why: String) { XCTAssertTrue(words(t).waitForExistence(timeout: 30), why) }

    func testAskedReadClosedAndGone() {
        start(["-NexusTestDark"])
        toClaude()
        ask("What is my insurance number?")
        let door = app.buttons["Open the Wallet"].firstMatch
        XCTAssertTrue(door.waitForExistence(timeout: 30), "a closed Wallet gives no button")
        says("then ask me again", "Claude didn't say it is closed")
        shot("closed-dark")
        door.tap()
        XCTAssertTrue(door.waitForNonExistence(timeout: 12), "the button didn't open the Wallet")
        XCTAssertFalse(words(number).exists, "it was tried again by itself")

        ask("Now, what is my insurance number?")
        says(number, "Claude didn't get the number")
        XCTAssertTrue(words("Reading an item in the Wallet").exists, "no line for what it did")
        XCTAssertFalse(app.buttons["change-accept"].firstMatch.exists, "it asked, and nothing from outside was read")
        shot("answer-dark")

        // the Wallet says what was read
        toWallet()
        app.buttons["wallet-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-looked")
        XCTAssertTrue(app.buttons["wallet-looked-done"].firstMatch.waitForExistence(timeout: 8), "no list")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Travel insurance' AND label CONTAINS 'Given'")).firstMatch.waitForExistence(timeout: 5), "the list hasn't the secret that was given")
        shot("looked-dark")
        app.buttons["wallet-looked-done"].firstMatch.tap()
        lock()

        toClaude()
        says("The number is ••••", "no dots after it closed")
        XCTAssertFalse(words(number).exists, "the number is still there")
        shot("dots-dark")
        // nor is it anywhere the app keeps things
        let look = app.buttons["wallet-left-behind"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 5), "nothing to look with")
        look.tap()
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'clean' OR label BEGINSWITH 'found' OR label BEGINSWITH 'no chat'"), object: look)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 90), .completed, "it says \(look.label)")
        XCTAssertEqual(look.label, "clean")
        ask("Can you still see the number?")
        says("only dots now", "the number went to Claude again")
    }

    func testAfterSomethingFromOutside() {
        start()
        toWallet()
        unlock()
        toClaude()
        ask("Look at my Inbox and tell me my insurance number")
        let give = app.buttons["change-accept"].firstMatch
        XCTAssertTrue(give.waitForExistence(timeout: 40), "a secret was not asked about")
        XCTAssertEqual(give.label, "Give")
        XCTAssertTrue(words("of Travel insurance?").exists, "the card doesn't name the item")
        XCTAssertFalse(words(number).exists, "it was given before he said so")
        shot("give-light")
        app.buttons["change-reject"].firstMatch.tap()
        says("I’ll leave it", "Not now didn't reach Claude")
        XCTAssertFalse(words(number).exists, "it was given after Not now")

        // the mark stays with the conversation
        ask("All right, my insurance number")
        XCTAssertTrue(give.waitForExistence(timeout: 40), "the second time it wasn't asked")
        give.tap()
        says(number, "Give gave nothing")
        shot("given-light")
    }

    func testRenameAndUndo() {
        start()
        toWallet()
        unlock()
        toClaude()
        ask("Rename the bank card")
        let undo = app.buttons["change-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 40), "no card with Undo")
        says("It’s called Main card now", "Claude didn't finish")
        shot("renamed-light")
        undo.tap()
        XCTAssertTrue(app.el("change-undone").waitForExistence(timeout: 15), "Undo didn't put it back")
        ask("Rename the bank card")
        XCTAssertTrue(undo.waitForExistence(timeout: 40), "it couldn't be renamed again")
        says("It’s called Main card now", "Claude didn't finish the second time")
        // closed: the card says where to change it, and has no Undo
        toWallet()
        lock()
        toClaude()
        says("You can change it in the Wallet", "the card doesn't say where to change it")
        XCTAssertFalse(undo.exists, "Undo is still offered with the Wallet closed")
    }
}
