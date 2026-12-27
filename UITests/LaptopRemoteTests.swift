// covers: Sources/Sync/LaptopRemote.swift, Sources/Sync/HeadMouse.swift, Sources/Screens/LaptopSettings.swift, NC/PadRemote.swift, NC/HeadPointer.swift, NC/DeviceFile.swift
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
        while !shown(e) && swipes < 16 { app.slideOpenList(); swipes += 1 }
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

    /// the app started with these arguments, and its Remote open and live
    func openRemote(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestLaptop"] + args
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
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        openRemote(dark ? ["-NexusTestDark"] : [])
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
        // the page fits over the keyboard: the parts are still under the top bar's foot, where they can be tapped
        shot("typing-\(mode)")
        let parts = app.segmentedControls.firstMatch
        XCTAssertGreaterThan(parts.frame.minY, el("remote-done").frame.maxY - 4, "the parts slid under the top bar while typing")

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

    /// a switch, by its right end (the element is the whole row), until it says what it should
    func flip(_ id: String, on: Bool) {
        let s = app.switches[id].firstMatch
        XCTAssertTrue(s.waitForExistence(timeout: 5), "no \(id)")
        let want = on ? "1" : "0"
        var n = 0
        while (s.value as? String) != want && n < 3 {
            s.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            sleep(1)
            n += 1
        }
        XCTAssertEqual(s.value as? String, want, "\(id) didn't turn \(on ? "on" : "off")")
    }

    func waitNote(_ words: String, _ why: String) {
        let note = app.staticTexts["remote-head-note"].firstMatch
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: note)], timeout: 15) == .completed
        XCTAssertTrue(ok, "\(why) (it says: \(note.exists ? note.label : "nothing"))")
    }

    /// how many of the last lines the laptop got were clicks
    func clicks() -> Int { el("remote-got").label.components(separatedBy: " ").filter { $0 == "c" }.count }

    func waitClicks(over n: Int, _ why: String) {
        let end = Date().addingTimeInterval(12)
        while clicks() <= n && Date() < end { usleep(300_000) }
        XCTAssertGreaterThan(clicks(), n, why)
    }

    /// Move with AirPods, with pretend AirPods whose head turns right and back over and over (HeadMouse.swift FakeHead)
    func testMoveWithAirPods() {
        openRemote(["-NexusTestAirpods", "move"])
        let pointer = el("remote-pointer")
        XCTAssertTrue(pointer.waitForExistence(timeout: 5), "no pointer line")
        XCTAssertEqual(pointer.label, "Pointer at 0, 0", "the pointer moved before the switch was on")
        flip("remote-head-switch", on: true)
        waitNote("Working", "the AirPods aren't read")
        let moved = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label != %@", "Pointer at 0, 0"), evaluatedWith: pointer)], timeout: 10) == .completed
        XCTAssertTrue(moved, "turning the head didn't move the pointer")
        // (off at first: no click has come by itself)
        flip("remote-head-dwell", on: false)
        XCTAssertEqual(clicks(), 0, "it clicked by itself")
        shot("airpods")
        app.buttons["remote-head-click"].firstMatch.tap()
        waitClicks(over: 0, "Click didn't click there")
        let before = clicks()
        flip("remote-head-dwell", on: true)
        waitClicks(over: before, "staying still didn't click")
        flip("remote-head-dwell", on: false)
        app.buttons["remote-head-recentre"].firstMatch.tap()
        // off: the pointer stays, through more than a whole turn there and back
        flip("remote-head-switch", on: false)
        XCTAssertTrue(el("remote-pad").waitForExistence(timeout: 5), "the touchpad didn't come back")
        let rest = pointer.label
        sleep(6)
        XCTAssertEqual(pointer.label, rest, "the pointer still moves with the switch off")
        app.terminate()
    }

    func testAirPodsThatCantBeRead() {
        for (mode, words) in [("none", "No AirPods connected"), ("old", "aren't sending any movement"), ("refused", "isn't allowed")] {
            openRemote(["-NexusTestAirpods", mode])
            flip("remote-head-switch", on: true)
            waitNote(words, "\(mode): not said")
            if mode == "refused" { XCTAssertTrue(app.buttons["Open Settings"].firstMatch.exists, "no way to Settings") }
            shot("airpods-\(mode)")
            app.terminate()
        }
    }

    func testRemoteLight() { run(dark: false) }
    func testRemoteDark() { run(dark: true) }
}

final class LaptopRemotePhoneTests: LaptopRemoteTests {
    override class var forPhone: Bool { true }
}
