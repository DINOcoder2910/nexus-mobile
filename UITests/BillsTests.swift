// covers: Sources/Money/{Bill*,MoneyIn,MoneyView,MoneyIdeasPart}.swift, Sources/Common/TestHooks+Bills.swift, NC/{Bills,BillDraft}.swift
import XCTest
import UIKit

/// Money › Invoices on sample bills (`-NexusTestBills`): what is to come in, the late one first, a payment logged and undone, an
/// invoice written and its PDF made, the late one over the ideas, and a payment under Earned. In the dark but for one. Screenshots are
/// "bills-…" (iPad) and "phone-bills-…" (iPhone).
class BillsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestBills", "-NexusTestSlowToast"] + (name.contains("Light") ? [] : ["-NexusTestDark"])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up after the sample data")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        if !name.contains("testLateOverTheIdeas") { openBills() }
    }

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

    /// Go anywhere, the words typed, its row picked.
    func go(_ words: String, _ id: String) {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let row = app.buttons[id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the box doesn't list \(id)")
        row.tap()
    }

    func openBills() {
        go("invoices", "go-p-invoices")
        XCTAssertTrue(el("bills-facts").waitForExistence(timeout: 20), "Invoices didn't open")
    }

    /// one of Money's four parts, in the bar or in its menu
    func part(_ name: String) {
        let whole = el("money-part")
        XCTAssertTrue(whole.waitForExistence(timeout: 10), "no parts in the bar")
        let own = whole.buttons[name].firstMatch
        if own.exists { own.tap(); return }
        whole.tap()
        let row = app.collectionViews.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(name) in the menu")
        row.tap()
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
        let left = late.frame.minX
        late.tap()
        says("bill-main", "Money came in", "the next step of a late invoice")
        // (beside the iPad's sidebar its cards once began under it)
        XCTAssertGreaterThan(el("bill-main").frame.minX, left - 2, "its cards begin left of the list's")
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
        let new = el("bill-new-invoice")
        XCTAssertTrue(new.waitForExistence(timeout: 5), "no Invoice under +")
        sleep(1)   // (the menu still grows)
        new.tap()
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
        let words = el("bill-words")
        XCTAssertTrue(words.waitForExistence(timeout: 5), "no words for the email in the menu")
        sleep(1)
        words.tap()
        XCTAssertTrue(el("bill-words-body").waitForExistence(timeout: 10), "no words for the email")
        shot("7-words")
    }

    func testSettledInTheLight() {
        let all = el("bills-all")
        for _ in 0..<5 where !(all.exists && all.isHittable) { page().swipeUp(velocity: .slow) }
        all.tap()
        let old = row("Old Shop")
        XCTAssertTrue(old.exists && old.label.contains("Void"), "the void one isn't under Show all")
        shot("8-light-all")
        // it is above now: back up to it
        let quote = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bill-row' AND label CONTAINS 'Lake Cafe'")).firstMatch
        for _ in 0..<5 where !(quote.exists && quote.isHittable) { page().swipeDown(velocity: .slow) }
        quote.tap()
        XCTAssertTrue(el("bill-status").waitForExistence(timeout: 8), "its page didn't open")
        shot("9-light-quote")
    }

    /// The late one has a line over the ideas, which opens it; once it is paid it is gone, and Earned has the payment,
    /// which opens its invoice again.
    func testLateOverTheIdeas() {
        go("money", "go-p-money")
        let late = el("money-late"), setUp = el("money-setup-go")
        if !late.waitForExistence(timeout: 10), setUp.exists { setUp.tap() }
        XCTAssertTrue(late.waitForExistence(timeout: 15), "the late one isn't over the ideas")
        XCTAssertTrue(late.label.contains("Bean & Co is 6 days late"), "its words: \(late.label)")
        shot("10-late-over-ideas")
        late.tap()
        says("bill-status", "6 days late", "it opened another one")
        el("bill-main").tap()
        XCTAssertTrue(el("bill-paid-save").waitForExistence(timeout: 8), "no sheet for what came in")
        el("bill-paid-save").tap()
        says("bill-status", "Paid", "it isn't paid")
        let back = app.navigationBars.buttons["Money"].firstMatch
        back.exists ? back.tap() : app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(late.waitForNonExistence(timeout: 15), "the paid one is still late")
        part("In and out")
        let paid = app.buttons.matching(NSPredicate(format: "identifier == 'income-bill' AND label CONTAINS '₹4,000'")).firstMatch
        for _ in 0..<5 where !(paid.waitForExistence(timeout: 3) && paid.isHittable) { page().swipeUp(velocity: .slow) }
        XCTAssertTrue(paid.exists, "Earned hasn't the payment")
        shot("11-earned")
        paid.tap()
        says("bill-status", "Paid", "the payment didn't open its invoice")
        // (the folder is shared with MoneyTests: what came in goes again)
        let off = el("bill-unpaid")
        for _ in 0..<5 where !(off.waitForExistence(timeout: 2) && off.isHittable) { page().swipeUp(velocity: .slow) }
        off.tap()
        XCTAssertTrue(off.waitForNonExistence(timeout: 10), "the payment is still there")
    }
}

class BillsPhoneTests: BillsPadTests {
    override class var forPhone: Bool { true }
}
