// covers: @tasks, Sources/Common/TaskDetailView.swift, Sources/Screens/{TasksView,WorkstreamView}.swift, Sources/Shell/{SubjectPage,SubjectHome}.swift, Sources/Applications/SchoolPage.swift, Packages/NexusCore/Sources/NexusCore/{Model,TaskFile,TaskEditor,Planning}.swift
import XCTest
import UIKit

/// One task, several places (Dec 2026, the laptop's panel Also in; his "a task can have a northwestern and a viral doshi tag"):
/// the sample "Redox worksheet" (Chemistry HL) gets Physics HL from its panel's + menu, shows the Physics chip, and × takes it
/// off again. Screenshots "also-…" ("phone-also-…" on the iPhone, `TaskAlsoPhoneTests`) are printed in the UI check log.
class TaskAlsoTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func openTasks() {
        app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts["Tasks"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
        sleep(2)
    }

    func testAlsoInFromThePanel() {
        openTasks()
        let card = app.staticTexts["Redox worksheet"].firstMatch
        var swipes = 0
        while !(card.waitForExistence(timeout: 2) && card.isHittable) && swipes < 10 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(card.exists, "the Redox worksheet isn't on Tasks")
        card.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")
        let add = el("panel-also-add")
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Also in beside its place")
        add.tap()
        // the menu's own item (the sidebar has a Physics HL row too); its id, else the last button by that name (the menu is on top)
        var physics = el("also-physics-hl")
        if !physics.waitForExistence(timeout: 5) { physics = app.buttons.matching(identifier: "Physics HL").allElementsBoundByIndex.last ?? physics }
        XCTAssertTrue(physics.exists, "Also show in doesn't list Physics HL")
        physics.tap()
        let chip = el("panel-also-place")
        XCTAssertTrue(chip.waitForExistence(timeout: 8), "no Physics chip after picking it")
        XCTAssertTrue(chip.staticTexts["Physics HL"].exists, "the chip doesn't name Physics HL")
        sleep(1)
        shot("also-panel")
        // × takes it off again (the sample folder is shared by the tests on one simulator)
        chip.buttons["Not in Physics HL"].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: chip)
        waitForExpectations(timeout: 8)
    }
}

final class TaskAlsoPhoneTests: TaskAlsoTests {
    override class var forPhone: Bool { true }
}
