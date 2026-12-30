// covers: Sources/Kit/{PhoneBar,PhonePage,PagePart}.swift, Sources/Ideas/{IdeasView,BrainView,BrainLinked,SuggestionsSection}.swift, Sources/Mail/MailView.swift, Sources/Recordings/RecordingsView.swift, Sources/Study/{Courses,DeckView,DeckCards,AllPapersView,LibraryView}.swift, Sources/Clients/{ClientOverviewView,ClientAppSide,ClientParts}.swift, Sources/Screens/{SettingsView,DropView,FeaturesView,GuideView}.swift, Sources/Workshop/{WorkshopView,BuildLists}.swift, Sources/Books/BooksView.swift, Sources/Reports/ReportsView.swift
import XCTest

/// The iPhone pages that were mostly fine, brought to the rules of Dec 30 2026 (PhonePage): the name once and in the bar, Find an icon,
/// at most one row before the list, and parts that fold. A dark picture of each, "pages-…".
final class PagesAPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
    }

    private func start(_ arguments: [String]) { app.launchForTables(arguments + ["-NexusTestDark", "-NexusTestFresh", UUID().uuidString]) }

    private func go(_ place: String, until sign: XCUIElement) {
        XCTAssertTrue(app.goStraight(to: place, until: sign), "\(place) didn't open")
        sleep(1)
    }

    /// The bar says the page's name, once.
    private func named(_ name: String, id: String = "phone-head-words", file: StaticString = #filePath, line: UInt = #line) {
        let words = app.staticTexts[id].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the bar has no name", file: file, line: line)
        XCTAssertEqual(words.label, name, file: file, line: line)
        app.nameIsWhole(id, file: file, line: line)
        XCTAssertLessThan(words.frame.maxY, app.frame.height * 0.16, "the name isn't in the bar's row", file: file, line: line)
    }

    /// It starts in the top part of the screen.
    private func high(_ e: XCUIElement, _ part: CGFloat = 0.4, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), "the first row isn't there", file: file, line: line)
        XCTAssertLessThan(e.frame.minY, app.frame.height * part, "the first row starts at \(e.frame.minY)", file: file, line: line)
    }

    private func openBrain() {
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        go("ideas", until: tabs)
        tabs.buttons["Brain"].tap()
    }

    func testBrain() {
        start(["-NexusTestBrain"])
        openBrain()
        named("Roadmap")
        // (the newest comes first, whichever that is)
        let items = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'brain.item.'"))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 15), "nothing kept in Brain")
        high(items.allElementsBoundByIndex.filter { $0.frame.height > 0 }.min { $0.frame.minY < $1.frame.minY } ?? items.firstMatch)
        tableShot("pages-brain-dark")
        // a day folds, and stays so when he comes back
        XCTAssertTrue(app.turnFold("fold-today", open: false), "Today doesn't fold")
        XCTAssertTrue(app.el("brain.item.b1").waitForNonExistence(timeout: 5), "a shut fold still shows what is in it")
        tableShot("pages-brain-folded-dark")
        app.segmentedControls["ideas.tabs"].firstMatch.buttons["Asks"].tap()
        app.segmentedControls["ideas.tabs"].firstMatch.buttons["Brain"].tap()
        XCTAssertTrue(app.el("fold-today").waitForExistence(timeout: 10))
        XCTAssertEqual(app.el("fold-today").value as? String, "Closed", "the fold isn't remembered")
        // Find comes from its icon, and goes again
        app.buttons["brain-open-find"].firstMatch.tap()
        let field = app.textFields["brain.find"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find didn't come")
        field.typeText("entropy")
        XCTAssertTrue(app.el("brain.item.b2").waitForExistence(timeout: 10), "Find found nothing")
        tableShot("pages-brain-find-dark")
        app.buttons["brain.find.close"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Find didn't go")
    }

    func testSuggestionsAndAsks() {
        // (the asks and suggestions are part of the seeded ideas: without -NexusTestIdeas there are none)
        start(["-NexusTestIdeas", "-NexusTestRoadmap", "-NexusTestSuggest"])
        let tabs = app.segmentedControls["ideas.tabs"].firstMatch
        go("ideas", until: tabs)
        named("Roadmap")
        tableShot("pages-asks-dark")
        tabs.buttons["Suggestions"].tap()
        high(app.el("suggestion.sg1"))
        tableShot("pages-suggestions-dark")
    }

    func testMail() {
        start(["-NexusTestMail", "-nexus-mail-tab-2", "all"])
        let row = app.el("mail-row-t1")
        go("mail", until: row)
        named("Mail")
        tableShot("pages-mail-dark")
        row.tap()
        XCTAssertTrue(app.el("mail-subject").waitForExistence(timeout: 15), "the mail didn't open")
        XCTAssertLessThan(app.buttons["mail-archive"].firstMatch.frame.maxY, app.frame.height * 0.16, "Archive isn't in the bar")
        sleep(1)
        tableShot("pages-mail-reading-dark")
    }

    func testRecordings() {
        start(["-NexusTestRecordings"])
        go("recordings", until: app.staticTexts["phone-head-words"].firstMatch)
        named("Recordings")
        tableShot("pages-recordings-dark")
    }

    func testCourses() {
        start(["-NexusTestPaper1"])
        go("courses", until: app.buttons["course-calculus"].firstMatch)
        named("Courses beyond IB")
        high(app.buttons["course-calculus"].firstMatch)
        tableShot("pages-courses-dark")
        app.buttons["course-calculus"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Lectures and notes"].firstMatch.waitForExistence(timeout: 5) || app.staticTexts["Lectures and notes"].exists, "the row doesn't open")
        tableShot("pages-courses-open-dark")
    }

    func testClient() {
        start(["-NexusTestClients", "-NexusTestClientsApp"])
        app.openPlace("clients", "go-p-clients")
        named("Clients")
        tableShot("pages-clients-dark")
        app.buttons["client-name-northgate"].firstMatch.tap()
        named("Northgate", id: "client-overview")
        high(app.el("fold-requests"))
        tableShot("pages-client-dark")
        let new = app.buttons["client-ready-note"].firstMatch
        XCTAssertEqual(new.label, "1 changed, 1 fixed")
        XCTAssertTrue(app.buttons["client-press-pair-here"].firstMatch.isHittable, "no way to pair on the card")
        new.tap()
        XCTAssertTrue(app.staticTexts["Fixed"].firstMatch.waitForExistence(timeout: 5), "what was fixed didn't open")
        tableShot("pages-client-ready-open-dark")
        new.tap()
        XCTAssertTrue(app.staticTexts["Fixed"].firstMatch.waitForNonExistence(timeout: 5), "it didn't fold again")
        XCTAssertTrue(app.turnFold("fold-requests", open: false), "Requests doesn't fold")
        XCTAssertTrue(app.buttons["client-overview-person-asha"].firstMatch.isHittable, "the people aren't in view")
        tableShot("pages-client-folded-dark")
    }

    func testSettingsPage() {
        start(["-NexusTestSettings", "well"])
        go("settings", until: app.scrollViews["settings-parts"].firstMatch)
        named("Settings")
        tableShot("pages-settings-dark")
        let look = app.el("settings-section-look")
        XCTAssertTrue(app.scrollViews["settings-parts"].firstMatch.waitForExistence(timeout: 5))
        var swipes = 0
        while !(look.exists && look.isHittable) && swipes < 6 { app.swipeUp(velocity: .slow); swipes += 1 }
        look.tap()
        named("Look", id: "settings-title")
        high(app.el("settings-about-line"), 0.25)
        tableShot("pages-settings-look-dark")
    }

    func testDropAndWorkshop() {
        start(["-NexusTestDrop"])
        go("drop", until: app.el("drop-band"))
        named("Drop")
        tableShot("pages-drop-dark")
        start(["-NexusTestWorkshop"])
        go("workshop", until: app.el("workshop-front"))
        named("Workshop")
        tableShot("pages-workshop-dark")
    }

    func testShelvesAndGuide() {
        start(["-NexusTestBooks"])
        go("books", until: app.el("books-count"))
        named("Books")
        tableShot("pages-books-dark")
        go("guide", until: app.el("guide-tabs"))
        tableShot("pages-guide-dark")
    }
}
