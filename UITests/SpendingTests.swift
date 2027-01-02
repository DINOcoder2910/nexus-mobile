// covers: Sources/Money/SpendingView.swift, Sources/Money/SpendSheet.swift, Sources/Money/SpendIn.swift, Sources/Money/UniversityView.swift, Sources/Common/CaptureSheet.swift, Sources/Travel/TravelReader.swift, Sources/Common/TestHooks+Money.swift, NC/Spending.swift, NC/ReceiptRows.swift
import XCTest

/// Money › Spending on made-up days in Japan (`-NexusTestSpending`, with Travel's fixed rates): a yen line, a receipt with the words
/// Vision would give, a trip's total, an entry changed and put back, and the same line from Capture. Screenshots are "spending-…"
/// (iPad) and "phone-spending-…" (iPhone, SpendingPhoneTests), dark but for the month in light.
class SpendingTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestSpending", "-NexusTestTravel", "-NexusTestReceipt", "-NexusTestSlowToast"] + (name.contains("Light") ? [] : ["-NexusTestDark"])
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-spending-" : "spending-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func press(_ id: String, _ what: String, timeout: TimeInterval = 12) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "no \(what)")
        for _ in 0..<10 where !e.isHittable { usleep(300_000) }
        e.tap()
    }

    func wait(_ e: XCUIElement, says words: String, _ why: String) {
        let p = NSPredicate(format: "exists == true AND label CONTAINS %@", words)
        let got = XCTWaiter.wait(for: [expectation(for: p, evaluatedWith: e)], timeout: 20)
        XCTAssertEqual(got, .completed, "\(why): \(e.exists ? e.label : "not there")")
    }

    /// scrolls with short held drags until the element is well inside the screen
    func reveal(_ e: XCUIElement) {
        for _ in 0..<14 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.7 && e.frame.minY > app.frame.height * 0.2 { return }
            let up = !e.exists || e.frame.midY > app.frame.height * 0.5
            let x = phone ? 0.04 : 0.6
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.65 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.35 : 0.7)))
            usleep(500_000)
        }
    }

    /// Go anywhere's box, open, with these words in it
    func type(anywhere words: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Go tab")
            tab.tap(); usleep(400_000); tab.tap()
            press("launch-search", "Find on Go")
        } else {
            press("go-anywhere", "Go anywhere button over the sidebar", timeout: 30)
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the box didn't open")
        field.tap()
        field.typeText(words)
    }

    func openSpending() {
        type(anywhere: "spending")
        press("go-p-spending", "Spending in the box")
        XCTAssertTrue(el("spend-line").waitForExistence(timeout: 20), "the box for what he spent")
    }

    func entry(_ words: String) -> XCUIElement {
        app.buttons.matching(identifier: "spend-entry").matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func testAYenLine() {
        openSpending()
        let field = el("spend-line")
        field.tap()
        field.typeText("lunch 1200 yen")
        wait(el("spend-reading"), says: "¥1,200", "what the line says")
        wait(el("spend-reading"), says: "Japan", "the trip he is on")
        shot("line")
        press("spend-add", "Add")
        let row = entry("Lunch")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the lunch isn't on the list")
        wait(row, says: "₹", "what it was worth")
        shot("added")
        press("toast-undo-action", "Undo")
        XCTAssertTrue(row.waitForNonExistence(timeout: 20), "Undo left the lunch")
    }

    func testAReceipt() {
        openSpending()
        press("spend-sample", "the test's receipt")
        let amount = app.textFields["uni-e-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 15), "the form")
        let full = expectation(for: NSPredicate(format: "value == %@", "1200"), evaluatedWith: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [full], timeout: 20), .completed, "the total: \(amount.value ?? "")")
        shot("receipt")
        press("uni-e-save", "Add")
        XCTAssertTrue(el("spend-thumb").waitForExistence(timeout: 20), "the receipt's picture on the list")
        reveal(el("spend-thumb"))
        shot("receipt-kept")
        el("spend-thumb").tap()
        XCTAssertTrue(el("receipt-big").waitForExistence(timeout: 10), "the receipt over the screen")
        shot("receipt-large")
        press("wallet-over-close", "Close")
    }

    func testATrip() {
        openSpending()
        let by = el("spend-by")
        XCTAssertTrue(by.waitForExistence(timeout: 15))
        by.buttons["Trip"].firstMatch.tap()
        wait(el("spend-sums"), says: "a day", "the trip's sums")
        wait(el("spend-sums"), says: "4 things", "how many things")
        shot("trip")
        press("trip-edit", "Edit")
        XCTAssertTrue(app.textFields["trip-name"].firstMatch.waitForExistence(timeout: 10), "the trip's form")
        shot("trip-form")
    }

    func testChangeAndPutBack() {
        openSpending()
        let row = entry("Tea")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "the tea")
        reveal(row)
        row.tap()
        let amount = app.textFields["uni-e-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 10), "the form")
        amount.tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "500")
        shot("edit")
        press("uni-e-save", "Save")
        wait(entry("Tea"), says: "¥500", "the new amount")
        press("toast-undo-action", "Undo")
        wait(entry("Tea"), says: "¥450", "Undo")
    }

    func testFromGoAnywhere() {
        type(anywhere: "lunch 1200 yen")
        let log = el("go-log-spend")
        XCTAssertTrue(log.waitForExistence(timeout: 15), "no Log it")
        shot("go-anywhere")
        log.tap()
        press("toast-spend-open", "Open on the bar", timeout: 20)
        XCTAssertTrue(entry("Lunch").waitForExistence(timeout: 20), "the lunch in Spending")
        shot("go-opened")
    }

    func testAMonthInLight() {
        openSpending()
        XCTAssertTrue(el("spend-cats").waitForExistence(timeout: 15), "where it went")
        shot("month-light")
        let now = el("spend-month").label
        press("spend-month-back", "the month before")
        let other = expectation(for: NSPredicate(format: "label != %@", now), evaluatedWith: el("spend-month"))
        XCTAssertEqual(XCTWaiter.wait(for: [other], timeout: 15), .completed, "the month before")
        reveal(el("spend-to-university"))
        el("spend-to-university").tap()
        XCTAssertTrue(el("uni-month").waitForExistence(timeout: 15), "University's month")
        reveal(el("uni-to-spending"))
        el("uni-to-spending").tap()
        XCTAssertTrue(el("spend-month").waitForExistence(timeout: 15), "back to Spending")
    }
}

final class SpendingPhoneTests: SpendingTests {
    override class var forPhone: Bool { true }
}
