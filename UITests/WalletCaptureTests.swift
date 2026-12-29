// covers: Sources/Wallet/WalletIn.swift, Sources/Wallet/WalletAdd.swift, Sources/Common/CaptureSheet.swift, Sources/Common/SayItSheet.swift, Sources/Intents/ShareInSheet.swift, NC/WalletCatch.swift, NC/WalletGuess.swift, NC/WalletScan.swift, Sources/Common/TestHooks+Wallet.swift
import XCTest

/// "Add to wallet" from outside the Wallet, on the iPad and (WalletCapturePhoneTests) the iPhone: words in Capture, a line it has to ask
/// about, a shared picture of a card; and that what went in stands in no file of the app in plain. All of it made up
/// (`-NexusTestWallet`). Screenshots "wallet-in-ipad-…" and "wallet-in-iphone-…".
class WalletCaptureTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    private var phone: Bool { Self.forPhone }

    override func setUpWithError() throws {
        let onPhone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(onPhone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    private func shot(_ name: String) {
        let full = "wallet-in-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func launch(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestWallet", "-NexusTestDark", "-NexusClaudeDemo"] + more)
    }
    private func capture(_ words: String) {
        if phone {
            let plus = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(plus.waitForExistence(timeout: 15), "no + on Today")
            plus.tap()
        } else {
            app.openPlace("capture", "go-new-task")
        }
        let line = el("capture-field")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "the Capture box didn't open")
        line.tap()
        line.typeText(words)
    }
    private func says(_ words: String, _ why: String, timeout: TimeInterval = 15) {
        let p = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
        XCTAssertTrue(app.descendants(matching: .any).matching(p).firstMatch.waitForExistence(timeout: timeout), why)
    }
    private func add() { app.buttons["Add"].firstMatch.tap() }

    /// The app again, on the same data, looking through its own files.
    private func nowhereInPlain(_ word: String) {
        app.terminate()
        app.launchArguments = ["-NexusTestDark", "-NexusTestWalletLeak", word]
        app.launch()
        let alert = app.alerts["Couldn't do that"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 40), "the files weren't looked through")
        let said = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(said.contains("every file: it is nowhere"), said)
        alert.buttons.firstMatch.tap()
    }

    func testWordsInCapture() {
        launch()
        capture("wifi password zqxmarker77 add to wallet")
        XCTAssertTrue(el("capture-wallet").waitForExistence(timeout: 8), "it isn't said that this goes in the Wallet")
        shot("capture-dark")
        add()
        says("In the Wallet: a password", "Capture didn't say it is in the Wallet")
        XCTAssertFalse(((el("capture-field").value as? String) ?? "").contains("zqxmarker77"), "the words are still in the box")
        shot("capture-kept-dark")
        nowhereInPlain("zqxmarker77")
        // and it is in the Wallet once that is opened
        app.openPlace("wallet", "go-p-wallet")
        let open = app.buttons["wallet-open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 30), "the Wallet didn't come up locked")
        open.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 15), "the Wallet didn't open")
        says("Just added", "nothing is under Just added")
        shot("just-added-dark")
    }

    func testAskedWhenNotSure() {
        launch()
        capture("fix the add to wallet button")
        XCTAssertFalse(el("capture-wallet").exists, "a job about a wallet goes to the Wallet unasked")
        add()
        let ask = app.alerts["Keep it in the Wallet?"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 8), "it didn't ask")
        shot("asked-dark")
        ask.buttons["No, capture it as usual"].firstMatch.tap()
        XCTAssertTrue(app.buttons["capture-undo"].firstMatch.waitForExistence(timeout: 30), "it wasn't captured as usual after No")
    }

    func testASharedCard() {
        launch(["-NexusTestWalletShare"])
        let row = el("share-wallet")
        XCTAssertTrue(row.waitForExistence(timeout: 30), "a shared picture has no way to the Wallet")
        shot("share-dark")
        row.tap()
        let save = app.buttons["wallet-add-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 40), "the Wallet's form didn't open on it")
        XCTAssertEqual(el("wallet-add-number").value as? String, "4111 1111 1111 1111", "the card's number wasn't read")
        shot("share-form-dark")
        save.tap()
        XCTAssertTrue(el("wallet-add-sealed").waitForExistence(timeout: 15), "it wasn't sealed")
        app.buttons["wallet-add-done"].firstMatch.tap()
        nowhereInPlain("4111 1111 1111 1111")
    }
}
