// covers: Sources/Kit/LayoutMode.swift, Sources/Kit/Panes.swift, NC/PanesPlan.swift
import XCTest

/// Normal and Compact (Dec 28 2026): Settings › Look › Layout switches to Compact and back, and says which is on. Dark pictures
/// "layout-…". The iPhone's are LayoutModePhoneTests.
class LayoutModeTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (Self.forPhone ? "layout-iphone-" : "layout-ipad-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func choice(_ mode: String) -> XCUIElement { app.buttons["settings-layout-" + mode].firstMatch }

    func pick(_ mode: String) {
        choice(mode).tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: choice(mode))
        XCTAssertEqual(XCTWaiter().wait(for: [on], timeout: 8), .completed, "\(mode) isn't on after its tap")
    }

    func testCompactAndBack() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSettings", "well", "-NexusTestDark"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        let line = app.descendants(matching: .any).matching(identifier: "settings-line").firstMatch
        XCTAssertTrue(app.goStraight(to: "settings", until: line), "Settings didn't open")
        app.openSettingsSection("look")
        XCTAssertTrue(choice("compact").waitForExistence(timeout: 10), "Look has no Layout")
        // (a run that stopped halfway leaves the simulator in Compact)
        pick("normal")
        XCTAssertFalse(choice("compact").isSelected)
        shot("normal-dark")
        pick("compact")
        XCTAssertFalse(choice("normal").isSelected)
        shot("compact-dark")
        pick("normal")
    }
}
