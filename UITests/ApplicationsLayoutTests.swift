// covers: Sources/Applications/{ApplicationsView,SeasonView,SeasonDayDetail,SchoolsList,SchoolSide,EssaysTab,EssayLine,WriteOrder,ResearchView,UniRecord}.swift, Sources/Kit/Panes.swift, NC/{Season,SeasonFit,SchoolGroups,PanesPlan}.swift
import XCTest

/// Applications as redrawn on the iPad (Dec 28 2026): the season as one line, the schools by what they wait for, the picked one or a
/// picked day beside them, the essays with the write order, and Research. On a full season of invented schools (`-NexusTestSeason`).
/// ApplicationsLayoutPhoneTests is its iPhone twin. Screenshots "apps-pad-…".
final class ApplicationsLayoutTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    override func tearDown() { XCUIDevice.shared.orientation = .landscapeLeft }

    private func open(_ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestSeason"] + more)
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "the sidebar has no Applications")
        row.tap()
        XCTAssertTrue(app.el("apps-season").waitForExistence(timeout: 15), "the season isn't over the schools")
        sleep(1)
    }

    func testPickASchoolAndTickWork() {
        open(["-NexusTestDark"])
        XCTAssertTrue(app.el("apps-group-send").exists, "nothing says what is to send")
        XCTAssertTrue(app.el("apps-row-brindle").label.contains("left") || app.el("apps-row-brindle").label.contains("tick off"), "the row doesn't say what is left: \(app.el("apps-row-brindle").label)")
        XCTAssertFalse(app.el("detail").exists, "something is picked already")
        tableShot("apps-pad-normal-dark")
        app.pickSchool("brindle")
        XCTAssertTrue(app.el("side-left").waitForExistence(timeout: 8), "nothing says what is left")
        XCTAssertTrue(app.el("side-stands").label.hasPrefix("Due"), "it doesn't say when it is due: \(app.el("side-stands").label)")
        XCTAssertTrue(app.buttons["school-applied"].firstMatch.exists, "no Mark as applied")
        XCTAssertTrue(app.buttons["side-notes"].firstMatch.exists, "no Notes")
        tableShot("apps-pad-normal-dark-picked")
        // its last part ticked there goes to what is done
        let part = app.buttons["Part 4"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 5), "what it asks for isn't there")
        part.tap()
        let done = NSPredicate(format: "value == 'done'")
        expectation(for: done, evaluatedWith: part)
        waitForExpectations(timeout: 10)
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("detail").waitForNonExistence(timeout: 8), "Close left it")
    }

    func testTheSeasonPicks() {
        open()
        XCTAssertTrue(app.el("season-reply").exists, "1 May isn't on the line")
        app.el("apps-school-brindle").tap()
        XCTAssertTrue(app.el("side-stands").waitForExistence(timeout: 8), "a school on the line isn't picked")
        XCTAssertEqual(app.el("detail-title").label, "Brindle")
        tableShot("apps-pad-normal-light-picked")
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'season-day-'")).element(boundBy: 1)
        XCTAssertTrue(day.exists, "the deadlines aren't on the line")
        day.tap()
        XCTAssertTrue(app.el("season-gate").waitForExistence(timeout: 8), "a day doesn't show its work")
        tableShot("apps-pad-day")
    }

    func testEssaysAndResearch() {
        open(["-NexusTestDark"])
        app.appsTab("Essays")
        XCTAssertTrue(app.el("apps-board").waitForExistence(timeout: 8), "no essay board")
        XCTAssertTrue(app.el("apps-order").waitForExistence(timeout: 8), "no write order beside it")
        XCTAssertTrue(app.buttons["apps-order-first"].firstMatch.exists, "nothing says what to write next")
        XCTAssertTrue(app.buttons["apps-accept"].firstMatch.exists, "no Accept")
        tableShot("apps-pad-essays-dark")
        app.appsTab("Research")
        XCTAssertTrue(app.el("research-view").waitForExistence(timeout: 15), "Research has no View")
        XCTAssertFalse(app.el("apps-season").exists, "the season stands over Research")
        sleep(4)
        tableShot("apps-pad-research-dark")
    }

    func testFindASchool() {
        open()
        let find = app.searchFields["Find a school"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 8), "no Find a school")
        find.tap()
        find.typeText("hollin")
        XCTAssertTrue(app.el("apps-row-brindle").waitForNonExistence(timeout: 8), "Find left the others")
        XCTAssertTrue(app.el("apps-row-hollin").exists, "Find lost the one with the word")
    }

    func testCompact() {
        open(["-NexusTestDark", "-NexusTestLayoutCompact"])
        app.pickSchool("brindle")
        sleep(1)
        tableShot("apps-pad-compact-dark-picked")
    }

    /// upright there is no room for two columns: the picked one comes over the list, and the tabs are one menu or fewer words
    func testNarrow() {
        open(["-NexusTestDark"])
        app.pickSchool("brindle")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.el("side-stands").waitForExistence(timeout: 8), "turning the iPad lost the school")
        tableShot("apps-pad-portrait-dark-picked")
        app.buttons["detail-close"].firstMatch.tap()
        XCTAssertTrue(app.el("apps-row-brindle").waitForExistence(timeout: 8))
        tableShot("apps-pad-portrait-dark")
    }

    func testLight() {
        open()
        tableShot("apps-pad-normal-light")
        app.appsTab("Essays")
        XCTAssertTrue(app.el("apps-board").waitForExistence(timeout: 8))
        tableShot("apps-pad-essays-light")
    }
}

extension XCUIApplication {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Applications' tab, by its name: pressed in the bar, or in the one menu where the three don't fit
    func appsTab(_ name: String) {
        let tabs = el("apps-tab")
        XCTAssertTrue(tabs.waitForExistence(timeout: 10), "Applications has no tabs")
        let button = tabs.buttons[name].firstMatch
        if button.exists { button.tap(); return }
        tabs.tap()
        let row = buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the menu has no \(name)")
        row.tap()
    }

    /// drags the schools' list until the row is in reach, down and then back up
    func reachSchool(_ id: String) -> XCUIElement {
        let row = el("apps-row-\(id)"), x = isPad ? 0.45 : 0.5
        func drag(_ from: Double, _ to: Double) {
            coordinate(withNormalizedOffset: CGVector(dx: x, dy: from)).press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)))
            sleep(1)
        }
        func inReach() -> Bool { row.exists && row.isHittable && row.frame.midY < frame.height * 0.86 && row.frame.minY > frame.height * 0.14 }
        _ = row.waitForExistence(timeout: 5)
        for _ in 0..<6 where !inReach() { drag(0.78, 0.5) }
        for _ in 0..<8 where !inReach() { drag(0.5, 0.78) }
        return row
    }

    /// a school in Applications › Schools: beside the list, or its page on the iPhone
    func pickSchool(_ id: String) {
        let row = reachSchool(id)
        XCTAssertTrue(row.exists, "Schools has no \(id)")
        row.tap()
        XCTAssertTrue(el("side-stands").waitForExistence(timeout: 10), "\(id) wasn't picked")
    }

    /// ... and its whole page
    func openSchoolPage(_ id: String) {
        pickSchool(id)
        // (the iPhone's page is still sliding in)
        sleep(1)
        buttons["side-open"].firstMatch.tap()
        XCTAssertTrue(el("school-hero").waitForExistence(timeout: 10), "\(id)'s page didn't open")
    }
}
