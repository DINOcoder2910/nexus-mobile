// covers: Sources/Printer/*.swift, NC/Printer.swift, NC/Launcher.swift, Sources/Screens/PhoneLauncher.swift, Sources/Search/GoAnywhereSheet.swift
import XCTest
import UIKit

/// 3D printer on the iPad and iPhone (Dec 13 2026): the laptop's last report of a print running (how far, when it's done, the
/// AMS, the printer's own message), the Print archive the laptop filed from the printer's card, a timelapse played as its pictures,
/// and the camera's setup (address and access code; there is no printer in the simulator, so the camera itself isn't reached).
/// Dec 28: the printer has a page of its own again, and Smart home only its part (SmartHomeTests opens it from there). `-NexusTestPrinter` writes the files. Screenshots are "printer-…" (iPad) and "phone-printer-…" (iPhone) in the ui-check log.
class PrinterPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestPrinter", "-NexusTestSlowToast"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-printer-" : "printer-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 8) { tab.tap(); usleep(400_000); tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
    }

    /// drags the printer's page: points from its navigation bar,
    /// which stays on screen and is turned with it (never `app.coordinate`, docs/ci-lessons.md)
    func dragList(up: Bool) {
        let bar = app.navigationBars["3D printer"].firstMatch
        let low = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 1)).withOffset(CGVector(dx: 0, dy: 420))
        let high = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 1)).withOffset(CGVector(dx: 0, dy: 120))
        if up { low.press(forDuration: 0.05, thenDragTo: high) } else { high.press(forDuration: 0.05, thenDragTo: low) }
    }

    func testThePrinterLiveTheArchiveAndATimelapse() {
        go("printer", "go-p-printer")
        let job = el("printer-job")
        XCTAssertTrue(job.waitForExistence(timeout: 10), "the printer page")
        XCTAssertEqual(job.label, "Desk hook", "what it prints, from the laptop's report")
        XCTAssertTrue(app.navigationBars["3D printer"].waitForExistence(timeout: 5), "the printer has its own page")
        XCTAssertTrue(el("printer-hms").exists, "the printer's own message")
        shot("live")
        // the Print archive sits below the live card (a lazy grid: on the iPhone it is only in the tree once scrolled to)
        let name = el("printer-arch-name")
        for _ in 0..<9 where !(name.exists && name.isHittable) {
            dragList(up: true)
        }
        XCTAssertTrue(name.waitForExistence(timeout: 8), "the Print archive")
        // a timelapse plays here, as its pictures (the second print, Desk hook, has its file here)
        let play = app.buttons.matching(identifier: "printer-arch-play").element(boundBy: 1)
        XCTAssertTrue(play.waitForExistence(timeout: 5), "a timelapse to play")
        for _ in 0..<4 where !play.isHittable {
            dragList(up: true)
        }
        play.tap()
        XCTAssertTrue(el("printer-timelapse-frame").waitForExistence(timeout: 10), "the timelapse plays")
        XCTAssertTrue(app.staticTexts["16 pictures"].firstMatch.exists, "every picture of it")
        shot("timelapse")
        app.buttons["Done"].firstMatch.tap()
        // the camera: its address and access code, once on this device
        let watch = el("printer-camera-toggle")
        // (it is above the page's edge now, and `isHittable` said yes there: the tap opened the Drawer. Its place is read instead)
        for _ in 0..<8 where !(watch.exists && watch.frame.minY > app.navigationBars["3D printer"].firstMatch.frame.maxY + 60) {
            app.slidePage("3D printer", up: false)
        }
        app.bringIntoPage(watch, "3D printer", "the page doesn't come back to Watch live")
        watch.tap()
        XCTAssertTrue(el("printer-ip").waitForExistence(timeout: 5), "the camera asks for the printer's address")
        shot("camera-setup")
        app.buttons["Cancel"].firstMatch.tap()
    }

    /// watching for problems: off until he turns it on; then what the laptop spotted shows here
    func testWatchForProblemsIsOffUntilTurnedOn() {
        go("printer", "go-p-printer")
        XCTAssertTrue(el("printer-job").waitForExistence(timeout: 10), "the printer page")
        let toggle = app.switches["printer-spot"].firstMatch
        for _ in 0..<5 where !toggle.isHittable {
            dragList(up: true)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "no Watch my prints for problems")
        XCTAssertEqual(toggle.value as? String, "0", "watching starts off")
        XCTAssertFalse(el("printer-problem").exists, "nothing spotted is shown while it is off")
        // the switch itself sits at the row's right end (a wide row on the iPad): press there, once the page has stopped moving,
        // and again if a slow simulator lost the tap
        XCTAssertTrue(toggle.isHittable, "the switch isn't on screen")
        usleep(600_000)
        let knob = toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -30, dy: 0))
        for _ in 0..<3 where (toggle.value as? String) != "1" {
            knob.tap()
            let deadline = Date().addingTimeInterval(10)
            while (toggle.value as? String) != "1" && Date() < deadline { usleep(300_000) }
        }
        XCTAssertEqual(toggle.value as? String, "1", "the switch didn't turn on")
        XCTAssertTrue(el("printer-problem").waitForExistence(timeout: 15), "what the laptop spotted")
        XCTAssertTrue(el("printer-problem").label.contains("Print not moving"), "the stalled print: " + el("printer-problem").label)
        shot("spot")
        knob.tap()
    }

    /// the print queue on the printer's page: one ticked and put back with Undo, one moved up
    func testThePrintQueue() {
        go("printer", "go-p-printer")
        XCTAssertTrue(el("printer-job").waitForExistence(timeout: 10), "the printer page")
        let last = el("printer-q-more-q3")
        for _ in 0..<8 where !(last.exists && last.isHittable) { dragList(up: true) }
        XCTAssertTrue(last.waitForExistence(timeout: 10), "the queued prints")
        shot("queue")
        let first = el("printer-q-q1"), second = el("printer-q-q2"), third = el("printer-q-q3")
        // ticked, and put back
        app.buttons["printer-q-tick-q3"].firstMatch.tap()
        XCTAssertTrue(el("printer-q-printed").waitForExistence(timeout: 15), "1 printed")
        XCTAssertFalse(third.exists, "it no longer waits")
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "ticked, with Undo")
        undo.tap()
        XCTAssertTrue(third.waitForExistence(timeout: 15), "it waits again")
        // Earlier
        XCTAssertLessThan(first.frame.minY, second.frame.minY, "in their order")
        app.buttons["printer-q-more-q2"].firstMatch.tap()
        let earlier = app.buttons["Earlier"].firstMatch
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), "Earlier in its menu")
        earlier.tap()
        let deadline = Date().addingTimeInterval(15)
        while second.frame.minY > first.frame.minY && Date() < deadline { usleep(300_000) }
        XCTAssertLessThan(second.frame.minY, first.frame.minY, "it moved up")
        shot("queue-moved")
    }
}

class PrinterPhoneTests: PrinterPadTests {
    override class var forPhone: Bool { true }
}
