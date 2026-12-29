// covers: Sources/Wallet/*.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletLocks.swift, NC/WalletCore.swift, NC/WalletSample.swift
import XCTest

/// Change the Wallet's locks (Sources/Wallet/WalletLocks.swift) on the iPad, and on the iPhone in WalletLocksPhoneTests: the whole change
/// with its new key; one that stopped midway and is gone on with, or taken back; a device that types the new key and still has something
/// from before. Everything in it is made up (NexusCore WalletSample). Screenshots "wallet-locks-ipad-…" and "wallet-locks-iphone-…".
class WalletLocksTests: XCTestCase {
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
        let full = "wallet-locks-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }
    private func open(_ arguments: [String]) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestSlowToast", "-NexusTestWallet"] + arguments)
        app.openPlace("wallet", "go-p-wallet")
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 20), "the Wallet has no Open")
    }
    private func unlock() {
        app.buttons["wallet-open"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-more"].firstMatch.waitForExistence(timeout: 12), "the Wallet didn't open")
    }
    private func thing(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "(identifier BEGINSWITH 'wallet-row-' OR identifier BEGINSWITH 'wallet-card-') AND label CONTAINS %@", title)).firstMatch
    }
    /// presses it once it stands still and can be pressed (a sheet that is coming up says it is there before)
    private func press(_ id: String, _ why: String, timeout: TimeInterval = 10) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "\(why): no \(id)")
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true AND enabled == true"), object: b)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 8), .completed, "\(why): \(id) can't be pressed")
        b.tap()
    }

    /// From the ⋯ to the change itself: when to do it, the new key, one of its groups typed back.
    private func change(_ look: String) {
        app.buttons["wallet-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-locks")
        XCTAssertTrue(app.buttons["wallet-locks-start"].firstMatch.waitForExistence(timeout: 10), "Change the locks didn't open")
        shot("when-\(look)")
        press("wallet-locks-start", "Make a new key")
        XCTAssertTrue(app.el("wallet-key-5").waitForExistence(timeout: 20), "no new key")
        let groups = (1...5).map { app.el("wallet-key-\($0)").label.replacingOccurrences(of: " ", with: "") }
        shot("key-\(look)")
        press("wallet-written", "I've written it down")
        let box = app.textFields["wallet-group"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "it doesn't ask for a group")
        let n = Int(app.el("wallet-group-name").value as? String ?? "") ?? 0
        XCTAssertTrue((1...5).contains(n), "it doesn't say which group")
        box.tap()
        box.typeText(groups[n - 1])
        press("wallet-make", "Change the locks")
    }
    private func finished(_ look: String) {
        XCTAssertTrue(app.el("wallet-locks-done").waitForExistence(timeout: 30), "the locks weren't changed")
        XCTAssertTrue(app.staticTexts["Sample Bank"].firstMatch.exists, "it doesn't say which card to block")
        shot("done-\(look)")
        press("wallet-locks-close", "Done")
        XCTAssertTrue(thing("Sample Bank").waitForExistence(timeout: 10), "the card isn't there after the change")
        XCTAssertFalse(app.el("wallet-before").exists, "it says something changed here before")
    }
    private func lock() {
        if phone {
            app.buttons["wallet-more"].firstMatch.tap()
            app.pickInMenu("wallet-do-lock")
        } else { app.buttons["wallet-lock"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 8), "it didn't lock")
    }

    func testTheWholeChange() {
        open(["-NexusTestWalletLocks", "-NexusTestDark"])
        unlock()
        change("dark")
        finished("dark")
        // the new key is the one kept now
        lock()
        unlock()
        XCTAssertTrue(thing("Sample Bank").waitForExistence(timeout: 10), "it doesn't open after the change")
    }

    func testStoppedAndGoneOnWith() {
        open(["-NexusTestWalletLocks", "-NexusTestWalletLocksStop"])
        unlock()
        change("light")
        XCTAssertTrue(app.el("wallet-locks-wait").waitForExistence(timeout: 25), "the locked Wallet doesn't say that it goes on")
        shot("stopped-light")
        unlock()
        XCTAssertTrue(app.el("wallet-locks-half").waitForExistence(timeout: 10), "the open Wallet doesn't say that it isn't finished")
        shot("half-light")
        app.buttons["Go on"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-locks-on"].firstMatch.waitForExistence(timeout: 10), "it doesn't offer to go on")
        shot("go-on-light")
        press("wallet-locks-on", "Go on")
        finished("light")
    }

    func testStoppedAndTakenBack() {
        open(["-NexusTestWalletLocks", "-NexusTestWalletLocksStop", "-NexusTestDark"])
        unlock()
        change("back-dark")
        XCTAssertTrue(app.el("wallet-locks-wait").waitForExistence(timeout: 25), "the locked Wallet doesn't say that it goes on")
        unlock()
        XCTAssertTrue(app.el("wallet-locks-half").waitForExistence(timeout: 10), "the open Wallet doesn't say that it isn't finished")
        app.buttons["Go on"].firstMatch.tap()
        press("wallet-locks-back", "Take it back")
        XCTAssertTrue(app.buttons["wallet-locks-back"].firstMatch.waitForNonExistence(timeout: 15), "the sheet stays")
        XCTAssertTrue(app.el("wallet-locks-half").waitForNonExistence(timeout: 8), "it still says that it isn't finished")
        lock()
        XCTAssertFalse(app.el("wallet-locks-wait").exists, "the locked Wallet still says so")
        unlock()
        XCTAssertTrue(thing("Sample Bank").waitForExistence(timeout: 10), "the old key doesn't open it")
    }

    func testSomethingFromBefore() {
        open(["-NexusTestWalletLocksOld", "-NexusTestDark"])
        XCTAssertTrue(app.el("wallet-locks").waitForExistence(timeout: 20), "it doesn't say that the locks were changed")
        shot("changed-dark")
        app.buttons["Type the new key"].firstMatch.tap()
        let box = app.el("wallet-join-key")
        XCTAssertTrue(box.waitForExistence(timeout: 10), "it doesn't ask for the new key")
        box.tap()
        box.typeText(String(repeating: "1", count: 24) + "9")
        press("wallet-join", "Open the Wallet")
        XCTAssertTrue(app.buttons["wallet-more"].firstMatch.waitForExistence(timeout: 15), "the new key didn't open it")
        let line = app.el("wallet-before")
        XCTAssertTrue(line.waitForExistence(timeout: 15), "it doesn't say what changed here before")
        XCTAssertTrue(line.label.hasPrefix("2 things"), "it says: \(line.label)")
        shot("before-line-dark")

        app.buttons["Look"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-before-done"].firstMatch.waitForExistence(timeout: 10), "the list didn't open")
        XCTAssertTrue(thing("Locker").exists, "the new note isn't in it")
        shot("before-list-dark")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-row-before-' AND label CONTAINS 'Sample Bank'")).firstMatch.tap()
        XCTAssertTrue(app.el("wallet-item-before").waitForExistence(timeout: 10), "its page doesn't say that it is from before")
        XCTAssertFalse(app.buttons["wallet-edit"].firstMatch.exists, "it can be changed there")
        let eye = app.buttons["wallet-eye-pin"].firstMatch, page = app.scrollViews["wallet-item"].firstMatch
        let foot = app.windows.firstMatch.frame.maxY - (phone ? 150 : 60)
        for _ in 0..<6 where !(eye.exists && eye.isHittable && eye.frame.maxY < foot) { page.swipeUp(velocity: .slow) }
        eye.tap()
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1111'"), object: app.el("wallet-value-pin"))
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 8), .completed, "the PIN from before doesn't show")
        shot("before-page-dark")
        if phone { app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.first { $0.isHittable }?.tap() }

        press("wallet-before-done", "I've entered what I need")
        let first = app.alerts["Remove what was here before?"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 6), "it doesn't ask")
        first.buttons["Remove"].firstMatch.tap()
        let second = app.alerts["Are you sure? Nothing can bring it back."].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 6), "it doesn't ask twice")
        second.buttons["Yes, for good"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-before-done"].firstMatch.waitForNonExistence(timeout: 15), "the list stays")
        XCTAssertTrue(thing("Sample Bank").waitForExistence(timeout: 10), "the Wallet's own card isn't there")
        XCTAssertFalse(app.el("wallet-before").exists, "the line stays")
    }
}
