// covers: Sources/Common/DataTable/**, NC/{TableRules,TableViews,RoadmapTable}.swift, Sources/Ideas/IdeasView.swift, Sources/Study/LibraryView.swift, Sources/Recordings/RecordingsView.swift
import XCTest

/// The one table (Sources/Common/DataTable, Dec 26 2026) on the screens that use it, on the iPad: Roadmap by where each stands, another
/// view, a filter in its popover, a group, the table look, and a view saved, used and deleted. DataTablePhoneTests is its iPhone twin.
/// Screenshots "table-pad-…".
final class DataTableTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testRoadmap() {
        app.launchForTables(["-NexusTestIdeas", "-NexusTestRoadmap"])
        app.openPlace("ideas", "go-p-ideas")
        let needs = app.el("table-group-stands=needs")
        XCTAssertTrue(needs.waitForExistence(timeout: 15), "Roadmap doesn't open by where each stands")
        XCTAssertTrue(app.el("roadmap.ask.rq1").exists, "the ask waiting on him isn't under Needs you")
        shot("roadmap")
        // a heading closes and opens
        needs.tap()
        XCTAssertTrue(app.el("roadmap.ask.rq1").waitForNonExistence(timeout: 5), "a tap didn't close Needs you")
        needs.tap()
        XCTAssertTrue(app.el("roadmap.ask.rq1").waitForExistence(timeout: 5), "a tap didn't open it again")
        // the page is framed: its views, filter and look open from View
        app.openTableView()
        app.buttons["table-view-done"].firstMatch.tap()
        app.closePopover()
        XCTAssertTrue(app.el("roadmap.ask.rq7").exists || app.el("idea.rq7").waitForExistence(timeout: 5), "Done doesn't show what shipped")
        XCTAssertFalse(app.el("roadmap.ask.rq1").exists, "an open ask is under Done")
        shot("roadmap-done")
        // the table look: a column for each fact, and a tapped row beside it
        app.openTableView()
        app.buttons["table-view-stands"].firstMatch.tap()
        app.tableLook("Table")
        app.closePopover()
        let row = app.buttons["table-row-rq1"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "the table look has no row for the ask")
        XCTAssertTrue(app.el("table-head-next").exists, "no Next step column")
        shot("roadmap-table")
        row.tap()
        XCTAssertTrue(app.buttons["roadmap.state"].firstMatch.waitForExistence(timeout: 8), "a tapped row didn't open beside the table")
        shot("roadmap-table-picked")
        app.openTableView()
        app.tableLook("List")
        app.closePopover()
        XCTAssertTrue(app.el("roadmap.ask.rq1").waitForExistence(timeout: 8), "List didn't come back")
    }

    func testFilterGroupAndAViewOfHisOwn() {
        app.launchForTables(["-NexusTestLibrary"])
        app.openPlace("research library", "go-p-library")
        let article = app.buttons["lib-paper-smith2021rates"].firstMatch, book = app.buttons["lib-paper-atkins2018physical"].firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 15) && book.exists, "the library doesn't list both papers")
        shot("library")
        app.addTableCondition("tags", "table-option-IA", phone: false, before: { self.shot("filter") })
        XCTAssertTrue(book.waitForNonExistence(timeout: 5), "the filter kept the textbook")
        XCTAssertTrue(app.buttons["table-chip-0"].firstMatch.exists, "no chip says what is filtered")
        app.buttons["table-group"].firstMatch.tap()
        let add = app.buttons["table-group-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Group's popover didn't open")
        add.tap()
        app.pickInMenu("table-group-add-read")
        app.closePopover()
        XCTAssertTrue(app.el("table-group-read=to read").waitForExistence(timeout: 5), "it isn't grouped by how far he read")
        shot("grouped")
        // kept under a name, then deleted with it
        app.buttons["table-views-more"].firstMatch.tap()
        app.pickInMenu("table-view-new")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "nothing asks for the view's name")
        name.typeText("IA sources")
        app.alerts.buttons["Save"].firstMatch.tap()
        let tab = app.buttons["table-view-my-ia-sources"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "the new view has no tab")
        XCTAssertTrue(tab.isSelected, "he isn't on the view he saved")
        shot("saved-view")
        app.buttons["table-view-all"].firstMatch.tap()
        XCTAssertTrue(book.waitForExistence(timeout: 5), "All is still filtered after the filter became a view of its own")
        tab.tap()
        XCTAssertTrue(book.waitForNonExistence(timeout: 5), "the saved view doesn't filter")
        app.buttons["table-views-more"].firstMatch.tap()
        app.pickInMenu("table-view-delete")
        XCTAssertTrue(tab.waitForNonExistence(timeout: 10), "the deleted view kept its tab")
    }

    func testTableLookDark() {
        app.launchForTables(["-NexusTestLibrary", "-NexusTestDark"])
        app.openPlace("research library", "go-p-library")
        XCTAssertTrue(app.buttons["lib-paper-smith2021rates"].firstMatch.waitForExistence(timeout: 15), "the library doesn't list the paper")
        app.tableLook("Table")
        XCTAssertTrue(app.el("table-head-year").waitForExistence(timeout: 8), "no Year column")
        shot("library-table-dark")
        // its head sorts: oldest first
        app.el("table-head-year").tap()
        let up = app.buttons["Smallest first"].firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 5), "a column's head has no menu")
        up.tap()
        let book = app.buttons["table-row-atkins2018physical"].firstMatch, article = app.buttons["table-row-smith2021rates"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 5) && article.exists, "sorting lost a row")
        XCTAssertLessThan(book.frame.minY, article.frame.minY, "2018 isn't over 2021")
        article.tap()
        XCTAssertTrue(app.el("lib-cite-apa").waitForExistence(timeout: 8), "a row of the table didn't open the paper")
    }

    func testRecordings() {
        app.launchForTables(["-NexusTestRecordings"])
        app.openPlace("recordings", "go-p-recordings")
        // its views stand behind View (Dec 28's layout)
        XCTAssertTrue(app.buttons["table-open"].firstMatch.waitForExistence(timeout: 15), "Recordings has no View")
        shot("recordings")
        app.openTableView()
        let subject = app.buttons["table-view-subject"].firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 8), "Recordings has no By subject")
        subject.tap()
        sleep(1)
        XCTAssertTrue(subject.isSelected, "By subject wasn't picked")
        app.closePopover()
        shot("recordings-by-subject")
    }

    private func shot(_ name: String) { tableShot("table-pad-" + name) }
}

