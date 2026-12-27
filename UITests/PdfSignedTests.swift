// covers: Sources/Pdf/PdfDigital.swift, Sources/Pdf/PdfSeal.swift, Sources/Pdf/PdfScans.swift, Sources/Pdf/PdfEngine.swift, Resources/PdfEdit/**, NC/PdfSigns.swift
import XCTest
import UIKit

/// Digital IDs, scans and the archive copy in Nexus PDF on the iPad (this class) and the iPhone (PdfSignedPhoneTests), on the PDFs
/// -NexusTestPdfApp and -NexusTestPdfScan put in Drop/ (Sources/Common/TestHooks+Pdf.swift); -NexusTestPdfSigned keeps the IDs made
/// here in memory instead of the Keychain. An ID made, the worksheet signed in a box on the page and saved, its bar and details, and
/// the question before the first change, answered with a copy; two crooked scans cleaned; an archive copy made.
/// "pdf-signed-…" / "phone-pdf-signed-…" screenshots are printed in ui-check's log.
class PdfSignedTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func open(_ more: [String]) {
        app.launchArguments = ["-NexusTestPdfApp", "-NexusTestPdfSigned"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.descendants(matching: .any)["pdf-pages"].firstMatch.waitForExistence(timeout: 25), "Nexus PDF didn't open")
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

    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func words(_ id: String) -> XCUIElement { app.staticTexts[id].firstMatch }

    /// ⋯ › All tools… › a tool, its row scrolled to when the sheet is shorter than the list
    func tool(_ kind: String) {
        button("pdf-more").tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-all-tools' OR label == 'All tools…'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "no All tools… in ⋯")
        item.tap()
        XCTAssertTrue(button("pdf-all-ocr").waitForExistence(timeout: 6), "All tools didn't open")
        sleep(1)
        show(button("pdf-all-" + kind), beside: "pdf-all-")
        button("pdf-all-" + kind).tap()
        sleep(1)
    }

