// covers: Sources/Ideas/{BrainView,BrainRows,BrainMap,BrainLinked}.swift, Sources/Kit/Panes.swift, NC/{BrainLinks,BrainShelf,PanesPlan,BrainBand}.swift
import XCTest

/// The Brain as redrawn on the iPad (Dec 28 2026): what was kept at the left, the live map or the list at the right, a topic's page in
/// the left half. On the made-up Brain of -NexusTestBrain. BrainLayoutPhoneTests is its iPhone twin. Screenshots "brain-pad-…".
final class BrainLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestBrain"] + more)
        let row = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Roadmap in the sidebar")
        row.tap()
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        if tabs.waitForExistence(timeout: 10) { tabs.buttons["Brain"].tap() } else {
            app.buttons["ideas.tabs"].firstMatch.tap()
            app.buttons["Brain"].firstMatch.tap()
        }
        XCTAssertTrue(app.el("brain.item.b1").waitForExistence(timeout: 15), "what was kept didn't show")
    }

    /// the map once it is drawn: it comes after the list
    private var map: XCUIElement { app.el("brain.map") }
    private func waitForMap() { XCTAssertTrue(map.waitForExistence(timeout: 40), "the map didn't come beside the list") }
    private func mapSays(_ words: String) -> Bool {
        let there = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", words), object: map)
        return XCTWaiter().wait(for: [there], timeout: 10) == .completed
    }
    private func half(_ name: String) { app.segmentedControls["brain.side"].firstMatch.buttons[name].tap() }

    func testListMapAndATopic() {
        open(["-NexusTestDark"])
        waitForMap()
        let list = app.el("brain.home").frame, night = map.frame
        XCTAssertLessThanOrEqual(list.maxX, night.minX + 2, "the map lies over the list")
        // (the list goes on under the sidebar: what shows of it starts where its own bar does)
        let shows = list.maxX - max(list.minX, app.segmentedControls["brain.show"].firstMatch.frame.minX)
        XCTAssertGreaterThan(night.width, shows, "the map isn't the bigger half")
        sleep(1)
        tableShot("brain-pad-normal-dark")
        // the list: a topic in it turns the left half, and the map stands on it
        half("List")
        let bed = app.el("brain.topic.Bed alarm")
        XCTAssertTrue(bed.waitForExistence(timeout: 20), "no Bed alarm in the list")
        tableShot("brain-pad-as-a-list")
        bed.tap()
        XCTAssertTrue(app.staticTexts["brain.page.title"].firstMatch.waitForExistence(timeout: 8), "the topic's page didn't open in the left half")
        XCTAssertEqual(app.staticTexts["brain.page.title"].firstMatch.label, "Bed alarm")
        XCTAssertTrue(app.el("brain.item.b3").waitForExistence(timeout: 5), "what is kept about it isn't there")
        half("Map")
        waitForMap()
        XCTAssertTrue(mapSays(", at Bed alarm"), "the map doesn't stand on the topic: \(map.value ?? "")")
        sleep(1)
        tableShot("brain-pad-topic-dark")
        app.buttons["brain.back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["brain.back"].firstMatch.waitForNonExistence(timeout: 5), "Everything didn't go back")
        XCTAssertTrue(app.el("brain.item.b1").isHittable, "the list isn't back")
        XCTAssertFalse((map.value as? String ?? "").contains(", at "), "the map still stands on it")
    }

    func testNotSortedAndFullScreen() {
        open()
        waitForMap()
        sleep(1)
        tableShot("brain-pad-normal-light")
        app.segmentedControls["brain.show"].firstMatch.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.el("brain.item.b1").waitForNonExistence(timeout: 5), "a sorted note is among the not sorted")
        XCTAssertTrue(app.el("brain.item.b4").exists, "one with no topic isn't there")
        app.segmentedControls["brain.show"].firstMatch.buttons["Everything"].tap()
        app.buttons["brain.map.full"].firstMatch.tap()
        XCTAssertTrue(app.textFields["brain.map.find"].firstMatch.waitForExistence(timeout: 15), "full screen didn't open the whole map")
        sleep(1)
        tableShot("brain-pad-full-light")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("brain.keep").waitForExistence(timeout: 10), "Back didn't show the Brain")
    }

    func testCompactTopicFromARow() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        waitForMap()
        sleep(1)
        tableShot("brain-pad-compact-dark")
        app.el("brain.find").tap()
        app.typeText("chem")
        let chem = app.el("brain.topic.Chemistry")
        XCTAssertTrue(chem.waitForExistence(timeout: 8), "find doesn't offer Chemistry")
        chem.tap()
        XCTAssertTrue(app.staticTexts["Filed the redox class and made 6 cards"].firstMatch.waitForExistence(timeout: 8), "its page doesn't say what happened")
        tableShot("brain-pad-compact-topic-dark")
    }

    /// upright, beside the sidebar, the list has the page and the map its button
    func testUpright() {
        open(["-NexusTestDark"])
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        let button = app.buttons["brain-open-map"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8) || map.exists, "neither the map nor its button")
        tableShot("brain-pad-portrait-dark")
        guard button.exists else { return }
        button.tap()
        XCTAssertTrue(app.textFields["brain.map.find"].firstMatch.waitForExistence(timeout: 30), "the button didn't open the map")
    }
}
