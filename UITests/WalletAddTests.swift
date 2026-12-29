// covers: Sources/Wallet/WalletReader.swift, Sources/Wallet/WalletPassCamera.swift, NC/WalletReading*.swift, NC/WalletSheetReader.swift, NC/WalletPassFile.swift, Sources/Wallet/WalletAdd*.swift, Sources/Wallet/WalletCamera.swift, Sources/Wallet/WalletBarcode.swift, Sources/Wallet/WalletModel.swift, NC/WalletForm.swift, NC/WalletShelves.swift, NC/WalletAirports.swift, NC/WalletShapes.swift, Sources/Common/TestHooks+Wallet.swift
import XCTest

/// Adding to the Wallet and changing what is there, on the iPad and (WalletAddPhoneTests) the iPhone: a card, a pass, a password, a note
/// added while it is locked, an edit, a form closed half filled, and a photo of a pass whose code fills the form in. All of it made up:
/// `-NexusTestWallet` makes the Wallet, `-NexusTestWalletPhoto` stands in for the camera. Screenshots "wallet-add-ipad-…" and
/// "wallet-add-iphone-…".
class WalletAddTests: XCTestCase {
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
        let full = "wallet-add-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// the Wallet, locked or opened
    private func wallet(open: Bool, dark: Bool = true, _ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestWallet"] + (dark ? ["-NexusTestDark"] : []) + more)
        app.openPlace("wallet", "go-p-wallet")
        let button = app.buttons["wallet-open"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 30), "the Wallet didn't come up locked")
        guard open else { return }
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 15), "the Wallet didn't open")
    }
    /// Add, and the kind of thing
    private func start(_ kind: String) {
        let plus = app.buttons["wallet-add"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "no Add")
        plus.tap()
        let k = el("wallet-add-kind-\(kind)")
        XCTAssertTrue(k.waitForExistence(timeout: 10), "Add doesn't offer \(kind)")
        k.tap()
        XCTAssertTrue(app.buttons["wallet-add-save"].firstMatch.waitForExistence(timeout: 10), "the form didn't open")
    }
    private func inSheet(_ e: XCUIElement, _ why: String) {
        let w = app.windows.firstMatch
        for _ in 0..<8 where !(e.exists && e.isHittable) {
            // (from above the keyboard, which reaches to 0.48 on its side: a drag begun on it moves nothing)
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.41))
                .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.21)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }
    private func type(_ field: String, _ words: String) {
        let e = el("wallet-add-\(field)")
        inSheet(e, "no box for \(field)")
        e.tap()
        e.typeText(words)
    }
    private func press(_ id: String, _ why: String) {
        let e = el(id)
        _ = e.waitForExistence(timeout: 5)
        inSheet(e, why)
        e.tap()
    }
    private func save() {
        let b = app.buttons["wallet-add-save"].firstMatch
        XCTAssertTrue(b.isEnabled, "Save can't be pressed")
        b.tap()
    }
    private func saved() {
        save()
        XCTAssertTrue(app.buttons["wallet-add-save"].firstMatch.waitForNonExistence(timeout: 15), "the form didn't close after Save")
    }
    /// by the Wallet's own search, which is the same on both devices, and its page
    private func find(_ words: String, opens title: String, locked: Bool = false) {
        let search = app.buttons["wallet-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no Search")
        search.tap()
        let box = el("wallet-find")
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no search box")
        box.tap()
        box.typeText(words)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-row-' AND label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(title) isn't in the Wallet")
        row.tap()
        // (a pass can be looked at with the Wallet locked, not changed)
        XCTAssertTrue((locked ? el("wallet-item") : app.buttons["wallet-edit"].firstMatch).waitForExistence(timeout: 10), "its page didn't open")
    }
    private func onPage(_ words: String, _ why: String) {
        let p = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
        XCTAssertTrue(app.descendants(matching: .any).matching(p).firstMatch.waitForExistence(timeout: 8), why)
    }

    func testACard() {
        wallet(open: true)
        app.buttons["wallet-add"].firstMatch.tap()
        XCTAssertTrue(el("wallet-add-kind-card").waitForExistence(timeout: 10), "Add doesn't offer a card")
        shot("kinds-dark")
        el("wallet-add-kind-card").tap()
        type("number", "0000000000000471")
        XCTAssertEqual(el("wallet-add-number").value as? String, "0000 0000 0000 0471", "the number isn't in groups")
        type("expiry", "1399")
        type("cvv", "000")
        type("pin", "0000")
        type("title", "Holiday card")
        save()
        XCTAssertTrue(el("wallet-add-problem").waitForExistence(timeout: 5), "a month 13 is let through")
        XCTAssertFalse(el("wallet-add-problem").label.contains("13/"), "the words repeat what was typed")
        press("wallet-add-expiry", "no box for expiry")
        el("wallet-add-expiry").typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "0331")
        XCTAssertEqual(el("wallet-add-expiry").value as? String, "03/31", "the month isn't written as on a card")
        shot("card-dark")
        saved()
        find("holiday", opens: "Holiday card")
        onPage("0471", "its last four aren't shown")
        shot("card-page-dark")
    }

    func testAPassTyped() {
        wallet(open: false, dark: false)
        start("pass")
        press("wallet-add-type", "no kind of pass")
        app.buttons["Event"].firstMatch.tap()
        type("title", "Sample concert")
        type("place", "Sample Hall")
        press("wallet-add-start-add", "no date to add")
        press("wallet-add-start-time-add", "no time to add")
        XCTAssertTrue(el("wallet-add-start-time").waitForExistence(timeout: 5), "the time didn't come")
        shot("pass-light")
        saved()
        // (a pass shows with the Wallet locked)
        find("concert", opens: "Sample concert", locked: true)
        XCTAssertFalse(app.buttons["wallet-edit"].firstMatch.exists, "a pass can be changed without his face")
        onPage("Sample Hall", "the page hasn't where it is")
    }

    /// what a box of the form holds
    private func holds(_ field: String, _ want: String) {
        let e = el("wallet-add-\(field)")
        inSheet(e, "no box for \(field)")
        XCTAssertEqual(e.value as? String, want, field)
    }
    /// what the words after a reading say wasn't there
    private func missing(_ note: String) -> String { note.range(of: "Not found").map { String(note[$0.upperBound...]) } ?? "" }
    /// after Camera or Files: the words that say what was read
    private func read(_ button: String) -> String {
        press(button, "no \(button)")
        let note = el("wallet-add-note")
        XCTAssertTrue(note.waitForExistence(timeout: 40), "nothing says what was read")
        return note.label
    }

    /// The camera on the paper of a flight he has: what is new goes into it, and no second one is made.
    func testAPassFromItsPhoto() {
        wallet(open: true, ["-NexusTestWalletPhoto"])
        start("pass")
        let note = read("wallet-add-camera")
        XCTAssertTrue(note.contains("Filled in"), "it wasn't read: \(note)")
        XCTAssertFalse(missing(note).contains("time"), "it shows when it leaves: \(note)")
        XCTAssertTrue(el("wallet-add-shot-photo").exists, "the photo isn't in the form")
        XCTAssertTrue(el("wallet-add-already").waitForExistence(timeout: 5), "it doesn't know the pass is there already")
        shot("pass-read-dark")
        holds("from", "DEL")
        holds("to", "HND")
        holds("seat", "24A")
        saved()
    }

    /// The airline's own file
    func testAnAppleWalletPass() {
        wallet(open: true, ["-NexusTestWalletFile", "pkpass"])
        start("pass")
        let note = read("wallet-add-files")
        XCTAssertTrue(note.contains("Filled in"), "it wasn't read: \(note)")
        XCTAssertTrue(el("wallet-add-shot-file").exists, "the file isn't in the form")
        shot("pass-pkpass-dark")
        holds("from", "BOM")
        holds("to", "DEL")
        holds("seat", "12F")
        saved()
        find("Delhi", opens: "BOM to DEL")
        shot("pass-pkpass-in-dark")
    }

    /// A hotel's mail has no code: its words fill the form in.
    func testCheckInDetailsFromAPDF() {
        wallet(open: true, dark: false, ["-NexusTestWalletFile", "pdf"])
        start("pass")
        let note = read("wallet-add-files")
        XCTAssertTrue(note.contains("Filled in"), "it wasn't read: \(note)")
        shot("stay-pdf-light")
        holds("title", "Sample Garden Hotel")
        holds("booking", "SAMPLE77")
        saved()
        find("Garden Hotel", opens: "Sample Garden Hotel")
    }

    /// Two people in one PDF: two passes, and one of them can be left out.
    func testTwoPeopleInOnePDF() {
        wallet(open: true, ["-NexusTestWalletFile", "two"])
        start("pass")
        let note = read("wallet-add-files")
        XCTAssertTrue(note.contains("2 passes"), "not two: \(note)")
        XCTAssertFalse(missing(note).contains("time"), "both show when they leave: \(note)")
        XCTAssertTrue(el("wallet-add-legs").exists, "nothing to change between them")
        shot("pass-two-dark")
        holds("seat", "31A")
        saved()
        // both are in (saving the first took it out of the form, and the picker still asking for it ended the app)
        let search = app.buttons["wallet-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no Search after two were saved")
        search.tap()
        let box = el("wallet-find")
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no search box")
        box.tap()
        box.typeText("Delhi")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-row-' AND label CONTAINS 'HND to DEL'"))
        let two = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [two], timeout: 10), .completed, "not both of them: \(rows.count)")
    }

    func testAPassword() {
        wallet(open: true)
        start("login")
        type("site", "https://www.sample-films.example/in")
        type("user", "someone@example.com")
        press("wallet-add-password-strong", "no strong password to make")
        let made = el("wallet-add-password").value as? String ?? ""
        XCTAssertGreaterThan(made.count, 15, "no password was made")
        shot("password-dark")
        saved()
        find("sample-films", opens: "sample-films.example")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", made, made)).firstMatch.exists, "the password isn't dots")
    }

    func testAnEdit() {
        wallet(open: true)
        find("sample bank", opens: "Sample Bank")
        app.buttons["wallet-edit"].firstMatch.tap()
        let dots = el("wallet-add-number-dots")
        XCTAssertTrue(dots.waitForExistence(timeout: 10), "the number isn't dots while editing")
        XCTAssertFalse(app.buttons["wallet-add-save"].firstMatch.isEnabled, "Save before anything changed")
        press("wallet-add-pin-change", "no Change by the PIN")
        XCTAssertTrue(app.secureTextFields["wallet-add-pin"].firstMatch.waitForExistence(timeout: 5), "Change gives no box")
        type("pin", "1111")
        type("title", "Everyday card")
        shot("edit-dark")
        saved()
        onPage("Everyday card", "the page hasn't its new name")
    }

    func testAddingWhileLocked() {
        wallet(open: false)
        start("note")
        type("title", "Spare key place")
        type("hidden", "SAMPLE under the pot")
        saved()
        let sealed = el("wallet-add-sealed")
        XCTAssertTrue(sealed.waitForExistence(timeout: 10), "nothing says that it is sealed")
        XCTAssertEqual(sealed.label, "It is sealed now and shows once you open the Wallet.")
        shot("sealed-dark")
        app.buttons["wallet-add-done"].firstMatch.tap()
        let open = app.buttons["wallet-open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the Wallet isn't there behind the sheet")
        open.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 15), "the Wallet didn't open")
        find("spare key", opens: "Spare key place")
    }

    func testClosingHalfFilled() {
        wallet(open: true)
        start("note")
        type("title", "Half a note")
        let close = app.buttons["wallet-add-close"].firstMatch
        close.tap()
        let ask = app.alerts["Close without adding it?"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "a half-filled form closes without asking")
        shot("closing-dark")
        ask.buttons["Keep typing"].firstMatch.tap()
        XCTAssertEqual(el("wallet-add-title").value as? String, "Half a note", "what was typed is gone")
        close.tap()
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "it asks only once")
        ask.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8), "the form didn't close")
        // nothing of it is kept, and a blank one closes at once
        start("note")
        XCTAssertNotEqual(el("wallet-add-title").value as? String, "Half a note", "the old words came back")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 8), "a blank form asks before it closes")
    }
}