    /// swipes the sheet's own list (the one holding `beside`'s ids) until the element can be pressed
    func show(_ e: XCUIElement, beside: String) {
        let has = NSPredicate(format: "identifier BEGINSWITH %@", beside)
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 6 {
            let lists = [app.collectionViews.containing(has).firstMatch, app.tables.containing(has).firstMatch, app.scrollViews.containing(has).firstMatch]
            (lists.first(where: { $0.exists }) ?? app.windows.firstMatch).swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 4), "never found \(e)")
    }

    func result(_ said: String, timeout: TimeInterval) {
        let r = app.descendants(matching: .any)["pdf-all-result"].firstMatch
        XCTAssertTrue(r.waitForExistence(timeout: timeout), "no result for \(said)")
        XCTAssertTrue(r.label.contains(said), "result says \"\(r.label)\", not \(said)")
    }

    func testSignSaveAndAskBeforeAChange() {
        open([])
        tool("digital")
        let name = app.textFields["pdf-id-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6), "Make a digital ID didn't open")
        name.tap()
        // return goes from box to box. Never a swipe or a tap here: a swipe with the keyboard up can start on it (the iPad typed
        // "Yyyyyy" after the name), and on the iPhone the last box can lie under Make it, where a tap presses the bar
        let pw = app.secureTextFields["pdf-id-pw"].firstMatch, twice = app.secureTextFields["pdf-id-again"].firstMatch
        let boxes = [(name, "Test Signer\n"), (app.textFields["pdf-id-email"].firstMatch, "\n"), (app.textFields["pdf-id-org"].firstMatch, "\n"),
                     (pw, "kinetics7\n"), (twice, "kinetics7")]
        for (box, words) in boxes {
            XCTAssertTrue(box.waitForExistence(timeout: 4), "return didn't go on to \(box)")
            box.typeText(words)
            sleep(1)
        }
        shot("pdf-signed-make-id")
        button("pdf-digital-go").tap()
        XCTAssertTrue(button("pdf-id").waitForExistence(timeout: 60), "the ID wasn't made: \(words("pdf-digital-err").exists ? words("pdf-digital-err").label : "nothing said")")
        shot("pdf-signed-look")
        button("pdf-digital-go").tap()
        let place = app.otherElements["pdf-digital-place-on"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 30), "no page to put the box on")
        sleep(1)
        shot("pdf-signed-place")
        place.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()

        let bar = words("pdf-signed-bar")
        XCTAssertTrue(bar.waitForExistence(timeout: 60), "no bar over the signed PDF")
        XCTAssertEqual(bar.label, "Signed by Test Signer, not changed since")
        shot("pdf-signed-bar")

        // saved and read again from what was written: still good, so Save wrote the signed bytes untouched
        button("pdf-save").tap()
        XCTAssertTrue(words("pdf-saved").waitForExistence(timeout: 8), "Save didn't say so")
        button("pdf-tab-close").tap()
        let again = button("pdf-recent")
        XCTAssertTrue(again.waitForExistence(timeout: 8), "the start page doesn't list the worksheet")
        again.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 40), "the saved PDF isn't signed")
        XCTAssertEqual(bar.label, "Signed by Test Signer, not changed since")
        button("pdf-signed-details").tap()
        XCTAssertTrue(words("pdf-sign-status").waitForExistence(timeout: 40), "Details shows no signature")
        XCTAssertEqual(words("pdf-sign-status").label, "Not changed since")
        shot("pdf-signed-details")
        button("pdf-own-close").tap()
        sleep(1)

        // a change asks first; a copy is made to change, and the signed one stays
        button("pdf-more").tap()
        let form = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-prepare-form' OR label == 'Prepare form'")).firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 8), "no Prepare form in ⋯")
        form.tap()
        let ask = app.alerts["This PDF is digitally signed"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 8), "nothing asked before changing a signed PDF")
        shot("pdf-signed-ask")
        ask.buttons["Work on a copy"].tap()
        let done = button("pdf-form-done")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "the copy didn't go on to Prepare form")
        done.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'pdf-tab' AND label CONTAINS 'copy'")).firstMatch.waitForExistence(timeout: 5), "the copy has no tab")
        let touched = app.staticTexts.matching(NSPredicate(format: "identifier == 'pdf-signed-bar' AND label CONTAINS 'you have changed it since'")).firstMatch
        XCTAssertTrue(touched.waitForExistence(timeout: 20), "the copy's bar doesn't say it was changed")
        shot("pdf-signed-copy")
    }

    func testCleanScansAndArchiveCopy() {
        open(["-NexusTestPdfScan"])
        tool("clean")
        let count = words("pdf-clean-count")
        show(count, beside: "pdf-clean-")
        XCTAssertTrue(count.label.contains("2 scans"), "it says \(count.label)")
        XCTAssertTrue(count.label.contains("one ordinary page"), "it says \(count.label)")
        let turned = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'After, turned'")).firstMatch
        // back up to the preview, and no further: a swipe down on a list already at its top closes the sheet
        let top = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'pdf-clean-shown', 'pdf-clean-before', 'pdf-clean-after'}")).firstMatch
        for _ in 0..<3 where !(turned.exists || (top.exists && top.isHittable)) {
            app.collectionViews.containing(NSPredicate(format: "identifier BEGINSWITH 'pdf-clean-'")).firstMatch.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(turned.waitForExistence(timeout: 60), "the preview didn't straighten the page")
        shot("pdf-signed-clean")
        show(button("pdf-all-run"), beside: "pdf-clean-")
        button("pdf-all-run").tap()
        result("Cleaned 2 pages, 2 straightened", timeout: 240)
        shot("pdf-signed-cleaned")
        app.navigationBars.buttons["All tools"].firstMatch.tap()
        sleep(1)
        show(button("pdf-all-archive"), beside: "pdf-all-")
        button("pdf-all-archive").tap()
        XCTAssertTrue(button("pdf-all-run").waitForExistence(timeout: 6), "Archive copy didn't open")
        button("pdf-all-run").tap()
        result("archive.pdf beside the PDF", timeout: 180)
        shot("pdf-signed-archive")
    }
}

final class PdfSignedPhoneTests: PdfSignedTests {
    override class var forPhone: Bool { true }
}
