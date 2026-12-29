// covers: Sources/Screens/AppVolumesSection.swift, Sources/Screens/SmartHomeView.swift, Sources/Common/LaptopAsk.swift, NC/AppVolumes.swift, UITests/Support/SlidePage.swift
import XCTest
import UIKit

/// Apps on the laptop (Settings › Smart home, the last row under Speakers, opened; AppVolumesSection.swift): the laptop's own volume, a slider and a mute
/// for each app, "Lower music while someone talks", and what it says when the laptop can't answer. `-NexusTestSmartHome` answers from
/// AppVolumesDemo (`-NexusTestVolumes` picks how the laptop is), never a hub. iPad here, the iPhone below; screenshots "volumes-…".
class VolumesTests: XCTestCase {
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
        let full = "volumes-\(device)-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func words(_ id: String) -> XCUIElement { app.staticTexts[id].firstMatch }

    /// on screen, clear of the bars at the top and the foot
    func reveal(_ e: XCUIElement, _ why: String) {
        app.bringIntoPage(e, "Smart home", why)
    }

    func waitFor(_ e: XCUIElement, _ format: String, _ why: String) {
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: e)
        let ok = XCTWaiter().wait(for: [x], timeout: 15) == .completed
        XCTAssertTrue(ok, "\(why) (it reads: \(e.exists ? e.label : "nothing"))")
    }

    func openSmartHome(_ mode: String = "", dark: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSmartHome"] + (mode.isEmpty ? [] : ["-NexusTestVolumes", mode]) + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        if Self.forPhone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            go.tap()
            let row = app.buttons["Settings"].firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        let home = app.descendants(matching: .any)["settings-smarthome"].firstMatch
        app.openSettingsSection("smarthome")
        if !app.navigationBars["Smart home"].firstMatch.waitForExistence(timeout: 5), home.exists { home.tap() }
        XCTAssertTrue(app.navigationBars["Smart home"].firstMatch.waitForExistence(timeout: 10), "Smart home didn't open")
        let row = app.buttons["volumes-open"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Apps on the laptop")
        reveal(row, "Apps on the laptop can't be reached")
        // (its answer first: opened while it still asks, it would ask once more)
        waitFor(row, "NOT value CONTAINS 'asking the laptop'", "the laptop didn't answer")
        row.tap()
    }

    /// a slider moved, an app muted and heard again, the laptop muted, the switch
    func testVolumes() {
        openSmartHome()
        let row = app.buttons["volumes-open"].firstMatch
        XCTAssertEqual(row.value as? String, "Google Chrome, Spotify playing", "the row doesn't say who makes sound")
        let laptop = app.sliders["volumes-slider-laptop"].firstMatch
        reveal(laptop, "no volume for the laptop itself")
        laptop.adjust(toNormalizedSliderPosition: 0.8)
        let own = words("volumes-level-laptop")
        waitFor(own, "label != '45'", "the laptop's volume didn't follow the slider")
        app.buttons["volumes-mute-laptop"].firstMatch.tap()
        waitFor(own, "label == 'Muted'", "the laptop isn't muted")

        let chrome = app.buttons["volumes-mute-chrome.exe"].firstMatch
        reveal(chrome, "no mute for Chrome")
        chrome.tap()
        waitFor(words("volumes-level-chrome.exe"), "label == 'Muted'", "Chrome isn't muted")
        let spotify = app.sliders["volumes-slider-spotify.exe"].firstMatch
        reveal(spotify, "no slider for Spotify")
        shot("apps-light")
        spotify.adjust(toNormalizedSliderPosition: 0.3)
        let level = words("volumes-level-spotify.exe")
        waitFor(level, "label != '80'", "Spotify's level didn't follow the slider")
        let left = level.label
        // the answers that were on their way have come: the slider is where the finger left it
        sleep(2)
        XCTAssertEqual(level.label, left, "an answer moved the slider after the finger left it")

        let dip = app.switches["volumes-dip"].firstMatch
        reveal(dip, "no switch for lowering music")
        dip.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        waitFor(dip, "value == '0'", "the switch didn't turn off")
        shot("switch-light")
    }

    func testLoweredWhileSomeoneTalks() {
        openSmartHome("talk", dark: true)
        let note = words("volumes-state-spotify.exe")
        reveal(note, "Spotify doesn't say it is lowered")
        XCTAssertEqual(note.label, "Lowered while someone talks")
        shot("talk-dark")
    }

    /// closed, then back at Look again
    func testTheLaptopIsAway() {
        openSmartHome("away")
        let again = app.buttons["volumes-again"].firstMatch
        reveal(again, "no Look again while the laptop is away")
        XCTAssertTrue(words("volumes-error").label.contains("isn't connected"), "it doesn't say the laptop's Nexus is closed")
        shot("away-light")
        again.tap()
        XCTAssertTrue(app.sliders["volumes-slider-laptop"].firstMatch.waitForExistence(timeout: 10), "the volumes didn't come back")
    }

    func testAnOlderLaptop() {
        openSmartHome("old")
        reveal(app.buttons["volumes-again"].firstMatch, "nothing said for an older laptop")
        XCTAssertTrue(words("volumes-error").label.contains("needs its update"), "it doesn't say the laptop needs its update")
        shot("old-light")
    }

    func testNothingPlays() {
        openSmartHome("quiet")
        reveal(words("volumes-none"), "nothing said when no app uses the sound")
        shot("quiet-light")
    }
}

/// the same on the iPhone
final class VolumesPhoneTests: VolumesTests {
    override class var forPhone: Bool { true }
}
