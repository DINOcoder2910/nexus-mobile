// covers: Sources/Pdf/PdfMindMapView.swift, Sources/Pdf/PdfTranslation.swift, Sources/Pdf/PdfReader.swift, Resources/PdfEdit/**, Packages/NexusCore/Sources/NexusCore/PdfMindMap.swift
import XCTest
import UIKit

/// Nexus PDF for reading on the iPad (this class) and the iPhone (PdfReadingPhoneTests), on -NexusTestPdfApp's worksheet with
/// ClaudeDemo's replies: a mind map made, a point's page, one changed and undone, kept as a Brain note; the PDF translated in its own
/// layout and saved beside it; Show beside (iPad). "pdf-read-…" / "phone-pdf-read-…" screenshots.
class PdfReadingTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusClaudeDemo", "-NexusTestSlowToast"]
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

    func button(_ id: String, _ timeout: TimeInterval = 8) -> XCUIElement {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "no \(id)")
        return b
    }

    /// a button whose id starts so, holding these words
    func point(_ prefix: String, _ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", prefix, words)).firstMatch
    }

    func testReadsAsAMindMap() {
        openAllTools()
        tool("map")
        XCTAssertTrue(button("pdf-map-undo", 40).exists)
        sleep(1)
        let row = phone ? "pdf-map-row-" : "pdf-map-point-"
        XCTAssertTrue(point(row, "Catalysts").waitForExistence(timeout: 8), "the map has no Catalysts")
        shot("pdf-read-map")
        if phone {
            // the outline starts with its branches; one opens
            XCTAssertFalse(point(row, "Another route").exists, "the outline didn't start folded")
            app.buttons.matching(NSPredicate(format: "label == 'Open Catalysts'")).firstMatch.tap()
            XCTAssertTrue(point(row, "Another route").waitForExistence(timeout: 5), "Catalysts didn't open")
            shot("pdf-read-map-open")
        }
        point(row, "Catalysts").tap()
        XCTAssertTrue(button("pdf-map-go").label.contains("page 1"))
        sleep(1)
        shot("pdf-read-map-page")
        // changed, and back with Undo
        button("pdf-map-change").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no box for the words")
        field.tap()
        field.typeText(" and enzymes")
        app.alerts.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(point(row, "enzymes").waitForExistence(timeout: 5), "the point didn't change")
        button("pdf-map-undo").tap()
        XCTAssertTrue(point(row, "enzymes").waitForNonExistence(timeout: 5), "Undo didn't bring it back")
        // kept in the Brain
        button("pdf-map-keep").tap()
        button("pdf-map-brain").tap()
        let said = app.staticTexts["pdf-map-said"].firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 30), "nothing said it was kept")
        XCTAssertTrue(said.label.contains("Kept in your Brain"), said.label)
        if phone {
            app.segmentedControls["pdf-map-as"].firstMatch.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(point("pdf-map-point-", "Catalysts").waitForExistence(timeout: 5), "no map on the iPhone")
            sleep(1)
            shot("pdf-read-map-drawn")
        }
        // a point's page in the PDF itself
        button("pdf-map-go").tap()
        XCTAssertTrue(button("pdf-more").waitForExistence(timeout: 5), "the PDF didn't come back")
    }

    func testReadsTranslated() {
        openAllTools()
        tool("translate")
        let into = app.textFields["pdf-translate-language"].firstMatch
        XCTAssertTrue(into.waitForExistence(timeout: 6))
        button("pdf-translate-languages").tap()
        app.buttons["Spanish"].firstMatch.tap()
        XCTAssertEqual(into.value as? String, "Spanish")
        button("pdf-translate-beside").tap()
        let save = button("pdf-beside-save", 15)
        // both pages are translated: Stop is gone and saving is on
        let stop = app.buttons["pdf-beside-stop"].firstMatch
        XCTAssertTrue(stop.waitForNonExistence(timeout: 90), "the translation didn't end")
        let state = app.staticTexts["pdf-beside-state"].firstMatch
        XCTAssertFalse(state.exists && state.label.contains("Stopped"), state.exists ? state.label : "")
        XCTAssertTrue(save.isEnabled, "nothing to save")
        sleep(2)
        shot("pdf-read-translated")
        if phone {
            app.segmentedControls["pdf-beside-switch"].firstMatch.buttons["Original"].tap()
            sleep(1)
            shot("pdf-read-original")
        }
        save.tap()
        let saved = app.staticTexts.matching(NSPredicate(format: "identifier == 'pdf-beside-state' AND label CONTAINS '(Spanish).pdf'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 30), "the translation wasn't saved")
        button("pdf-beside-close").tap()
        XCTAssertTrue(button("pdf-more").waitForExistence(timeout: 5), "the PDF didn't come back")
    }

    func testReadsTwoPlacesBeside() throws {
        try XCTSkipIf(phone, "Show beside is the iPad's")
        button("pdf-more").tap()
        let beside = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-more-beside' OR label == 'Show beside'")).firstMatch
        XCTAssertTrue(beside.waitForExistence(timeout: 8), "no Show beside in ⋯")
        beside.tap()
        let here = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-beside-self' OR label == 'This PDF, at another place'")).firstMatch
        XCTAssertTrue(here.waitForExistence(timeout: 8))
        here.tap()
        XCTAssertTrue(button("pdf-half-close").waitForExistence(timeout: 8), "no second half")
        sleep(1)
        shot("pdf-read-beside")
        button("pdf-half-close").tap()
        XCTAssertTrue(app.buttons["pdf-half-close"].firstMatch.waitForNonExistence(timeout: 5))
    }
}

final class PdfReadingPhoneTests: PdfReadingTests {
    override class var forPhone: Bool { true }
}
