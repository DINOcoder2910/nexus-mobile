// covers: Sources/Pdf/**, Sources/Common/TestHooks+Pdf.swift, Resources/PdfEdit/**
import XCTest
import UIKit

/// Nexus PDF's Edit and make (round 3) on the iPad (this class) and the iPhone (PdfEditPhoneTests), on a page with words, a picture
/// and a link (-NexusTestPdfApp -NexusTestPdfEdit, Sources/Common/TestHooks+Pdf.swift): Edit changes a line of the page's own words
/// (read back as PDFKit reads the page), picks and moves the picture, opens the link; Pages puts in page numbers and a watermark
/// with their previews; Make a PDF makes one from a note. "pdf-edit-…", "pdf-pages-…" and "pdf-make…" screenshots are in
/// ui-check's log.
class PdfEditTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusTestPdfEdit"]
        app.launch()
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

    /// a point on the page, in its points from the top left (the page fits the view's width; on the iPhone it is shorter than the view
    /// and stands in its middle)
    func onPage(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let s = pages.frame.width / 595
        return pages.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x * s, dy: y * s + max(6, (pages.frame.height - 842 * s) / 2 + 3)))
    }

    func menuItem(_ id: String, _ label: String) -> XCUIElement {
        let byId = el(id)
        return byId.waitForExistence(timeout: 3) ? byId : app.buttons[label].firstMatch
    }

    func editTool() {
        let b = el("pdf-tool-edit")
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no Edit tool")
        for _ in 0..<3 where !b.isHittable { app.scrollViews.containing(.button, identifier: "pdf-tool-select").firstMatch.swipeLeft() }
        b.tap()
    }

    /// the notice a change leaves at the top ("Words changed")
    func notice(_ words: String, _ what: String) {
        // asked for by its words in one look: it shows for 3.5 s, and on a slow Mac it was gone before its label was read (PR 183 run 2)
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'pdf-edit-notice' AND label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 20), "\(what) didn't say \(words)")
    }

    /// a Pages tool, from Edit's Pages menu (the iPad) or ⋯ › Pages (the iPhone, whose Edit bar scrolls)
    func pagesTool(_ id: String, _ label: String) {
        if phone {
            el("pdf-more").tap()
            menuItem("pdf-more-pages", "Pages").tap()
        } else {
            el("pdf-edit-pages").tap()
        }
        let item = menuItem(id, label)
        XCTAssertTrue(item.waitForExistence(timeout: 4), "no \(label) in Pages")
        item.tap()
        XCTAssertTrue(el("pdf-pt-keep").waitForExistence(timeout: 6), "\(label) didn't open")
    }

    /// a line of the page's words, once Edit has read the page (what went wrong, when it couldn't)
    func line(_ words: String) -> XCUIElement {
        let l = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-edit-line' AND label CONTAINS %@", words)).firstMatch
        if !l.waitForExistence(timeout: 45) {
            let n = el("pdf-edit-notice")
            let any = app.buttons.matching(identifier: "pdf-edit-line")
            let reading = app.staticTexts["Reading the page…"].exists
            XCTFail("no line with \(words): \(n.exists ? n.label : "nothing said"); \(any.count) lines\(reading ? ", still reading" : "")")
        }
        return l
    }

    func wordsField() -> XCUIElement {
        let f = el("pdf-words-field")
        XCTAssertTrue(f.waitForExistence(timeout: 8), "the line didn't open to change")
        return f
    }

    func testEditWordsPictureLinkPagesAndMake() {
        XCTAssertTrue(pages.waitForExistence(timeout: 25), "Nexus PDF didn't open the trip notes")
        sleep(1)
        editTool()
        // the engine reads the page's lines and pictures (each line then shows as one to press)
        let meet = line("Meet")
        sleep(1)
        shot("pdf-edit-tool")

        // a line of the page's own words, changed
        meet.tap()
        let field = wordsField()
        XCTAssertTrue(String(describing: field.value ?? "").contains("Meet"), "the line's words weren't read: \(field.value ?? "")")
        shot("pdf-edit-words")
        field.tap()
        if let v = field.value as? String, !v.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 2)) }
        field.typeText("Meet at the bus at 9:00")
        el("pdf-words-keep").tap()
        notice("Words changed", "Changing the words")
        sleep(3)
        shot("pdf-edit-changed")
        // read back from the page itself
        line("bus").tap()
        let again = wordsField()
        XCTAssertTrue(String(describing: again.value ?? "").contains("bus"), "the page doesn't have the new words: \(again.value ?? "")")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)

        // the picture, picked and moved
        let pic = app.buttons["pdf-edit-picture"].firstMatch
        XCTAssertTrue(pic.waitForExistence(timeout: 10), "the page's picture wasn't found")
        pic.tap()
        XCTAssertTrue(el("pdf-edit-delpic").waitForExistence(timeout: 6), "the picture wasn't picked")
        shot("pdf-edit-picture")
        onPage(156, 250).press(forDuration: 0.3, thenDragTo: onPage(330, 280), withVelocity: .slow, thenHoldForDuration: 0.2)
        notice("Picture moved", "Moving the picture")
        sleep(2)
        shot("pdf-edit-moved")

        // the link, opened to change
        el("pdf-edit-kind").buttons["Links"].tap()
        let link = app.buttons["pdf-edit-link"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 8), "the page's link wasn't shown")
        // the link sits low on the page: the iPad turned wide shows it only once the page is scrolled up a little
        for _ in 0..<4 where !link.isHittable { pages.swipeUp(velocity: .slow) }
        link.tap()
        let url = el("pdf-link-url")
        XCTAssertTrue(url.waitForExistence(timeout: 6), "the link didn't open")
        XCTAssertTrue(String(describing: url.value ?? "").contains("example.com"), "the link's address wasn't read: \(url.value ?? "")")
        shot("pdf-edit-link")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)
        el("pdf-edit-kind").buttons["Words and pictures"].tap()

        // Pages: page numbers and a watermark, each with its preview
        pagesTool("pdf-pt-numbers", "Page numbers…")
        XCTAssertTrue(el("pdf-pt-preview").waitForExistence(timeout: 6), "no preview")
        sleep(3)
        shot("pdf-pages-numbers")
        el("pdf-pt-keep").tap()
        notice("Page numbers added", "Page numbers")
        sleep(2)
        pagesTool("pdf-pt-watermark", "Watermark…")
        sleep(3)
        shot("pdf-pages-watermark")
        el("pdf-pt-keep").tap()
        notice("Watermark added", "Watermark")
        sleep(2)
        shot("pdf-pages-result")

        // Undo takes the watermark back
        el("pdf-undo").tap()
        sleep(2)

        // Make a PDF from a note
        el("pdf-more").tap()
        menuItem("pdf-more-make", "Make a PDF…").tap()
        XCTAssertTrue(el("pdf-make-note").waitForExistence(timeout: 6), "Make a PDF didn't open")
        el("pdf-make-note").tap()
        let text = el("pdf-make-note-text")
        XCTAssertTrue(text.waitForExistence(timeout: 4), "no note to write")
        text.tap()
        text.typeText("# Packing list\n\nWater, a hat and **lunch**.\n\n- Sun cream\n- Notebook")
        el("pdf-make-note-add").tap()
        XCTAssertTrue(el("pdf-make-item").waitForExistence(timeout: 4), "the note isn't listed")
        shot("pdf-make")
        el("pdf-make-go").tap()
        notice("made", "Make a PDF")
        sleep(2)
        shot("pdf-make-result")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pdf-tab").containing(NSPredicate(format: "label CONTAINS 'Packing list'")).firstMatch.exists
                      || app.staticTexts["Packing list"].exists, "the made PDF didn't open in a tab")
    }
}

final class PdfEditPhoneTests: PdfEditTests {
    override class var forPhone: Bool { true }
}
