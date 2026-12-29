// covers: Sources/Money/{PayingView,PayingSheet,PayingMail,MoneyParts,MoneyView}.swift, Sources/Common/TestHooks+Paying.swift, NC/Paying.swift
import XCTest

/// Money › What I pay for on made-up services (`-NexusTestPaying`, `-NexusTestMail`): opened from Go anywhere, the whole page, a row's
/// sheet with its actions, a price typed where none was known, one stopped and put back with Undo, someone else's opened, and one added
/// by hand. Screenshots are "paying-…" (iPad) and "phone-paying-…" (iPhone, PayingPhoneTests).
class PayingPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPaying", "-NexusTestMail", "-NexusTestSlowToast"]
        if !name.contains("AddByHand") { app.launchArguments.append("-NexusTestDark") } // (dark is what he looks at first)
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 30), "Today isn't up")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("what i pay")
        press("go-p-paying", "row in Go anywhere")
        XCTAssertTrue(el("paying-total").waitForExistence(timeout: 20), "no total")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-paying-" : "paying-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func press(_ id: String, _ what: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 12), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    /// drags the page a part at a time until the element is well inside the screen (a lazy list makes a row only once it is near)
    @discardableResult
    func reveal(_ id: String, up: Bool = true) -> XCUIElement {
        let e = el(id)
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.75 && e.frame.minY > app.frame.height * 0.14 { return e }
            let back = e.exists ? e.frame.midY < app.frame.height * 0.4 : !up
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: back ? 0.4 : 0.65))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: back ? 0.7 : 0.35)))
            usleep(500_000)
        }
        XCTAssertTrue(e.exists && e.isHittable, "\(id) isn't on the page")
        return e
    }

    func testThePage() {
        let total = el("paying-total").label
        XCTAssertTrue(total.contains("a year") && total.contains("5 subscriptions"), "the total says: \(total)")
        shot("1-top")
        XCTAssertTrue(el("paying-row-sketchly").label.contains("then ₹499 a month"), "the trial doesn't say what comes after")
        XCTAssertTrue(el("paying-cancel-sketchly").exists, "no Cancel on the trial")
        reveal("paying-soon-sum")
        shot("2-soon")
        let row = reveal("paying-row-tunely")
        XCTAssertTrue(row.label.contains("was ₹200"), "the old price isn't on the row: \(row.label)")
        shot("3-list")
        reveal("paying-row-puzzler")
        reveal("paying-others").tap()
        let mine = reveal("paying-mine-filmhouse--sam@example.com")
        XCTAssertTrue(mine.exists, "someone else's has no I pay for this")
        shot("4-others")
        reveal("paying-hidden")
        shot("5-foot")
    }

    func testOneRow() {
        reveal("paying-row-readerly").tap()
        let price = el("paying-amount")
        XCTAssertTrue(price.waitForExistence(timeout: 10), "its sheet didn't open")
        price.tap()
        price.typeText("300")
        press("paying-save", "Save")
        let row = el("paying-row-readerly")
        let priced = expectation(for: NSPredicate(format: "label CONTAINS '₹300 a month'"), evaluatedWith: row)
        wait(for: [priced], timeout: 12)

        reveal("paying-row-cloudbox").tap()
        XCTAssertTrue(el("paying-email").waitForExistence(timeout: 10), "no Open the email")
        XCTAssertTrue(el("paying-manage").exists, "no Manage or cancel")
        shot("6-sheet")
        // the sheet's last rows are under the fold on the iPhone
        for _ in 0..<4 where !el("paying-stop").isHittable { app.swipeUp(velocity: .slow) }
        shot("7-sheet-foot")
        press("paying-stop", "I stopped this")
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 12), "no Undo")
        shot("8-stopped")
        undo.tap()
        XCTAssertTrue(reveal("paying-row-cloudbox").exists, "Undo didn't bring it back")
    }

    func testAddByHand() {
        press("paying-add", "plus")
        let name = el("paying-name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "the form didn't open")
        name.tap()
        name.typeText("Chess club")
        let price = el("paying-amount")
        price.tap()
        price.typeText("400")
        shot("9-add")
        press("paying-save", "Add")
        XCTAssertTrue(reveal("paying-row-chess-club").label.contains("₹400 a month"), "the added one isn't on the list")
        shot("10-added")
    }
}

/// The same on the iPhone.
final class PayingPhoneTests: PayingPadTests {
    override class var forPhone: Bool { true }
}
