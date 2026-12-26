// covers: Sources/Pdf/**, Sources/Common/TestHooks+Pdf.swift, NC/PdfForms.swift, NC/PdfObjects.swift
import XCTest
import UIKit

/// Nexus PDF's forms (round 6) on the iPad (this class) and the iPhone (PdfFormsPhoneTests), on a paper form with no fields yet
/// (-NexusTestPdfApp -NexusTestPdfForm, Sources/Common/TestHooks+Pdf.swift): Prepare form's Find fields puts a field in each line,
/// box and square, named from the words beside it; Total is made the sum of the two costs; Done writes the fields; the costs typed
/// in make the Total; Form data lists the answers and Clear the form empties them. "pdf-form-…" screenshots are in ui-check's log.
class PdfFormsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusTestPdfForm"]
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

    /// a point on the form's page, in its points from the top left (the page fits the view's width)
    /// a point on the form's page (points from its top left): the page is the PDF view's text view, which starts above the
    /// view when scrolled and is inset on the iPhone (run 4 typed beside the boxes when this used the view's own frame)
    func onPage(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let page = pages.textViews.firstMatch
        let base = page.exists ? page : pages
        let s = base.frame.width / 595
        return base.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x * s, dy: y * s))
    }

    func menuItem(_ id: String, _ label: String) -> XCUIElement {
        let byId = el(id)
        return byId.waitForExistence(timeout: 3) ? byId : app.buttons[label].firstMatch
    }

    /// scrolls the field's settings: a drag inside the panel (iPad, left 300 points) or the half-height sheet (iPhone), since
    /// `app.collectionViews.firstMatch` is the Today list behind the sheet on the iPhone
    func scrollPanel() {
        let w = app.windows.firstMatch
        let x: CGFloat = phone ? 0.5 : 150 / max(w.frame.width, 1)
        w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.88)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: phone ? 0.66 : 0.5)))
        sleep(1)
    }

    /// types into the box PDFKit is editing: its text view isn't in the tree with keyboard focus, so `app.typeText` refuses
    /// ("Neither element nor any descendant has keyboard focus", run 6); the keyboard's own keys work
    func typeKeys(_ text: String) {
        let kb = app.keyboards.firstMatch
        XCTAssertTrue(kb.waitForExistence(timeout: 6), "no keyboard for the box")
        // a new iPhone's first keyboard is covered by iOS's "Speed up your typing by sliding your finger…"
        let intro = app.buttons["Continue"].firstMatch
        if phone, intro.waitForExistence(timeout: 2) { intro.tap(); sleep(1) }
        let numbers = kb.keys.matching(NSPredicate(format: "identifier == 'more' OR label CONTAINS[c] 'numbers' OR label == '123' OR label == '.?123'")).firstMatch
        if !kb.keys["1"].exists, numbers.exists { numbers.tap() }
        for ch in text {
            let k = kb.keys[String(ch)]
            XCTAssertTrue(k.waitForExistence(timeout: 3), "no \(ch) key")
            k.tap()
        }
    }

    func row(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pdf-field-row").containing(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func testPrepareAFormFillItInAndItsData() {
        XCTAssertTrue(pages.waitForExistence(timeout: 25), "Nexus PDF didn't open the form")
        sleep(1)
        el("pdf-more").tap()
        let prepare = menuItem("pdf-prepare-form", "Prepare form")
        XCTAssertTrue(prepare.waitForExistence(timeout: 5), "no Prepare form in ⋯")
        prepare.tap()
        XCTAssertTrue(el("pdf-find-fields").waitForExistence(timeout: 6), "Prepare form didn't open")
        el("pdf-find-fields").tap()
        let note = el("pdf-form-note")
        XCTAssertTrue(note.waitForExistence(timeout: 15), "Find fields said nothing")
        XCTAssertTrue(note.label.contains("Found"), "Find fields found nothing: \(note.label)")
        sleep(1)
        shot("pdf-form-found")

        // Total: the sum of the two costs
        if phone { el("pdf-fields-open").tap() }
        let total = row("Total")
        XCTAssertTrue(total.waitForExistence(timeout: 6), "no Total field found")
        for name in ["Name", "Cost 1", "Cost 2", "permission"] { XCTAssertTrue(row(name).exists, "no \(name) field found") }
        total.tap()
        XCTAssertTrue(el("pdf-field-name").waitForExistence(timeout: 6), "the Total's settings didn't open")
        let calc = el("pdf-field-calc")
        for _ in 0..<4 where !calc.isHittable { scrollPanel() }
        calc.tap()
        let sum = app.buttons["Sum of"].firstMatch
        XCTAssertTrue(sum.waitForExistence(timeout: 4), "no Sum of in the value menu")
        sum.tap()
        for name in ["Cost 1", "Cost 2"] {
            let sw = app.switches[name].firstMatch
            for _ in 0..<3 where !sw.isHittable { scrollPanel() }
            XCTAssertTrue(sw.waitForExistence(timeout: 4), "no \(name) to add up")
            // a Form's switch element is its whole row: a tap in its middle lands on the words and doesn't flip it (run 4)
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            sleep(1)
            XCTAssertEqual(sw.value as? String, "1", "\(name) didn't switch on")
        }
        shot("pdf-form-props")
        // the fields sheet's own Done (a tap above a sheet grown to full height lands in it: run 8 took the Total out)
        if phone { el("pdf-fields-close").tap(); sleep(1) }
        // on the iPhone the first Done may only close the fields sheet (a tap behind a sheet closes it): press until it's done
        for _ in 0..<3 where el("pdf-find-fields").exists { el("pdf-form-done").tap(); sleep(3) }
        XCTAssertTrue(el("pdf-find-fields").waitForNonExistence(timeout: 12), "Prepare form stayed open after Done")

        // filled in: the costs make the total
        // one cost typed: PDFKit scrolls the page for its keyboard, so a second box may be off screen
        onPage(255, 193).tap()
        sleep(2)
        typeKeys("12.5")
        shot("pdf-form-filled")
        // straight from typing, the box still open: what was typed counts (and the page beside the form lies under the keyboard)

        el("pdf-more").tap()
        menuItem("pdf-form-data", "Form data…").tap()
        let totalValue = app.descendants(matching: .any).matching(identifier: "pdf-form-value").containing(NSPredicate(format: "label CONTAINS 'Total'")).firstMatch
        XCTAssertTrue(totalValue.waitForExistence(timeout: 6), "Form data doesn't list the Total")
        XCTAssertTrue(totalValue.label.contains("12.5"), "the Total isn't the costs' sum: \(totalValue.label)")
        shot("pdf-form-data")
        // Clear is the list's last row: scroll the sheet to it
        let w = app.windows.firstMatch
        for _ in 0..<5 where !el("pdf-form-clear").isHittable {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            sleep(1)
        }
        el("pdf-form-clear").tap()
        XCTAssertTrue(el("pdf-form-said").waitForExistence(timeout: 4), "Clear the form said nothing")
        XCTAssertFalse(totalValue.label.contains("12.5"), "Clear the form left the Total")
    }

    /// words picked on the page: the bar's buttons fit on one line on the iPhone too (their names broke in mid-word there)
    func testTheBarForPickedWords() {
        XCTAssertTrue(pages.waitForExistence(timeout: 25), "Nexus PDF didn't open the form")
        sleep(1)
        onPage(105, 54).press(forDuration: 1.2)
        let window = app.windows.firstMatch.frame
        for (id, label) in [("highlight", "Highlight"), ("underline", "Underline"), ("strike", "Strikethrough"), ("comment", "Comment"), ("copy", "Copy")] {
            let b = app.buttons["pdf-words-" + id].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 6), "no \(label) for the picked words")
            XCTAssertEqual(b.label, label)
            XCTAssertLessThan(b.frame.height, 56, "\(label) runs over two lines")
            XCTAssertTrue(window.contains(b.frame), "\(label) is off the screen")
        }
        shot("pdf-words-bar")
    }
}

final class PdfFormsPhoneTests: PdfFormsTests {
    override class var forPhone: Bool { true }
}
