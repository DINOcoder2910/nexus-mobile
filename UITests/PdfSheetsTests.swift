// covers: Sources/Pdf/PdfLayersPanel.swift, Sources/Pdf/PdfSide.swift, Sources/Pdf/PdfPrint.swift, Sources/Pdf/PdfSteps.swift, Resources/PdfEdit/, tools/pdfedit/, Packages/NexusCore/Sources/NexusCore/PdfLayers.swift, Packages/NexusCore/Sources/NexusCore/PdfSteps.swift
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
            if (red() > 0.03) == on { return }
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
}

final class PdfSheetsPhoneTests: PdfSheetsTests {
    override class var forPhone: Bool { true }
}
