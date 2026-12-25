// covers: Sources/Sync/DeviceLinkService.swift, Sources/Screens/LaptopSettings.swift, Sources/App.swift, Sources/Intents/LaptopIntents.swift, Widgets/LaptopControls.swift, NC/DeviceFile.swift
import XCTest
import UIKit

/// Settings › Laptop (the laptop's docs/sync.md "Between your devices"): `-NexusTestLaptop` puts a laptop named Duo in the folder as
/// sync would bring it (82%, charging, "Room 204 at 3:15" copied a minute ago; DeviceLinkService.seedForTest). Paste from laptop puts
/// its copy on this clipboard, Ring my laptop writes the ring, Send clipboard to laptop sends what is copied here (the copy the app
/// just made, so iOS doesn't ask). Nothing reaches a hub: sync is off. iPad here, the iPhone below; screenshots "laptop-…".
class LaptopLinkTests: XCTestCase {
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
        let full = "laptop-\(device)-" + name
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
        while !shown(e) && swipes < 16 { slideUp(); swipes += 1 }
    }

    /// The open section's own list up by a third. On the iPad `app.swipeUp` starts at the app's middle, between Settings' list of
    /// sections and the open one, and moved neither.
    func slideUp() {
        let lists = app.collectionViews.allElementsBoundByIndex
        guard !Self.forPhone, let list = lists.max(by: { $0.frame.midX < $1.frame.midX }) else { app.swipeUp(velocity: .slow); return }
        let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        from.press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)), withVelocity: .slow, thenHoldForDuration: 0.2)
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

    /// The note under the buttons says what the last one did.
    func waitNote(_ words: String, _ why: String, id: String = "laptop-note") {
        let note = el(id)
        let ok = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: note)], timeout: 15) == .completed
        XCTAssertTrue(ok, "\(why) (the note says: \(note.exists ? note.label : "nothing"))")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestLaptop"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 15) { sample.tap() }
        openSettings()
        app.openSettingsSection("laptop")

        reveal(el("laptop-ring"))
        XCTAssertTrue(el("laptop-ring").waitForExistence(timeout: 15), "Settings has no Laptop section")
        let name = app.staticTexts["Duo"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 15), "the Laptop section doesn't name Duo")
        let battery = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "82%, charging")).firstMatch
        XCTAssertTrue(battery.exists, "the Laptop section doesn't give Duo's battery")
        shot("settings-\(mode)")

        el("laptop-paste").tap()
        waitNote("Room 204 at 3:15", "Paste from laptop didn't take the laptop's copy")
        el("laptop-ring").tap()
        waitNote("Ringing Duo", "Ring my laptop didn't ring Duo")
        el("laptop-send").tap()
        waitNote("on its way to Duo", "Send clipboard to laptop didn't send")
        reveal(el("laptop-note"))
        shot("sent-\(mode)")

        // round 2: the board open on the laptop to continue here, and its ask for a photo answered
        XCTAssertTrue(el("laptop-continue").exists, "no Continue for the board open on the laptop")
        XCTAssertTrue(el("laptop-continue").label.contains("Redox"), "Continue doesn't name the board: \(el("laptop-continue").label)")
        let photo = el("laptop-photo")
        XCTAssertTrue(photo.exists, "no Take a photo for the laptop's ask")
        shot("continue-photo-\(mode)")
        photo.tap()
        waitNote("on its way to “Redox”", "the photo wasn't sent for the laptop's board")
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("laptop-photo"))], timeout: 10) == .completed, "the ask still shows once answered")
        // round 3: the remote
        let next = el("laptop-remote-next")
        reveal(next)
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no Laptop remote")
        next.tap()
        // the remote says what it did under its own keys: the Laptop section's note is scrolled away (and not built) by now.
        // The keys were only just revealed, so their note sits below the screen, where a List builds no row (train 12 run 9):
        // bring it up
        sleep(1)
        var lift = 0
        while !shown(el("laptop-remote-note")) && lift < 4 { slideUp(); lift += 1 }
        waitNote("Sent to Duo", "the remote's Next wasn't sent", id: "laptop-remote-note")
        shot("remote-\(mode)")
        app.terminate()
    }

    func testLaptopLight() { run(dark: false) }
    func testLaptopDark() { run(dark: true) }
}

final class LaptopLinkPhoneTests: LaptopLinkTests {
    override class var forPhone: Bool { true }
}
