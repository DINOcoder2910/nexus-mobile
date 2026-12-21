// covers: Sources/Common/Glass.swift, Sources/Common/UndoBar.swift, Sources/Search/GoAnywhereSheet.swift
import XCTest
import UIKit

/// Glass (Dec 18 2026, the laptop's Settings › Appearance › Glass): Settings › Look has the Glass switch, on to start, and it turns
/// off and on again. The drawer's and Go anywhere's own tests photograph them as glass. Screenshots "glass-…" for the ship it.
class GlassTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var device: String { Self.forPhone ? "iphone" : "ipad" }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let full = "glass-\(device)-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func openSettings() {
        if Self.forPhone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
            let row = app.buttons["Settings"].firstMatch
            var n = 0
            while !(row.exists && row.isHittable) && n < 8 { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp(); n += 1 }
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        sleep(2)
    }

    func testGlassSwitchInSettingsLook() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 15) { sample.tap() }
        openSettings()
        let glassSwitch = app.switches["settings-glass"].firstMatch
        var swipes = 0
        while !(glassSwitch.exists && glassSwitch.isHittable) && swipes < 20 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(glassSwitch.isHittable, "Settings has no Glass switch")
        XCTAssertEqual(glassSwitch.value as? String, "1", "Glass isn't on to start")
        shot("settings")
        glassSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let solid = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "are solid")).firstMatch
        // the switch can stop at the screen's foot, with the footer under it out of the list's tree: bring it up
        if !solid.waitForExistence(timeout: 3) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(solid.waitForExistence(timeout: 5), "turning Glass off doesn't say the layers are solid")
        while !(glassSwitch.exists && glassSwitch.isHittable) && swipes < 24 { app.swipeDown(velocity: .slow); swipes += 1 }
        glassSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(glassSwitch.value as? String, "1", "Glass doesn't turn on again")
    }
}

final class GlassPhoneTests: GlassTests {
    override class var forPhone: Bool { true }
}
