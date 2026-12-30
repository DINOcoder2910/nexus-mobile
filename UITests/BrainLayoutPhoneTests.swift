// covers: Sources/Ideas/{BrainView,BrainRows,BrainMap,BrainLinked}.swift, NC/{BrainLinks,BrainShelf}.swift
import XCTest

/// The Brain as redrawn on the iPhone (BrainLayoutTests' twin): what was kept is the page, the map and the list open from the bar as
/// pages, and a topic is a page. Screenshots "brain-phone-…".
final class BrainLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestBrain"] + more)
        app.openPlace("roadmap", "go-p-ideas")
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 15), "the Roadmap didn't open")
        tabs.buttons["Brain"].tap()
        XCTAssertTrue(app.el("brain.item.b1").waitForExistence(timeout: 15), "what was kept didn't show")
    }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    func testListTopicAndMap() {
        open(["-NexusTestDark"])
        sleep(1)
        tableShot("brain-phone-normal-dark")
        app.buttons["brain.more"].firstMatch.tap()
        let list = app.buttons["brain-open-list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5), "People and topics isn't in the menu")
        list.tap()
        let chem = app.el("brain.topic.Chemistry")
        XCTAssertTrue(chem.waitForExistence(timeout: 20), "no Chemistry in the list")
        tableShot("brain-phone-list-dark")
        chem.tap()
        XCTAssertTrue(app.staticTexts["Filed the redox class and made 6 cards"].firstMatch.waitForExistence(timeout: 10), "its page doesn't say what happened")
        sleep(1)
        tableShot("brain-phone-topic-dark")
        app.el("brain.item.b1").tap()
        XCTAssertTrue(app.staticTexts["brain.item.title"].firstMatch.waitForExistence(timeout: 10), "a kept thing on it didn't open")
        back()
        XCTAssertTrue(app.staticTexts["brain.page.title"].firstMatch.waitForExistence(timeout: 10), "Back didn't show the topic")
        back()
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "Back didn't show the list")
        back()
        let map = app.buttons["brain-open-map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10), "Back didn't show the Brain")
        map.tap()
        XCTAssertTrue(app.textFields["brain.map.find"].firstMatch.waitForExistence(timeout: 30), "the map didn't open")
        sleep(1)
        tableShot("brain-phone-map-dark")
    }

    func testLight() {
        open()
        sleep(1)
        tableShot("brain-phone-normal-light")
        app.buttons["brain-open-map"].firstMatch.tap()
        XCTAssertTrue(app.textFields["brain.map.find"].firstMatch.waitForExistence(timeout: 30), "the map didn't open")
        sleep(1)
        tableShot("brain-phone-map-light")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        sleep(1)
        tableShot("brain-phone-compact-dark")
    }
}
