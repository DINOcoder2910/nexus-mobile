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

    /// Taps the switch at the row's right end: the element is the whole row, and nine tenths along it is short of the switch on a
    /// wide iPad (train 19: "turning Glass off doesn't switch it off", the switch still on in the picture)
    func flip(_ row: XCUIElement) {
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -30, dy: 0)).tap()
    }

    func testGlassSwitchInSettingsLook() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 15) { sample.tap() }
        openSettings()
        app.openSettingsSection("look")
        let glassSwitch = app.switches["settings-glass"].firstMatch
        var swipes = 0
        while !(glassSwitch.exists && glassSwitch.isHittable) && swipes < 20 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(glassSwitch.isHittable, "Settings has no Glass switch")
        XCTAssertEqual(glassSwitch.value as? String, "1", "Glass isn't on to start")
        shot("settings")
        flip(glassSwitch)
        // the switch itself says Glass is off (its footer sits under it, often outside the list's tree: train 19 run 2 never saw it)
        let off = NSPredicate(format: "value == %@", "0")
        let gone = XCTNSPredicateExpectation(predicate: off, object: glassSwitch)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "turning Glass off doesn't switch it off")
        while !(glassSwitch.exists && glassSwitch.isHittable) && swipes < 24 { app.swipeDown(velocity: .slow); swipes += 1 }
        flip(glassSwitch)
        XCTAssertEqual(glassSwitch.value as? String, "1", "Glass doesn't turn on again")
    }
}

final class GlassPhoneTests: GlassTests {
    override class var forPhone: Bool { true }
}