extension XCTestCase {
    func tableShot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

extension XCUIApplication {
    func el(_ id: String) -> XCUIElement { descendants(matching: .any)[id].firstMatch }

    func launchForTables(_ arguments: [String]) {
        launchArguments = arguments
        launch()
        let sample = buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    /// a place by Go anywhere: the same way in on both devices
    func openPlace(_ words: String, _ row: String) {
        openGoAnywhere()
        let field = textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Go anywhere didn't open")
        field.tap()
        field.typeText(words)
        let place = buttons[row].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "Go anywhere doesn't list \(row)")
        place.tap()
    }

    func pickInMenu(_ id: String) {
        let item = buttons[id].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the menu has no \(id)")
        item.tap()
    }

    /// a framed list's View: its popover, or the iPhone's sheet
    func openTableView() {
        buttons["table-open"].firstMatch.tap()
        // (any of the list's views: "done" is the Roadmap's, and the question bank has none by that name)
        let views = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-view-'")).firstMatch
        XCTAssertTrue(views.waitForExistence(timeout: 8), "View didn't open")
    }

    func tableLook(_ name: String) {
        let b = el("table-look").buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "no List | Table switch")
        // (in View's popover it stands under the groups)
        for _ in 0..<4 where !b.isHittable { buttons["table-add"].firstMatch.swipeUp(velocity: .slow) }
        b.tap()
    }

    /// taps beside it, over the page's own title
    func closePopover() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        _ = buttons["table-group-add"].firstMatch.waitForNonExistence(timeout: 5)
    }

    /// The filter (its popover on the iPad, the sheet on the iPhone): a condition on `column`, with `option` picked.
    func addTableCondition(_ column: String, _ option: String, phone: Bool, before: () -> Void = {}) {
        buttons[phone ? "table-tools" : "table-filter"].firstMatch.tap()
        let add = buttons["table-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "the filter didn't open")
        add.tap()
        pickInMenu("table-add-\(column)")
        // (the view may filter already: the new condition is the last)
        let values = buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-rule-v-'"))
        XCTAssertTrue(values.firstMatch.waitForExistence(timeout: 5), "the condition has nothing to choose with")
        sleep(1)
        let choose = values.element(boundBy: values.count - 1)
        choose.tap()
        let pick = el(option)
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "the menu has no \(option)")
        pick.tap()
        // (the menu stays open for a second choice: a tap beside it closes only the menu)
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        _ = pick.waitForNonExistence(timeout: 5)
        before()
        if phone { buttons["table-sheet-done"].firstMatch.tap() } else if add.exists { closePopover() }
        _ = add.waitForNonExistence(timeout: 5)
    }
}
