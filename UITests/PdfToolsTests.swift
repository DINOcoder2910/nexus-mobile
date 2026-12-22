// covers: Sources/Pdf/PdfAllTools.swift, Sources/Pdf/PdfTools*.swift, Sources/Claude/ClaudeDemo.swift
import XCTest
import UIKit

/// Nexus PDF's All tools on the iPad (this class) and the iPhone (PdfToolsPhoneTests), on the worksheet -NexusTestPdfApp puts in
/// Drop/ (Sources/Common/TestHooks+Pdf.swift), with ClaudeDemo's replies (-NexusClaudeDemo): the sheet; Export to Word lands
/// beside the PDF; Redact finds a word and blacks it out for good, and Compare with the saved file shows it gone; Ask Claude
/// answers with its pages and a page button goes there; a locked copy is saved and opens asking for its password; the reading
/// view and the accessibility check. "pdf-tools-…" / "phone-pdf-tools-…" screenshots are printed in ui-check's log.
class PdfToolsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusClaudeDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(el("pdf-pages").waitForExistence(timeout: 25), "Nexus PDF didn't open the worksheet")
        sleep(1)
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// ⋯ › All tools…
    func openAllTools() {
        app.buttons["pdf-more"].firstMatch.tap()
        // a typed query: with the menu open over the PDF, one over every element (`descendants(matching: .any)`) timed out on
        // the iPhone (PR 160 run 3)
        let item = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-all-tools' OR label == 'All tools…'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "no All tools… in ⋯")
        item.tap()
        XCTAssertTrue(el("pdf-all-ocr").waitForExistence(timeout: 6), "All tools didn't open")
        sleep(1)
    }

    /// a tool's row, scrolled to when the sheet is shorter than the list (the iPhone), pressed straight
    func tool(_ kind: String) {
        let row = el("pdf-all-" + kind)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 4 {
            // the sheet's list (the PDF's own side list may be behind it)
            // (a List can be a collection view, a table or a scroll view; CI run 50751319869 found no collection view holding the rows)
            let has = NSPredicate(format: "identifier BEGINSWITH 'pdf-all-'")
            let lists = [app.collectionViews.containing(has).firstMatch, app.tables.containing(has).firstMatch, app.scrollViews.containing(has).firstMatch]
            (lists.first(where: { $0.exists }) ?? app.windows.firstMatch).swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 4), "no \(kind) in All tools")
        row.tap()
        sleep(1)
    }

    /// the sheet's own back button: on the iPad the PDF's bar behind the sheet is in `navigationBars` too, and its first button
    /// isn't this one (PR 160 run 2: the sheet went and the next row was nowhere)
    func back() {
        let b = app.navigationBars.buttons["All tools"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no way back to All tools")
        b.tap()
        sleep(1)
    }

    func result(_ words: String, timeout: TimeInterval = 20) {
        let r = el("pdf-all-result")
        XCTAssertTrue(r.waitForExistence(timeout: timeout), "no result for \(words)")
        XCTAssertTrue(r.label.contains(words), "result says \"\(r.label)\", not \(words)")
    }

    func testExportRedactCompareAndAskClaude() {
        openAllTools()
        shot("pdf-tools-all")

        tool("export")
        el("pdf-export-word").tap()
        result("beside the PDF")
        shot("pdf-tools-export")
        back()

        tool("redact")
        let words = el("pdf-redact-words")
        XCTAssertTrue(words.waitForExistence(timeout: 5), "Redact didn't open")
        words.tap()
        words.typeText("catalyst")
        el("pdf-redact-find").tap()
        let count = el("pdf-redact-count")
        XCTAssertTrue(count.waitForExistence(timeout: 8), "Find found nothing")
        XCTAssertTrue(count.label.contains("1 place"), "Find says \(count.label)")
        el("pdf-all-run").tap()
        result("Blacked out 1 place", timeout: 90)
        shot("pdf-tools-redact")
        back()

        tool("compare")
        el("pdf-compare-saved").tap()
        let diff = el("pdf-compare-count")
        XCTAssertTrue(diff.waitForExistence(timeout: 10), "Compare showed nothing")
        XCTAssertTrue(diff.label.contains("taken out"), "Compare says \(diff.label)")
        shot("pdf-tools-compare")
        back()
        el("pdf-all-done").tap()
        sleep(1)
        openAllTools()

        tool("ask")
        el("pdf-ask-summary").tap()
        let answer = el("pdf-ask-answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 15), "Claude didn't answer")
        shot("pdf-tools-ask")
        let page = el("pdf-ask-page-2")
        XCTAssertTrue(page.waitForExistence(timeout: 5), "the answer has no page 2 button")
        page.tap()
        XCTAssertTrue(el("pdf-all-ocr").waitForNonExistence(timeout: 6), "a page button didn't close All tools")
    }

    func testLockedCopyReadingViewAndAccessibility() {
        openAllTools()
        tool("reflow")
        XCTAssertTrue(el("pdf-reflow").waitForExistence(timeout: 6), "no reading view")
        shot("pdf-tools-reflow")
        back()

        tool("access")
        XCTAssertTrue(el("pdf-access-tags").waitForExistence(timeout: 6), "no accessibility checks")
        shot("pdf-tools-access")
        back()
        // opened again, the list starts at the top (Password is above where the reading tools scrolled it)
        el("pdf-all-done").tap()
        sleep(1)
        openAllTools()

        tool("protect")
        let pw = el("pdf-protect-password")
        XCTAssertTrue(pw.waitForExistence(timeout: 5), "Password didn't open")
        pw.tap()
        pw.typeText("kinetics")
        let again = el("pdf-protect-again")
        again.tap()
        again.typeText("kinetics")
        el("pdf-all-run").tap()
        result("(locked).pdf")
        shot("pdf-tools-protect")
        let open = el("pdf-protect-open")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "no Open the locked copy")
        open.tap()
        let asks = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "has a password")).firstMatch
        XCTAssertTrue(asks.waitForExistence(timeout: 10), "the locked copy opened without asking for its password")
        let field = app.secureTextFields.firstMatch
        field.tap()
        field.typeText("kinetics")
        app.buttons["Open"].firstMatch.tap()
        XCTAssertTrue(el("pdf-pages").waitForExistence(timeout: 10), "the password didn't open the locked copy")
        shot("pdf-tools-locked-open")
    }
}

final class PdfToolsPhoneTests: PdfToolsTests {
    override class var forPhone: Bool { true }
}
