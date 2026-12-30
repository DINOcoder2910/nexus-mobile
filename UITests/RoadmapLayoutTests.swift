// covers: Sources/Ideas/{IdeasView,RoadmapRow,RoadmapPicked,RoadmapSide,RoadmapStatus,IdeasModel}.swift, Sources/Common/DataTable/**, Sources/Kit/Panes.swift, NC/{Roadmap,RoadmapSays,RoadmapTable,PanesPlan}.swift
import XCTest

/// The Roadmap as redrawn on the iPad (Dec 28 2026): the list, what he picked beside it, where his asks stand with nothing picked, and
/// View. On a full made-up list (-NexusTestRoadmapMany). RoadmapLayoutPhoneTests is its iPhone twin. Screenshots "roadmap-pad-…".
final class RoadmapLayoutTests: XCTestCase {
    let app = XCUIApplication()
    private let question = "roadmap.ask.m1"

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestIdeas", "-NexusTestRoadmap", "-NexusTestRoadmapMany"] + more)
        let row = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Roadmap in the sidebar")
        row.tap()
        XCTAssertTrue(app.el(question).waitForExistence(timeout: 15), "the asks didn't show")
    }
    private func pick() {
        app.el(question).tap()
        XCTAssertTrue(app.buttons["roadmap.state"].firstMatch.waitForExistence(timeout: 8), "a tap didn't pick it")
    }

    func testPickAnswerAndClose() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("roadmap.side").waitForExistence(timeout: 8), "nothing says where his asks stand")
        XCTAssertTrue(app.el("roadmap.side").label.hasPrefix("Needs you 4, Being built 4, Next ship 3, Nobody on it 8"), "the counts: \(app.el("roadmap.side").label)")
        tableShot("roadmap-pad-normal-dark")
        pick()
        XCTAssertTrue(app.el("roadmap.waits").exists, "the question isn't beside the list")
        tableShot("roadmap-pad-normal-dark-picked")
        // half an answer stays while he looks at another
        writeWords("One for each class", in: "roadmap.answer", app)
        app.el("roadmap.ask.m2").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'roadmap.waits' AND label CONTAINS 'Which lights'")).firstMatch.waitForExistence(timeout: 8), "the other ask didn't show")
        XCTAssertFalse(app.buttons["roadmap.answer.send"].firstMatch.isEnabled, "the other ask has the first one's answer")
        app.el(question).tap()
        let send = app.buttons["roadmap.answer.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 8) && send.isEnabled, "the half-typed answer is gone")
        send.tap()
        XCTAssertTrue(app.staticTexts["Answered: Play music when a study timer starts"].firstMatch.waitForExistence(timeout: 8), "nothing says it was answered")
        XCTAssertTrue(app.el("roadmap.answered").waitForExistence(timeout: 8), "answered, it isn't picked any more")
        XCTAssertTrue(app.buttons["table-group-stands=needs"].firstMatch.label.hasSuffix("3"), "it still needs him")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("roadmap.side").waitForExistence(timeout: 8), "Close didn't bring back where his asks stand")
    }

    func testFromTheSide() {
        open()
        app.buttons["roadmap.side.wait"].firstMatch.tap()
        XCTAssertTrue(app.el("roadmap.waits").waitForExistence(timeout: 8), "a question at the side didn't open its ask")
        tableShot("roadmap-pad-normal-light-picked")
        app.buttons["detail-close"].firstMatch.tap()
        let group = app.buttons["roadmap.side.asked"].firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 8))
        XCTAssertFalse(app.el("roadmap.ask.m12").exists, "Nobody on it starts open")
        group.tap()
        XCTAssertTrue(app.el("roadmap.ask.m12").waitForExistence(timeout: 8), "a tap on a group didn't open it")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        pick()
        tableShot("roadmap-pad-compact-dark-picked")
    }

    func testTurnedItKeepsThePick() {
        open(["-NexusTestDark"])
        pick()
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.buttons["roadmap.state"].firstMatch.waitForExistence(timeout: 8), "turning the iPad lost what he picked")
        tableShot("roadmap-pad-portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el(question).waitForExistence(timeout: 8))
    }

    func testViewAndFind() {
        open(["-NexusTestDark"])
        app.openTableView()
        tableShot("roadmap-pad-view")
        app.buttons["table-view-mine"].firstMatch.tap()
        app.closePopover()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'table-open' AND label CONTAINS 'Added by you'")).firstMatch.waitForExistence(timeout: 5), "View doesn't say which one is on")
        app.openTableView()
        app.buttons["table-view-stands"].firstMatch.tap()
        app.closePopover()
        let find = app.searchFields["Find an ask"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "no Find an ask")
        find.tap()
        find.typeText("alarm")
        XCTAssertTrue(app.el(question).waitForNonExistence(timeout: 8), "Find left the others")
        XCTAssertTrue(app.el("roadmap.ask.m2").exists, "Find lost the one with the word")
    }
}
