// covers: Sources/Pdf/**, Sources/Common/TestHooks+Pdf.swift, Sources/Common/PdfPage.swift, NC/PdfMarks.swift
import XCTest
import UIKit

/// Nexus PDF on the iPad (this class) and the iPhone (PdfAppPhoneTests), on a worksheet the app writes into Drop/ with a comment
/// the laptop made on it (-NexusTestPdfApp, Sources/Common/TestHooks+Pdf.swift): the laptop's comment and its reply come in as
/// Nexus's own; find; draw, a shape, a stamp, a comment, a measurement and a typed signature go on; Save writes them into the PDF,
/// and opened again from the start page they are all still Nexus's marks; Pages turns a page; Print or save; dark pages.
/// "pdf-…" / "phone-pdf-…" screenshots are printed in ui-check's log.
class PdfAppTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp"]
        app.launch()
        // the hook makes the sample itself; a cold simulator may still show the first screen for a moment
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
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

    var pages: XCUIElement { el("pdf-pages") }

    /// a point on the PDF, as parts of its width and height
    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { pages.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    func drag(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
        at(a.0, a.1).press(forDuration: 0.05, thenDragTo: at(b.0, b.1), withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    func tool(_ name: String) {
        let b = el("pdf-tool-" + name)
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(name) tool")
        if !b.isHittable { app.scrollViews.containing(.button, identifier: "pdf-tool-select").firstMatch.swipeLeft() }
        b.tap()
    }

    func waitForPdf() {
        XCTAssertTrue(pages.waitForExistence(timeout: 25), "Nexus PDF didn't open the worksheet")
        sleep(1)
        allowSystemAsk()
    }

    /// An iOS ask (notifications, the local network) over the window takes every tap meant for Nexus PDF: on a slow Mac the
    /// notifications ask came up minutes after launch, over the PDF, and the Pages tap went nowhere (PR 158 run 9). The app
    /// doesn't ask in these tests any more; this answers any other ask before a tap that matters.
    func allowSystemAsk() {
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard ask.exists, ask.buttons.count > 0 else { return }
        print("UISTEP system-ask \(ask.label)")
        let allow = ask.buttons["Allow"]
        (allow.exists ? allow : ask.buttons.element(boundBy: ask.buttons.count - 1)).tap()
        sleep(1)
    }

    /// A Comments row holding `words`: a row is a button whose words are its label (ci-lessons "Text inside a Button").
    /// Asked of buttons only: a label asked of every element reads every word PDFKit lays out for VoiceOver, which held the
    /// app's main thread for minutes in PR 158 run 9.
    func commentRow(_ words: String, timeout: TimeInterval) -> Bool {
        let rows = app.buttons.matching(identifier: "pdf-comment-row")
        let has = NSPredicate(format: "label CONTAINS %@", words)
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if rows.matching(has).firstMatch.exists || rows.containing(has).firstMatch.exists { return true }
            sleep(1)
        } while Date() < end
        return false
    }

    /// The comments side (a sheet on the iPhone) holds `words`.
    func commentsHold(_ words: String, _ why: String) {
        allowSystemAsk()
        if phone, !el("pdf-side-pane").exists { el("pdf-side-toggle").tap() }
        let pane = app.segmentedControls["pdf-side-pane"]
        XCTAssertTrue(pane.waitForExistence(timeout: 8), "no side")
        pane.buttons["Comments"].tap()
        XCTAssertTrue(commentRow(words, timeout: 8), why)
    }

    func closeSideOnPhone() {
        guard phone else { return }
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        top.tap()
        sleep(1)
    }

    func testTheLaptopsCommentMarkupSaveAndOpenAgain() {
        waitForPdf()
        shot("pdf-open")

        // the laptop's comment, with its reply, is Nexus's own here
        commentsHold("Check the units here", "the laptop's comment isn't in Comments")
        XCTAssertTrue(commentRow("Fixed on the laptop", timeout: 3), "its reply isn't shown")
        shot("pdf-laptop-comment")
        closeSideOnPhone()

        // find
        el("pdf-find").tap()
        let field = el("pdf-find-field")
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Find didn't open")
        field.typeText("rate constant")
        let count = el("pdf-find-count")
        XCTAssertTrue(count.waitForExistence(timeout: 8))
        // the count follows the typing: a slow Mac shows the words so far ("1 of 7") for a moment
        for _ in 0..<8 where !count.label.contains("of 2") { sleep(1) }
        XCTAssertTrue(count.label.contains("of 2"), "find says \(count.label)")
        shot("pdf-find")
        app.buttons["Done"].firstMatch.tap()

        // draw
        tool("draw")
        drag((0.2, 0.55), (0.45, 0.62))
        drag((0.45, 0.62), (0.3, 0.7))
        // a rectangle
        tool("shape")
        drag((0.55, 0.5), (0.85, 0.6))
        // a stamp
        tool("stamp")
        at(0.7, 0.8).tap()
        // a measurement
        tool("measure")
        drag((0.15, 0.85), (0.5, 0.85))
        shot("pdf-marked")

        // a comment with words
        tool("note")
        at(0.85, 0.3).tap()
        let words = el("pdf-comment-text")
        XCTAssertTrue(words.waitForExistence(timeout: 6), "no comment sheet")
        words.tap()
        words.typeText("Show the working")
        shot("pdf-comment-sheet")
        el("pdf-comment-done").tap()

        // a typed signature
        tool("sign")
        at(0.6, 0.92).tap()
        let typeWay = app.buttons["Type"].firstMatch
        XCTAssertTrue(typeWay.waitForExistence(timeout: 6), "no Sign sheet")
        typeWay.tap()
        let name = el("pdf-sign-typed")
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        name.typeText("Ali")
        shot("pdf-sign-sheet")
        el("pdf-sign-done").tap()
        sleep(1)
        shot("pdf-signed")

        commentsHold("Show the working", "the new comment isn't in Comments")
        shot("pdf-comments")
        closeSideOnPhone()

        // Save writes into the PDF
        el("pdf-save").tap()
        XCTAssertTrue(el("pdf-saved").waitForExistence(timeout: 8), "Save didn't say it saved")

        // closed and opened again from the start page: still Nexus's marks (read back from /NexusMark)
        el("pdf-tab-close").tap()
        let recent = el("pdf-recent")
        XCTAssertTrue(recent.waitForExistence(timeout: 8), "the worksheet isn't on the start page's Lately list")
        shot("pdf-start")
        recent.tap()
        waitForPdf()
        commentsHold("Show the working", "after Save and opening again, the comment isn't Nexus's any more")
        // the signature is the last row: on the iPhone's half-height sheet the List hasn't made it yet, so scroll to it
        for _ in 0..<5 where !commentRow("Signature", timeout: 0) { app.collectionViews.firstMatch.swipeUp(); sleep(1) }
        XCTAssertTrue(commentRow("Signature", timeout: 2), "the signature didn't come back as a mark")
        shot("pdf-opened-again")
    }

    func testPagesPrintAndDarkPages() {
        waitForPdf()
        el("pdf-organize").tap()
        // the page tiles are buttons: asked of every element, the query read every word of the PDF (see commentRow)
        var firstPage = app.buttons.matching(identifier: "pdf-organize-page").element(boundBy: 1)
        if !firstPage.waitForExistence(timeout: 15) {
            firstPage = app.descendants(matching: .any).matching(identifier: "pdf-organize-page").element(boundBy: 1)
            print("UISTEP organize-page-not-a-button \(firstPage.exists)")
        }
        XCTAssertTrue(firstPage.exists, "Pages didn't open")
        firstPage.tap()
        el("pdf-organize-right").tap()
        sleep(1)
        shot("pdf-organize")
        el("pdf-organize-done").tap()
        // a sheet asked for while Pages is still closing never shows: wait for it to be gone
        XCTAssertTrue(el("pdf-organize-done").waitForNonExistence(timeout: 6), "Pages didn't close")
        sleep(1)
        allowSystemAsk()
        el("pdf-print").tap()
        if !el("pdf-print-count").waitForExistence(timeout: 8) {
            // the toolbar's printer didn't answer: say so in the log, then the ⋯ menu's Print or save
            print("UISTEP toolbar-print-missed")
            el("pdf-more").tap()
            let item = el("pdf-print-menu")
            (item.waitForExistence(timeout: 3) ? item : app.buttons["Print or save…"].firstMatch).tap()
        }
        XCTAssertTrue(el("pdf-print-count").waitForExistence(timeout: 8), "Print or save didn't open")
        shot("pdf-print")
        app.buttons["Done"].firstMatch.tap()

        el("pdf-more").tap()
        let dark = app.switches["Dark pages"].firstMatch.exists ? app.switches["Dark pages"].firstMatch : app.buttons["Dark pages"].firstMatch
        XCTAssertTrue(dark.waitForExistence(timeout: 5), "no Dark pages in ⋯")
        dark.tap()
        sleep(1)
        shot("pdf-dark")
    }
}

final class PdfAppPhoneTests: PdfAppTests {
    override class var forPhone: Bool { true }
}
