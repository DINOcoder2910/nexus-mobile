// covers: Sources/Ideas/BrainLinked.swift, Sources/Ideas/BrainMap.swift, Sources/Ideas/BrainView.swift, Sources/Common/TestHooks+Brain.swift, NC/BrainLinks.swift
import XCTest
import UIKit

/// The linked Brain (nexus ties.rs): Brain › Linked with the hubs, a hub's page with its small map and rows, a link taken away and
/// given back, the map with its find and card, and the Linked rows on a task. On `-NexusTestBrainLinks` (TestHooks+Brain: Geography
/// HL). Screenshots "brainlinks-…", light and dark.
class BrainLinksTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = (phone ? "phone-" : "") + "brainlinks-" + base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func launch(dark: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestBrainLinks"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func link(_ s: String) {
        app.open(URL(string: "nexus://" + s)!)
        let open = springboard.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2) { open.tap() }
    }

    func openLinked() {
        link("screen/ideas")
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 15), "Ideas isn't up")
        tabs.buttons["Brain"].tap()
        let show = app.segmentedControls["brain.show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 10), "no Kept | Read later | Linked switch")
        show.buttons["Linked"].tap()
        XCTAssertTrue(el("brain.map.row").waitForExistence(timeout: 30), "no Map row: the graph didn't come")
    }

    func reach(_ e: XCUIElement, _ what: String) {
        _ = e.waitForExistence(timeout: 5)
        for _ in 0..<7 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, what)
    }

    func chip(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "linked-item", words)).firstMatch
    }

    func testHubAndLinks() {
        launch()
        openLinked()
        let hub = el("brain.hub.Geography HL")
        reach(hub, "no Geography HL among the subjects")
        shot("hubs-light")
        hub.tap()
        XCTAssertTrue(el("brain.hub.title").waitForExistence(timeout: 15), "the hub's page didn't open")
        XCTAssertTrue(el("link-map").waitForExistence(timeout: 15), "no small map on it")
        shot("hub-light")
        let essay = chip("Climate essay plan")
        reach(essay, "the essay isn't among what is linked to its subject")
        essay.press(forDuration: 1.2)
        let take = app.buttons["Take this link away"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 5), "a held link has no Take this link away")
        shot("hold-light")
        take.tap()
        let undo = app.buttons["linked-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after taking a link away")
        XCTAssertTrue(essay.waitForNonExistence(timeout: 10), "the link is still there")
        undo.tap()
        XCTAssertTrue(chip("Climate essay plan").waitForExistence(timeout: 15), "Undo didn't bring the link back")
    }

    func testMap() {
        launch()
        openLinked()
        map(mode: "light")
        // Open on a hub's card is its page, and Back is the map again
        el("brain.map.open").tap()
        XCTAssertTrue(el("brain.hub.title").waitForExistence(timeout: 15), "Open didn't open the unit's page")
        XCTAssertEqual(el("brain.hub.title").label, "1.1 Population")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(el("brain.map").waitForExistence(timeout: 10), "Back didn't come back to the map")
    }

    /// the map opened from its row, pinched, and a unit found on it
    func map(mode: String) {
        el("brain.map.row").tap()
        let map = el("brain.map")
        XCTAssertTrue(map.waitForExistence(timeout: 15), "the map didn't open")
        sleep(1)
        shot("map-\(mode)")
        let before = map.value as? String ?? ""
        XCTAssertTrue(before.contains("things, zoom"), "the map doesn't say what it shows: \(before)")
        map.pinch(withScale: 2, velocity: 2)
        XCTAssertNotEqual(map.value as? String ?? "", before, "a pinch didn't zoom")
        let find = app.textFields["brain.map.find"].firstMatch
        find.tap()
        find.typeText("1.1 pop")
        let found = app.buttons["brain.map.found"].firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 5), "find found nothing")
        found.tap()
        XCTAssertTrue(el("brain.map.card.title").waitForExistence(timeout: 5), "no card for what was found")
        sleep(1)
        shot("map-card-\(mode)")
    }

    func testTaskLinks() {
        launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        link("task/geo-revise")
        let exam = chip("Geography paper 1 exam")
        XCTAssertTrue(exam.waitForExistence(timeout: 20), "the revision task isn't linked to its exam")
        XCTAssertTrue(slideTask(to: exam, in: app), "the task's links can't be reached")
        shot("task-light")
        // it opens the exam's hub page, the task closing first
        exam.tap()
        XCTAssertTrue(el("brain.hub.title").waitForExistence(timeout: 15), "the exam's page didn't open")
    }

    func testDark() {
        launch(dark: true)
        openLinked()
        shot("hubs-dark")
        map(mode: "dark")
        el("brain.map.open").tap()
        XCTAssertTrue(el("brain.hub.title").waitForExistence(timeout: 15), "Open didn't open the unit's page")
        sleep(1)
        shot("hub-dark")
        link("task/geo-revise")
        let exam = chip("Geography paper 1 exam")
        XCTAssertTrue(exam.waitForExistence(timeout: 45), "no Linked rows on the task")
        XCTAssertTrue(slideTask(to: exam, in: app), "the task's links can't be reached")
        shot("task-dark")
    }
}

final class BrainLinksPhoneTests: BrainLinksTests {
    override class var forPhone: Bool { true }
}
