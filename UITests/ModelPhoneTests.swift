// covers: Sources/Screens/{ModelPage,FilesView}.swift, Sources/Common/ModelView.swift, NC/Model3D*.swift
import XCTest

/// ModelTests' twin on the iPhone: Go › Files › a 3D model with its crank turned, and a print file too long for the printer.
final class ModelPhoneTests: XCTestCase {
    let app = XCUIApplication()

    func testAModelOpensOnTheIPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        continueAfterFailure = true
        app.launchArguments = ["-NexusTestModel"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let go = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
        _ = app.descendants(matching: .any)["today-list"].waitForExistence(timeout: 20)
        sleep(1)
        go.tap()
        let files = app.buttons.matching(NSPredicate(format: "identifier == 'sidebar-files' OR label == 'Files'")).firstMatch
        var tries = 0
        while !(files.exists && files.isHittable) && tries < 8 {
            if !go.isSelected { go.tap() } else { app.swipeUp() }
            sleep(1)
            tries += 1
        }
        XCTAssertTrue(files.exists, "no Files on Go")
        files.tap()
        ModelSteps.run(app, self, "iphone")
    }
}
