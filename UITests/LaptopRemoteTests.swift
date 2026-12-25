// covers: Sources/Sync/LaptopRemote.swift, Sources/Screens/LaptopSettings.swift, NC/PadRemote.swift, NC/DeviceFile.swift
import XCTest
import UIKit

/// The live Remote (Settings › Laptop › Open Remote; the laptop's docs/sync.md "The live remote"). `-NexusTestLaptop` stands a
/// laptop named Duo up on this device's loopback (LaptopRemote.swift PadFake), answering as the laptop's padlink.rs does, so the
/// Remote connects live with nothing outside the simulator; its "Got:" line lists each kind of line that arrived (m a move, c a
/// click, k a key, t typing, go a place, fw a window). iPad here, the iPhone below; screenshots "remote-…".
class LaptopRemoteTests: XCTestCase {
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
        let full = "remote-\(device)-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func shown(_ e: XCUIElement) -> Bool {
        guard e.exists, e.isHittable else { return false }
        let w = app.windows.firstMatch.frame
        return e.frame.minY > w.minY + 60 && e.frame.maxY < w.maxY - 60
    }

    func reveal(_ e: XCUIElement) {
        var swipes = 0
        while !shown(e) && swipes < 16 { app.swipeUp(velocity: .slow); swipes += 1 }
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

    /// the fake laptop got a line of this kind
    func waitGot(_ kind: String, _ why: String) {
        let got = el("remote-got")
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", " \(kind)"), evaluatedWith: got)], timeout: 10) == .completed
        XCTAssertTrue(ok, "\(why) (it got: \(got.exists ? got.label : "nothing"))")
    }

    func part(_ name: String) {
        let b = app.segmentedControls.buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(name) part")
        b.tap()
        sleep(1)
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestLaptop"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 15) { sample.tap() }
        _ = app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 15)
        openSettings()
        app.openSettingsSection("laptop")

        let open = el("laptop-remote-open")
        reveal(open)
        XCTAssertTrue(open.waitForExistence(timeout: 15), "Settings › Laptop has no Open Remote")
        open.tap()
        let status = el("remote-status")
        let live = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", "Live · Duo"), evaluatedWith: status)], timeout: 20) == .completed
        XCTAssertTrue(live, "the Remote didn't connect to the laptop (it says: \(status.exists ? status.label : "nothing"))")
        if Self.forPhone { shot("touchpad-\(mode)") } else { shot("keys-\(mode)") }

        // the touchpad: a finger moves the pointer, a tap clicks
        let pad = el("remote-pad")
        XCTAssertTrue(pad.exists, "no touchpad")
        let from = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
        let to = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55))
        from.press(forDuration: 0.05, thenDragTo: to)
        waitGot("m", "a drag on the touchpad didn't move the pointer")
        pad.tap()
        waitGot("c", "a tap on the touchpad didn't click")
        // a shortcut (on the iPhone, Keys is its own part)
        if Self.forPhone { part("Keys") }
        let search = el("remote-key-ctrl+k")
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no Search Nexus key")
        search.tap()
        waitGot("k", "Search Nexus didn't press Ctrl K there")
        if Self.forPhone { shot("keys-\(mode)") }

        // typing goes there as it is typed (the keyboard goes away when the part changes)
        if Self.forPhone { part("Touchpad") }
        let type = el("remote-type")
        type.tap()
        type.typeText("hi")
        waitGot("t", "typing didn't reach the laptop")

        // a place in Nexus there
        part("Nexus")
        let planner = el("remote-go-planner")
        XCTAssertTrue(planner.waitForExistence(timeout: 5), "no Planner in the Nexus part")
        planner.tap()
        waitGot("go", "Planner didn't open there")
        shot("nexus-\(mode)")

        // the laptop's open windows: one brought to the front
        part("Windows")
        let w = el("remote-window-102")
        XCTAssertTrue(w.waitForExistence(timeout: 10), "the laptop's windows didn't come")
        shot("windows-\(mode)")
        w.tap()
        waitGot("fw", "the window wasn't brought up")
        app.terminate()
    }

    func testRemoteLight() { run(dark: false) }
    func testRemoteDark() { run(dark: true) }
}

final class LaptopRemotePhoneTests: LaptopRemoteTests {
    override class var forPhone: Bool { true }
}
