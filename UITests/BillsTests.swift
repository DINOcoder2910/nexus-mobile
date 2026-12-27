// covers: Sources/Money/Bill*.swift, Sources/Common/TestHooks+Bills.swift, NC/{Bills,BillDraft}.swift
import XCTest
import UIKit

/// Money › Invoices on sample bills (`-NexusTestBills`): what is to come in, the late one first, a payment logged and undone, an
/// invoice written and its PDF made. They skip while the app's Rust library is older than `bills`. Screenshots are "bills-…" (iPad)
/// and "phone-bills-…" (iPhone).
class BillsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        XCUIDevice.shared.appearance = .light
        app.launchArguments = ["-NexusTestBills"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up after the sample data")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        try openBills()
    }

    override func tearDown() { XCUIDevice.shared.appearance = .light }

    func shot(_ name: String) {
        let full = (phone ? "phone-bills-" : "bills-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Money's own list, or a sheet's: the widest one (the iPad's sidebar is a list too)
    func page() -> XCUIElement { app.collectionViews.allElementsBoundByIndex.max { $0.frame.width < $1.frame.width } ?? app }

    func openBills() throws {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("money")
        let row = app.buttons["go-p-money"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list Money")
        row.tap()
        let setUp = el("money-setup-go")
        if setUp.waitForExistence(timeout: 6) { setUp.tap() }
        let head = el("bills-section"), none = el("bills-not-here")
        for _ in 0..<14 {
            if none.exists { throw XCTSkip("the app's Rust library doesn't know `bills` yet: rebuild it (tools/rust-core/copy.sh)") }
            // well up the page, so the rows under it are on screen too
            if head.waitForExistence(timeout: 2), head.frame.minY < app.windows.firstMatch.frame.height * 0.6 { return }
            page().swipeUp(velocity: .slow)
        }
        XCTAssertTrue(head.exists, "no Invoices on Money")
    }

    /// The row of one bill, scrolled to where a tap lands on it.
    func row(_ words: String) -> XCUIElement {
        let r = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bill-row' AND label CONTAINS %@", words)).firstMatch
        for _ in 0..<6 {
            if r.waitForExistence(timeout: 2), r.isHittable, r.frame.maxY < app.windows.firstMatch.frame.height * 0.85 { break }
            page().swipeUp(velocity: .slow)
        }
        return r
    }

    func says(_ id: String, _ words: String, _ why: String) {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, words)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 12), "\(why): it says “\(el(id).exists ? el(id).label : "nothing")”")
    }

    func type(_ words: String, in id: String) {
        let f = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", id)).firstMatch
        for _ in 0..<5 where !(f.exists && f.isHittable) { drag(up: true) }
        XCTAssertTrue(f.waitForExistence(timeout: 6), "no \(id)")
        f.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 4) { f.tap() }
        f.typeText(words)
    }

    /// a sheet scrolled by a short held drag above the keyboard
    func drag(up: Bool) {
        let w = app.windows.firstMatch
        let a = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.48 : 0.24)), b = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.24 : 0.48))
        a.press(forDuration: 0.05, thenDragTo: b)
    }

    func testMoneyCameIn() {
        // ₹4,000 late and ₹8,000 of the ₹10,000 one still to come
        says("bills-facts", "₹12,000 to come in, ₹4,000 of it late", "what is to come in is wrong")
        let late = row("Bean & Co")
        XCTAssertTrue(late.label.contains("6 days late"), "the late one doesn't say so: \(late.label)")
        XCTAssertTrue(row("Hill School").label.contains("₹2,000 of ₹10,000 paid"), "the partly paid one doesn't say so")
        XCTAssertLessThan(late.frame.minY, row("Hill School").frame.minY, "the late one isn't first")
        shot("1-list")
        late.tap()
        says("bill-main", "Money came in", "the next step of a late invoice")
        shot("2-late")
        el("bill-main").tap()
        XCTAssertTrue(el("bill-paid-amount").waitForExistence(timeout: 8), "no sheet for what came in")
        XCTAssertEqual(el("bill-paid-amount").value as? String, "4000", "all that is left isn't filled in")
        type("80", in: "bill-paid-fee")
        shot("3-came-in")
        el("bill-paid-save").tap()
        says("bill-status", "Paid", "it isn't paid")
        let undo = app.buttons["toast-undo-action"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        shot("4-paid")
        undo.tap()
        says("bill-status", "6 days late", "Undo left the payment")
    }

    func testNewInvoice() {
        el("bill-new").tap()
        app.buttons["Invoice"].firstMatch.tap()
        XCTAssertTrue(el("bill-company").waitForExistence(timeout: 8), "the editor didn't open")
        type("Green Grocer", in: "bill-company")
        type("Logo", in: "bill-item-what")
        type("2500", in: "bill-item-price")
        shot("5-writing")
        el("bill-save").tap()
        says("bill-status", "Draft", "the new invoice's page didn't open")
        says("bill-amount", "₹2,500", "its amount")
        says("bill-main", "Make the PDF", "the next step of a draft")
        el("bill-main").tap()
        XCTAssertTrue(el("bill-look").waitForExistence(timeout: 20), "no PDF")
        says("bill-main", "Mark as sent", "the next step once there is a PDF")
        shot("6-draft")
        el("bill-main").tap()
        says("bill-status", "Due", "it isn't sent")
        el("tool-more").tap()
        app.buttons["Words for the email"].firstMatch.tap()
        XCTAssertTrue(el("bill-words-body").waitForExistence(timeout: 10), "no words for the email")
        shot("7-words")
    }

    func testSettledInTheDark() {
        XCUIDevice.shared.appearance = .dark
        let all = el("bills-all")
        for _ in 0..<5 where !(all.exists && all.isHittable) { page().swipeUp(velocity: .slow) }
        all.tap()
        let old = row("Old Shop")
        XCTAssertTrue(old.exists && old.label.contains("Void"), "the void one isn't under Show all")
        shot("8-dark-all")
        // it is above now: back up to it
        let quote = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bill-row' AND label CONTAINS 'Lake Cafe'")).firstMatch
        for _ in 0..<5 where !(quote.exists && quote.isHittable) { page().swipeDown(velocity: .slow) }
        quote.tap()
        XCTAssertTrue(el("bill-status").waitForExistence(timeout: 8), "its page didn't open")
        shot("9-dark-quote")
    }
}

class BillsPhoneTests: BillsPadTests {
    override class var forPhone: Bool { true }
}
