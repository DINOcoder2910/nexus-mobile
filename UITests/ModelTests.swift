// covers: Sources/Screens/{ModelPage,FilesView}.swift, Sources/Common/ModelView.swift, NC/Model3D*.swift
import XCTest

/// A 3D model in Files opens on its own page: its parts with sizes, what fits the printer, a joint moved with a slider, a part hidden.
/// Sample data plus "Hand crank.glb" (with its joints) and "Long beam.stl" at the top of Files (`-NexusTestModel`). The screenshots are
/// "model-…". The iPhone's twin is ModelPhoneTests.
final class ModelTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestModel"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.otherElements["today-list"].waitForExistence(timeout: 30), "Today isn't up after the sample data")
    }

    func testAModelOpensMovesAndSaysWhatFits() {
        let files = app.buttons["Files"].firstMatch
        var tries = 0
        while !(files.exists && files.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(files.exists, "no Files row")
        files.tap()
        ModelSteps.run(app, self, "ipad")
    }
}

/// what both devices do once Files is open
enum ModelSteps {
    static func shot(_ test: XCTestCase, _ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        test.add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    static func open(_ app: XCUIApplication, _ name: String) {
        let row = app.descendants(matching: .any)["file-\(name)"].firstMatch
        var down = 0
        while !(row.waitForExistence(timeout: 3) && row.isHittable) && down < 8 { app.swipeUp(); down += 1 }
        XCTAssertTrue(row.exists, "Files doesn't list \(name)")
        row.tap()
    }

    static func run(_ app: XCUIApplication, _ test: XCTestCase, _ device: String) {
        open(app, "Hand crank.glb")
        let fit = app.descendants(matching: .any)["model-fit"].firstMatch
        XCTAssertTrue(fit.waitForExistence(timeout: 20), "the 3D page didn't open")
        XCTAssertTrue(fit.label.contains("Every part fits the P1S"), "the fit line says: \(fit.label)")
        sleep(2)
        shot(test, "model-\(device)-open")
        let crank = app.sliders["model-joint-Handle"].firstMatch
        XCTAssertTrue(crank.waitForExistence(timeout: 5), "no slider for the crank: its joints file wasn't read")
        crank.adjust(toNormalizedSliderPosition: 0.3)
        let part = app.buttons["model-part-Wheel"].firstMatch
        // the iPhone's list is short: its parts come up under the slider
        if !part.waitForExistence(timeout: 3) || !part.isHittable {
            fit.press(forDuration: 0.05, thenDragTo: app.descendants(matching: .any)["model-stage"].firstMatch)
            sleep(1)
        }
        XCTAssertTrue(part.waitForExistence(timeout: 5), "the parts aren't listed")
        if part.isHittable { part.tap() }
        sleep(1)
        shot(test, "model-\(device)-moved")
        let cut = app.sliders["model-cut"].firstMatch
        XCTAssertTrue(cut.waitForExistence(timeout: 5), "no Cut slider")
        cut.adjust(toNormalizedSliderPosition: 0.6)
        sleep(2)
        shot(test, "model-\(device)-cut")
        app.buttons["model-done"].firstMatch.tap()
        open(app, "Long beam.stl")
        XCTAssertTrue(fit.waitForExistence(timeout: 20), "the print file didn't open")
        XCTAssertTrue(fit.label.contains("Too big for the P1S by 124 mm"), "the fit line says: \(fit.label)")
        sleep(1)
        shot(test, "model-\(device)-too-big")
        app.buttons["model-done"].firstMatch.tap()
    }
}
