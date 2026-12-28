// covers: Sources/Ideas/{IdeasView,RoadmapRow,RoadmapPicked,RoadmapSide,RoadmapStatus,IdeasModel}.swift, Sources/Common/DataTable/**, Sources/Kit/Panes.swift, NC/{Roadmap,RoadmapSays,RoadmapTable,PanesPlan}.swift
import XCTest

/// The Roadmap as redrawn on the iPhone (RoadmapLayoutTests' twin): the list, an ask as a page, and where his asks stand as a sheet.
/// Screenshots "roadmap-phone-…".
final class RoadmapLayoutPhoneTests: XCTestCase {
    let app = XCUIApplication()
    private let question = "roadmap.ask.m1"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestIdeas", "-NexusTestRoadmap", "-NexusTestRoadmapMany"] + more)
        app.openPlace("roadmap", "go-p-ideas")
        XCTAssertTrue(app.el(question).waitForExistence(timeout: 15), "the asks didn't show")
    }
    private func pick() {
        app.el(question).tap()
        XCTAssertTrue(app.buttons["roadmap.state"].firstMatch.waitForExistence(timeout: 8), "a tap didn't open its page")
        sleep(1)
    }

    func testListPageAndStands() {
        open(["-NexusTestDark"])
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        for name in ["Asks", "Suggestions", "Brain", "Map"] { XCTAssertTrue(tabs.buttons[name].isHittable, "no \(name) tab") }
        tableShot("roadmap-phone-normal-dark")
        // where his asks stand: the line, as a sheet; a question in it opens its page
        app.el("roadmap.line").tap()
        XCTAssertTrue(app.el("roadmap.side").waitForExistence(timeout: 8), "the line didn't open where his asks stand")
        sleep(1)
        tableShot("roadmap-phone-stands")
        app.buttons["roadmap.side.wait"].firstMatch.tap()
        XCTAssertTrue(app.el("roadmap.waits").waitForExistence(timeout: 8), "a question in the sheet didn't open its page")
        sleep(1)
        tableShot("roadmap-phone-picked-dark")
        writeWords("One for each class", in: "roadmap.answer", app)
        app.buttons["roadmap.answer.send"].firstMatch.tap()
        XCTAssertTrue(app.el("roadmap.answered").waitForExistence(timeout: 8), "the page went, or the answer isn't on it")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.el("roadmap.ask.m2").waitForExistence(timeout: 8), "Back didn't show the list")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        tableShot("roadmap-phone-compact-dark")
    }

    func testPickedLight() {
        open()
        pick()
        tableShot("roadmap-phone-picked-light")
    }
}
