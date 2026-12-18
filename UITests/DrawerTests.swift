// covers: Sources/Shell/DrawerPanel.swift, Sources/Common/TaskRow.swift, Sources/Common/TaskDetailView.swift, Sources/Shortcuts/ShortcutRegistry.swift, Sources/LiveActivity/**
import XCTest
import UIKit

/// The iPad's drawer (Dec 15 2026, the laptop's edge drawer): on sample data with a timer running on "Redox worksheet"
/// (-NexusTestTime), the line on the left edge opens it on Now (the clock and Stop), Today ticks a task with Undo right there,
/// a tap on a task opens its panel in the drawer, Up next lists what's timed, and the close button puts it back to the line. iPad only; the "pad-drawer-…" screenshots are
/// printed into its log.
final class DrawerTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestTime"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testDrawer() {
        XCTAssertTrue(app.staticTexts["Redox worksheet"].firstMatch.waitForExistence(timeout: 20), "Today isn't up")
        let line = el("drawer-line")
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no drawer line on the left edge")
        XCTAssertLessThan(line.frame.minX, 30, "the line isn't on the left edge (\(line.frame))")
        line.tap()

        // Now: the running timer, big, with Stop (a timer runs, so the drawer opens on Now)
        XCTAssertTrue(el("drawer-tabs").waitForExistence(timeout: 5), "the drawer didn't slide out")
        XCTAssertTrue(el("drawer-clock").waitForExistence(timeout: 5), "Now has no clock for the running timer")
        XCTAssertTrue(el("drawer-stop").exists, "Now has no Stop")
        XCTAssertTrue(el("drawer-next").exists, "Now has no Up next")
        shot("pad-drawer-now")

        // Today: tick the first task, Undo right there, then it is back
        app.segmentedControls.buttons["Today"].tap()
        let tick = app.buttons.matching(identifier: "drawer-tick").firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5), "Today has no tasks to tick")
        let before = app.buttons.matching(identifier: "drawer-tick").count
        tick.tap()
        let undo = app.buttons.matching(identifier: "drawer-undo").firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo beside the ticked task")
        XCTAssertEqual(app.buttons.matching(identifier: "drawer-tick").count, before, "the ticked task left its place")
        shot("pad-drawer-today")
        undo.tap()
        XCTAssertFalse(app.buttons.matching(identifier: "drawer-undo").firstMatch.waitForExistence(timeout: 2), "Undo stays after undoing")

        // a tap on a task opens its full panel right in the drawer (Dec 19 2026), not a sheet over Nexus; Done brings the list back
        let first = app.buttons.matching(identifier: "drawer-tick").firstMatch
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 80, dy: 0)).tap()
        let ask = el("task-ask-claude")
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "the task's panel didn't open")
        XCTAssertLessThan(ask.frame.minX, 470, "the panel isn't in the drawer (\(ask.frame))")
        XCTAssertFalse(el("drawer-tabs").exists, "the list stays beside the panel")
        shot("pad-drawer-task")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(el("drawer-tabs").waitForExistence(timeout: 5), "Done doesn't bring the drawer's list back")

        // Up next
        app.segmentedControls.buttons["Up next"].tap()
        XCTAssertTrue(el("drawer-next").waitForExistence(timeout: 5), "no Up next tab")
        shot("pad-drawer-next")

        // close: back to the line
        el("drawer-close").tap()
        XCTAssertTrue(el("drawer-line").waitForExistence(timeout: 5), "closing doesn't leave the line")
        XCTAssertFalse(el("drawer-tabs").exists, "the drawer stays out after closing")
    }
}
