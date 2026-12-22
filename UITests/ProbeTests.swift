// covers: Sources/ProbeLists.swift
import XCTest

/// This branch only: presses and holds a row of each list on the bench and says which opened its menu.
final class ProbeTests: XCTestCase {
    func testHoldMenus() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-NexusProbe"]
        app.launch()
        XCTAssertTrue(app.staticTexts["probe-said"].waitForExistence(timeout: 30))
        sleep(3)
        for round in 1...2 {
            for k in ["A", "B", "C", "D", "E", "F", "G", "H"] {
                let row = app.buttons["probe-\(k)-one"].firstMatch
                guard row.waitForExistence(timeout: 5) else { print("PROBE \(round) \(k) no row"); continue }
                row.press(forDuration: 1.2)
                let item = app.buttons["menu \(k)"].firstMatch
                let up = item.waitForExistence(timeout: 4)
                print("PROBE \(round) \(k) menu \(up)")
                if round == 1 {
                    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "probe-\(k)"; a.lifetime = .keepAlways; add(a)
                }
                if up { item.tap() }
                sleep(1)
                print("PROBE \(round) \(k) said \(app.staticTexts["probe-said"].label)")
            }
        }
    }
}
