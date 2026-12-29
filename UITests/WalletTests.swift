// covers: Sources/Wallet/*.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletCore.swift, NC/WalletShelves.swift, NC/WalletClock.swift, NC/WalletPage.swift, NC/WalletSample.swift
import XCTest

/// The Wallet (Sources/Wallet, nexus docs/wallet.md) on the iPad, and on the iPhone in WalletPhoneTests: closed it shows travel only;
/// open, a PIN shown, hidden and gone with the lock; search before and after; what is over under Past trips; put away, brought back,
/// removed and undone; the first one made with its recovery key; a hub that isn't ready, a face that says no, a second device.
/// Everything in it is made up (NexusCore WalletSample). Screenshots "wallet-ipad-…" and "wallet-iphone-…".
class WalletTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    private var phone: Bool { Self.forPhone }

    override func setUpWithError() throws {
        let onPhone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(onPhone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }
    override func tearDown() {
        if !Self.forPhone { XCUIDevice.shared.orientation = .landscapeLeft }
        super.tearDown()
    }

    private func shot(_ name: String) {
        let full = "wallet-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func start(_ arguments: [String]) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestSlowToast"] + arguments)
    }
    private func open(_ arguments: [String], until id: String = "wallet-open") {
        start(arguments)
        app.openPlace("wallet", "go-p-wallet")
        XCTAssertTrue(app.el(id).waitForExistence(timeout: 20), "the Wallet has no \(id)")
    }
    private func unlock() {
        app.buttons["wallet-open"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-more"].firstMatch.waitForExistence(timeout: 12), "the Wallet didn't open")
    }

    /// a thing by its name: a row or a card of the iPhone's stack (its id is a random one)
    private func thing(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "(identifier BEGINSWITH 'wallet-row-' OR identifier BEGINSWITH 'wallet-card-') AND label CONTAINS %@", title)).firstMatch
    }
    /// scrolls the page until it stands clear of the bars and what floats at the foot
    private func reach(_ e: XCUIElement, _ why: String, page: String = "wallet-page") {
        _ = e.waitForExistence(timeout: 4)
        let w = app.windows.firstMatch.frame
        func clear() -> Bool { e.exists && e.isHittable && e.frame.minY > 100 && e.frame.maxY < w.maxY - (phone ? 150 : 60) }
        let list = app.scrollViews[page].firstMatch
        for up in [true, false] {
            for _ in 0..<8 where !clear() { if up { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) } }
        }
        XCTAssertTrue(clear(), "\(why): \(e.exists ? "\(e.frame)" : "nowhere")")
    }
    private func value(_ e: XCUIElement, is words: String, _ why: String) {
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", words), object: e)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 8), .completed, "\(why) (it says \(e.exists ? "\(e.value ?? "")" : "nothing"))")
    }
    private func gone(_ e: XCUIElement, _ why: String) { XCTAssertTrue(e.waitForNonExistence(timeout: 8), why) }

    /// from a page back to the Wallet's front (beside its list the iPad has nothing to go back from)
    private func oneBack() {
        app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.first { $0.isHittable }?.tap()
    }
    private func back() {
        guard phone else { return }
        oneBack()
        XCTAssertTrue(app.scrollViews["wallet-page"].firstMatch.waitForExistence(timeout: 8), "Back didn't come back to the Wallet")
    }
    private func lock() {
        if phone {
            app.buttons["wallet-more"].firstMatch.tap()
            app.pickInMenu("wallet-do-lock")
        } else { app.walletTop(); app.buttons["wallet-lock"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 8), "it didn't lock")
    }
    private func search(_ words: String) {
        app.buttons["wallet-search"].firstMatch.tap()
        let box = app.textFields["wallet-find"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no search box")
        box.tap()
        box.typeText(words)
    }

    // ---- closed

    func testClosedShowsOnlyTravel() {
        open(["-NexusTestWallet", "-NexusTestDark"])
        XCTAssertTrue(app.el("wallet-now").waitForExistence(timeout: 8), "the pass for now isn't on top")
        for t in ["Sample Bank", "Passport", "Aadhaar", "shop.example"] { XCTAssertFalse(app.staticTexts[t].exists || thing(t).exists, "\(t) shows while it is locked") }
        shot("closed-dark")

        search("sample")
        XCTAssertTrue(app.el("wallet-search-locked").waitForExistence(timeout: 8), "it doesn't say that the rest is locked")
        XCTAssertTrue(thing("Hotel Sample").waitForExistence(timeout: 8), "a stay isn't found")
        XCTAssertFalse(thing("Sample Bank").exists, "a card is found while it is locked")
        shot("closed-search-dark")
        app.buttons["wallet-find-close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.waitForExistence(timeout: 8), "the search didn't close")
    }

    func testTheFaceSaysNo() {
        open(["-NexusTestWallet", "-NexusTestWalletNo"])
        app.buttons["wallet-open"].firstMatch.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["wallet-open"].firstMatch.exists, "it opened without his face")
        XCTAssertFalse(thing("Sample Bank").exists, "a card shows without his face")
    }

    // ---- open

    func testAPinShownAndLockedAway() {
        open(["-NexusTestWallet", "-NexusTestDark"])
        unlock()
        XCTAssertTrue(app.inWallet(thing("Sample Bank")), "no card after his face")
        shot("open-dark")
        reach(thing("Sample Bank"), "the card can't be reached")
        thing("Sample Bank").tap()
        XCTAssertTrue(app.el("wallet-card-face").waitForExistence(timeout: 10), "the card's page didn't open")
        let pin = app.el("wallet-value-pin"), eye = app.buttons["wallet-eye-pin"].firstMatch
        reach(eye, "no eye beside the PIN", page: "wallet-item")
        value(pin, is: "hidden", "the PIN isn't hidden")
        eye.tap()
        value(pin, is: "0000", "the PIN didn't show")
        XCTAssertTrue(app.el("wallet-hides").waitForExistence(timeout: 5), "it doesn't say when it hides")
        shot("card-dark")
        eye.tap()
        value(pin, is: "hidden", "the PIN didn't hide")
        eye.tap()
        value(pin, is: "0000", "the PIN didn't show again")
        back()
        lock()
        gone(app.el("wallet-value-pin"), "the PIN is there after the lock")
        gone(thing("Sample Bank"), "the card is there after the lock")
    }

    func testThePass() {
        start(["-NexusTestWallet"])
        // Today's quiet line opens it, with no face
        let line = app.buttons["today-wallet"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 25), "Today doesn't have the pass for now")
        reach(line, "Today's line can't be reached", page: "today-page")
        shot("today-light")
        line.tap()
        XCTAssertTrue(app.el("wallet-barcode").waitForExistence(timeout: 15), "the pass has no barcode")
        XCTAssertTrue(app.el("wallet-item-foot").label.contains("live pass"), "it doesn't say that it isn't the live pass")
        shot("pass-light")
        let copy = app.buttons["wallet-copy-booking"].firstMatch
        reach(copy, "the booking code can't be copied", page: "wallet-item")
        copy.tap()
        XCTAssertTrue(app.el("undo-bar-words").waitForExistence(timeout: 6), "it doesn't say it was copied")
        XCTAssertTrue(app.el("undo-bar-words").label.contains("Copied"), "the bar says something else")
    }

    func testSearchOpen() {
        open(["-NexusTestWallet"])
        unlock()
        search("tokyo")
        for g in ["travel", "passwords", "notes"] { XCTAssertTrue(app.el("wallet-found-\(g)").waitForExistence(timeout: 8), "nothing under \(g)") }
        XCTAssertTrue(thing("Travel insurance").label.contains("Tokyo"), "the note doesn't show why it was found")
        shot("search-light")
    }

    func testPastTripsStepAside() {
        open(["-NexusTestWallet"])
        unlock()
        XCTAssertTrue(thing("DEL to HND").waitForExistence(timeout: 8) || app.el("wallet-now").exists, "no pass for now")
        XCTAssertFalse(thing("DEL to BOM").exists, "a flight that is over stands among the cards")
        shot("open-light")
        let past = app.buttons["wallet-list-past"].firstMatch
        reach(past, "no Past trips at the foot")
        past.tap()
        XCTAssertTrue(app.el("wallet-trip-Mumbai").waitForExistence(timeout: 8), "the trip isn't under Past trips")
        XCTAssertTrue(thing("DEL to BOM").exists, "its flight isn't there")
        shot("past-light")
    }

    // ---- put away, removed

    func testPutAwayRemoveAndUndo() {
        open(["-NexusTestWallet", "-NexusTestDark"])
        unlock()
        func page(_ title: String) {
            reach(thing(title), "\(title) can't be reached")
            thing(title).tap()
            XCTAssertTrue(app.buttons["wallet-item-more"].firstMatch.waitForExistence(timeout: 10), "its page didn't open")
        }
        page("Passport")
        app.buttons["wallet-item-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-away")
        XCTAssertTrue(app.buttons["wallet-undo"].firstMatch.waitForExistence(timeout: 8), "no Undo after Put away")
        back()
        gone(thing("Passport"), "it is still among the cards")
        let old = app.buttons["wallet-list-old"].firstMatch
        reach(old, "no Old ones at the foot")
        old.tap()
        XCTAssertTrue(thing("Passport").waitForExistence(timeout: 8), "it isn't under Old ones")
        thing("Passport").tap()
        let more = app.buttons["wallet-item-more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "its page didn't open from Old ones")
        more.tap()
        app.pickInMenu("wallet-do-back")
        gone(thing("Passport"), "it stays under Old ones")
        if phone {
            oneBack()
            XCTAssertTrue(app.scrollViews["wallet-listing"].firstMatch.waitForExistence(timeout: 8), "Back didn't come back to Old ones")
            sleep(1)
            back()
        } else { app.buttons["wallet-list-back"].firstMatch.tap() }
        XCTAssertTrue(app.inWallet(thing("Passport")), "it didn't come back")

        page("Aadhaar")
        app.buttons["wallet-item-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-remove")
        let undo = app.buttons["wallet-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo after Remove")
        gone(thing("Aadhaar"), "it wasn't removed")
        undo.tap()
        XCTAssertTrue(app.inWallet(thing("Aadhaar")), "Undo didn't bring it back")

        page("Aadhaar")
        app.buttons["wallet-item-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-remove")
        gone(thing("Aadhaar"), "it wasn't removed again")
        app.walletTop()
        app.buttons["wallet-more"].firstMatch.tap()
        app.pickInMenu("wallet-do-removed")
        let put = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-restore-'")).firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 8), "it isn't under Recently removed")
        shot("removed-dark")
        // asked twice, and Keep it keeps it
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-forgood-'")).firstMatch.tap()
        let first = app.alerts["Remove it for good?"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 6), "Remove for good doesn't ask")
        first.buttons["Remove for good"].firstMatch.tap()
        let second = app.alerts["Are you sure? Nothing can bring it back."].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 6), "it doesn't ask twice")
        second.buttons["Keep it"].firstMatch.tap()
        put.tap()
        gone(put, "Put back didn't take it out")
    }

    // ---- the first one, and another device

    func testSetUpFromNothing() {
        open(["-NexusTestWalletNone"], until: "wallet-setup")
        shot("first-light")
        app.buttons["wallet-setup"].firstMatch.tap()
        XCTAssertTrue(app.el("wallet-key-5").waitForExistence(timeout: 20), "no recovery key")
        let groups = (1...5).map { app.el("wallet-key-\($0)").label.replacingOccurrences(of: " ", with: "") }
        shot("key-light")
        let written = app.buttons["wallet-written"].firstMatch
        XCTAssertTrue(written.isHittable, "I've written it down is off the page")
        written.tap()
        let box = app.textFields["wallet-group"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "it doesn't ask for a group")
        let n = Int(app.el("wallet-group-name").value as? String ?? "") ?? 0
        XCTAssertTrue((1...5).contains(n), "it doesn't say which group")
        box.tap()
        box.typeText("ZZZZZ")
        app.buttons["wallet-make"].firstMatch.tap()
        XCTAssertTrue(app.el("wallet-problem").waitForExistence(timeout: 8), "a wrong group is taken")
        box.tap()
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + groups[n - 1])
        app.buttons["wallet-make"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wallet-add-first"].firstMatch.waitForExistence(timeout: 20), "the Wallet wasn't made")
        shot("empty-light")
    }

    func testAnOldHub() {
        open(["-NexusTestWalletOldHub"], until: "wallet-setup")
        app.buttons["wallet-setup"].firstMatch.tap()
        XCTAssertTrue(app.el("wallet-problem").waitForExistence(timeout: 15), "it doesn't say that the hub is too old")
        XCTAssertFalse(app.el("wallet-key-1").exists, "a key was made with a hub that isn't ready")
        shot("old-hub-light")
    }

    func testAnotherDevice() {
        open(["-NexusTestWallet", "-NexusTestWalletNoKey"], until: "wallet-join-key")
        let box = app.el("wallet-join-key")
        box.tap()
        box.typeText(String(repeating: "0", count: 25))
        shot("join-light")
        let join = app.buttons["wallet-join"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: 5) && join.isEnabled, "the key isn't taken as one")
        join.tap()
        XCTAssertTrue(app.buttons["wallet-more"].firstMatch.waitForExistence(timeout: 15), "the key didn't open it")
        XCTAssertTrue(app.inWallet(thing("Sample Bank")), "nothing in it")
    }

    // ---- Compact, and an upright iPad

    func testCompact() {
        open(["-NexusTestWallet", "-NexusTestDark", "-NexusTestLayoutCompact"])
        unlock()
        XCTAssertTrue(app.inWallet(thing("Sample Bank")), "no card")
        shot("compact-dark")
        guard !phone else { return }
        XCUIDevice.shared.orientation = .portrait
        reach(thing("Sample Bank"), "the card can't be reached upright")
        thing("Sample Bank").tap()
        XCTAssertTrue(app.el("wallet-card-face").waitForExistence(timeout: 10), "its page didn't open upright")
        shot("upright-dark")
    }
}

extension XCUIApplication {
    /// whether it is in the Wallet's list. The iPad's list makes a row only once it is near the screen, and the cards lie under two passes
    func inWallet(_ e: XCUIElement) -> Bool {
        if e.waitForExistence(timeout: 5) { return true }
        let list = scrollViews["wallet-page"].firstMatch
        for _ in 0..<6 where !e.exists { list.swipeUp(velocity: .slow) }
        return e.waitForExistence(timeout: 3)
    }
    /// back up to the list's own head, with its lock and its ⋯
    func walletTop() {
        let more = buttons["wallet-more"].firstMatch, list = scrollViews["wallet-page"].firstMatch
        for _ in 0..<6 where !(more.exists && more.isHittable) { list.swipeDown() }
    }
}
