// covers: Sources/Pdf/PdfLayersPanel.swift, Sources/Pdf/PdfSide.swift, Sources/Pdf/PdfPrint.swift, Sources/Pdf/PdfSteps.swift, Resources/PdfEdit/**, Packages/NexusCore/Sources/NexusCore/PdfLayers.swift, Packages/NexusCore/Sources/NexusCore/PdfSteps.swift, NC/PdfSheetWords.swift, NC/PdfWhole.swift
import XCTest
import UIKit

/// Nexus PDF's layers, booklet and poster, and Same steps on many PDFs, on the iPad (this class) and the iPhone (PdfSheetsPhoneTests),
/// on -NexusTestPdfLayers's floor plan: two layers, the second (a big red block) hidden to start with. Whether a layer shows is read
/// from the screen's own colours. "pdf-sheets-…" / "phone-pdf-sheets-…" screenshots.
class PdfSheetsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPdfApp", "-NexusTestPdfLayers"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.descendants(matching: .any)["pdf-pages"].firstMatch.waitForExistence(timeout: 25), "Nexus PDF didn't open the floor plan")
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

    func button(_ id: String, _ timeout: TimeInterval = 8) -> XCUIElement {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: timeout), "no \(id)")
        return b
    }

    /// how much of the screen (0 to 1) is the Wiring layer's red
    func red() -> Double {
        guard let img = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let w = 120, h = 120
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i] > 130 && px[i + 1] < 60 && px[i + 2] < 60 { n += 1 }
        return Double(n) / Double(w * h)
    }

    func waitRed(_ on: Bool, _ why: String) {
        let end = Date().addingTimeInterval(25)
        while Date() < end {
            // (on the iPhone the side covers most of the block: 0.02 of the screen is left, and none when it is hidden)
            if (red() > 0.01) == on { return }
            usleep(500_000)
        }
        XCTFail("\(why): \(red()) of the screen is red")
    }

    func openLayers() {
        let pane = app.segmentedControls["pdf-side-pane"].firstMatch
        if !pane.waitForExistence(timeout: 2) { button("pdf-side-toggle").tap() }
        XCTAssertTrue(pane.waitForExistence(timeout: 6), "the side didn't open")
        let layers = pane.buttons["Layers"]
        XCTAssertTrue(layers.waitForExistence(timeout: 25), "no Layers tab")
        layers.tap()
        _ = button("pdf-layer-0")
        sleep(1)
    }

    func testLayersShowHideAndFlatten() throws {
        waitRed(false, "the layer that starts hidden shows")
        openLayers()
        XCTAssertEqual(app.buttons["pdf-layer-1"].firstMatch.label, "Show Wiring")
        shot("pdf-sheets-layers")
        app.buttons["pdf-layer-1"].firstMatch.tap()
        waitRed(true, "Wiring doesn't show")
        shot("pdf-sheets-layers-all")
        button("pdf-layers-none").tap()
        waitRed(false, "Hide all left Wiring")
        button("pdf-layers-all").tap()
        waitRed(true, "Show all left Wiring hidden")
        button("pdf-layers-keep").tap()
        XCTAssertTrue(app.buttons["pdf-layers-keep"].firstMatch.waitForNonExistence(timeout: 20), "it isn't how the PDF starts now")
        waitRed(true, "Wiring went after Keep it this way")
        app.buttons["pdf-layer-1"].firstMatch.tap()
        waitRed(false, "Wiring still shows")
        button("pdf-layers-flatten").tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 6), "Flatten didn't ask")
        shot("pdf-sheets-layers-flatten")
        ask.buttons["Flatten"].tap()
        XCTAssertTrue(app.buttons["pdf-layer-0"].firstMatch.waitForNonExistence(timeout: 20), "there are layers still")
        waitRed(false, "what was hidden came back")
    }

    /// ⋯ › All tools… › this one
    func openTool(_ id: String) {
        // (on the iPhone the side is a sheet over the page: down with it first)
        let pane = app.segmentedControls["pdf-side-pane"].firstMatch
        if phone, pane.exists {
            let top = pane.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.4))
            top.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            XCTAssertTrue(pane.waitForNonExistence(timeout: 6), "the side didn't close")
        }
        button("pdf-more").tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-all-tools' OR label == 'All tools…'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "no All tools… in ⋯")
        item.tap()
        _ = button("pdf-all-ocr")
        sleep(1)
        // (a row further down the iPhone's list isn't there until it is scrolled to)
        let row = app.buttons[id].firstMatch
        seek(row, id)
        row.tap()
    }

    func closeTools() {
        let back = app.navigationBars.buttons["All tools"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back to All tools")
        back.tap()
        button("pdf-all-done").tap()
    }

    /// the side has no Layers any more
    func noLayers() {
        let pane = app.segmentedControls["pdf-side-pane"].firstMatch
        if !pane.waitForExistence(timeout: 2) { button("pdf-side-toggle").tap() }
        XCTAssertTrue(pane.waitForExistence(timeout: 6), "the side didn't open")
        XCTAssertTrue(pane.buttons["Layers"].waitForNonExistence(timeout: 20), "there are layers still")
    }

    /// a layer the PDF shows but he hid: redacting a word leaves it neither in the page's new picture nor in the PDF
    func testRedactingTakesHiddenLayersOut() throws {
        openLayers()
        app.buttons["pdf-layer-1"].firstMatch.tap()
        waitRed(true, "Wiring doesn't show")
        button("pdf-layers-keep").tap()
        XCTAssertTrue(app.buttons["pdf-layers-keep"].firstMatch.waitForNonExistence(timeout: 20), "it isn't how the PDF starts now")
        app.buttons["pdf-layer-1"].firstMatch.tap()
        waitRed(false, "Wiring still shows")
        openTool("pdf-all-redact")
        let words = app.descendants(matching: .any)["pdf-redact-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8), "no words to black out")
        words.tap()
        words.typeText("Floor")
        button("pdf-redact-find").tap()
        button("pdf-all-run").tap()
        let done = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Blacked out'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 60), "it didn't redact")
        shot("pdf-sheets-layers-redacted")
        closeTools()
        waitRed(false, "what was hidden is in the redacted page")
        noLayers()
    }

    /// Remove hidden information takes out a layer that starts hidden
    func testHiddenInformationTakesHiddenLayersOut() throws {
        waitRed(false, "the layer that starts hidden shows")
        openTool("pdf-all-scrub")
        button("pdf-all-run").tap()
        let done = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Took out the hidden layers'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 30), "it didn't take the hidden layer out")
        shot("pdf-sheets-layers-scrubbed")
        closeTools()
        waitRed(false, "what was hidden came back")
        noLayers()
    }

    /// swipes the open sheet's form up until this shows
    func seek(_ e: XCUIElement, _ id: String) {
        let has = NSPredicate(format: "identifier BEGINSWITH 'pdf-print-' OR identifier BEGINSWITH 'pdf-steps-' OR identifier BEGINSWITH 'pdf-all-'")
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 9 {
            let lists = [app.collectionViews.containing(has).firstMatch, app.tables.containing(has).firstMatch, app.scrollViews.containing(has).firstMatch]
            // (a third of the list at a time: a whole swipe took the thing looked for up under the sheet's title)
            let list = lists.first(where: { $0.exists }) ?? app.windows.firstMatch
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)), withVelocity: .slow, thenHoldForDuration: 0.2)
            swipes += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 4), "no \(id)")
    }

    /// two PDFs (the hook adds the worksheet to the open one) made one numbered bundle, beside them
    func testSameStepsOnTwoPdfs() throws {
        button("pdf-more").tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-all-tools' OR label == 'All tools…'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "no All tools… in ⋯")
        item.tap()
        let row = button("pdf-all-steps")
        sleep(1)
        if !row.isHittable { app.swipeUp(velocity: .slow) }
        row.tap()
        let ready = app.buttons["pdf-steps-ready-One numbered bundle"].firstMatch
        seek(ready, "the ready lists")
        shot("pdf-sheets-steps-start")
        ready.tap()
        sleep(1)
        shot("pdf-sheets-steps")
        let go = app.buttons["pdf-steps-go"].firstMatch
        seek(go, "Run")
        XCTAssertEqual(go.label, "Run on 2 PDFs")
        go.tap()
        let sum = app.staticTexts["pdf-steps-sum"].firstMatch
        XCTAssertTrue(sum.waitForExistence(timeout: 90), "the run didn't end")
        XCTAssertTrue(sum.label.hasPrefix("3 done."), sum.label)
        shot("pdf-sheets-steps-done")
        button("pdf-steps-open-2").tap()
        XCTAssertTrue(app.buttons["pdf-steps-open-2"].firstMatch.waitForNonExistence(timeout: 8), "All tools stayed open")
        sleep(2)
        shot("pdf-sheets-steps-made")
    }

    func testBookletAndPoster() throws {
        let direct = app.buttons["pdf-print"].firstMatch
        if direct.waitForExistence(timeout: 3), direct.isHittable { direct.tap() } else {
            button("pdf-more").tap()
            let item = app.buttons.matching(NSPredicate(format: "identifier == 'pdf-print-menu' OR label == 'Print or save…'")).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 8), "no Print or save… in ⋯")
            item.tap()
        }
        let layout = app.segmentedControls["pdf-print-layout"].firstMatch
        seek(layout, "Layout")
        layout.buttons["Booklet"].tap()
        let booklet = app.staticTexts.matching(NSPredicate(format: "identifier == 'pdf-print-sum' AND label == '2 pages on 1 sheet, folded in the middle and stapled'")).firstMatch
        seek(booklet, "the booklet's sheets")
        sleep(1)
        shot("pdf-sheets-booklet")
        var swipes = 0
        while !layout.isHittable && swipes < 4 { app.swipeDown(velocity: .slow); swipes += 1 }
        layout.buttons["Poster"].tap()
        let poster = app.staticTexts.matching(NSPredicate(format: "identifier == 'pdf-print-sum' AND label BEGINSWITH 'Page 1 over' AND label CONTAINS '2 across'")).firstMatch
        seek(poster, "the poster's sheets")
        sleep(1)
        shot("pdf-sheets-poster")
        // (kept for next time: put back for the other tests)
        swipes = 0
        while !layout.isHittable && swipes < 4 { app.swipeDown(velocity: .slow); swipes += 1 }
        layout.buttons["Pages"].tap()
    }
}

final class PdfSheetsPhoneTests: PdfSheetsTests {
    override class var forPhone: Bool { true }
}
