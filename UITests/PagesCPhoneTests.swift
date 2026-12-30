// covers: Sources/Kit/{PhoneSections,PhoneFolds,PhonePage,PhoneBar}.swift, Sources/Screens/{HomeView,HomeNeedsYou,HomeComingUp,HomeSky,FilesView,ActionsView,SettingsView,SettingsHead}.swift, Sources/Inbox/InboxView.swift, Sources/Printer/PrinterScreen.swift, Sources/MyTools/MyToolsView.swift, Sources/Reports/ReportsView.swift, Sources/Mail/MailView.swift, Sources/Messages/MessagesView.swift, Sources/Study/StudyViews.swift, Sources/Shell/Sidebar.swift
import XCTest

/// The last iPhone pages of Dec 30 2026 that still had the old layout: the name once, in the bar; parts that fold and stay as he left
/// them; the list in the top part of the screen. A picture of each, "pages-c-…". One start for many pages: a start costs a Mac minute.
final class PagesCPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        // (one page's trouble leaves the others looked at)
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func start(_ more: [String] = [], dark: Bool = true) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + more)
    }

    private func go(_ place: String, until sign: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.goStraight(to: place, until: app.el(sign)), "\(place) didn't open", file: file, line: line)
        sleep(1)
    }

    /// The bar says the page's name, whole, and nothing under it says it again.
    private func named(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let words = app.staticTexts.matching(NSPredicate(format: "identifier == 'phone-head-words' AND label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the bar doesn't say \(name)", file: file, line: line)
        app.nameIsWhole("phone-head-words", file: file, line: line)
        XCTAssertLessThan(words.frame.maxY, app.frame.height * 0.16, "\(name) isn't in the bar's row", file: file, line: line)
        let low: CGFloat = app.frame.height * 0.35
        let same: [XCUIElement] = app.staticTexts.matching(NSPredicate(format: "label == %@ AND identifier != 'phone-head-words'", name)).allElementsBoundByIndex
        var again: [CGRect] = []
        for e in same {
            let f: CGRect = e.frame
            if f.width > 20, f.height > 8, f.minY > 0, f.maxY < low { again.append(f) }
        }
        XCTAssertTrue(again.isEmpty, "\(name) shows twice: \(again)", file: file, line: line)
    }

    private func high(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), "the first row isn't there", file: file, line: line)
        XCTAssertLessThan(e.frame.minY, app.frame.height * 0.4, "the first row starts at \(e.frame.minY)", file: file, line: line)
    }

    /// `id` folds, hides `row`, is still shut after another page, and is opened again (the next test finds the page as it was).
    private func folds(_ id: String, hides row: String? = nil, on place: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.turnFold(id, open: false), "\(id) doesn't fold on \(place)", file: file, line: line)
        if let row { XCTAssertTrue(app.el(row).waitForNonExistence(timeout: 5), "\(id) is shut and still shows \(row)", file: file, line: line) }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        go(place, until: id, file: file, line: line)
        XCTAssertEqual(app.el(id).value as? String, "Closed", "\(id) isn't remembered on \(place)", file: file, line: line)
        XCTAssertTrue(app.turnFold(id, open: true), "\(id) doesn't open again on \(place)", file: file, line: line)
    }

    private func shot(_ name: String) { tableShot("pages-c-" + name) }

    func testHomeAndTheLists() {
        start(["-NexusTestMyTools"])
        go("home", until: "home-sky")
        named("Home")
        shot("home-dark")
        app.slide(to: app.el("fold-coming"))
        shot("home-lower-dark")
        folds("fold-needs", on: "home")

        go("inbox", until: "inbox-list")
        named("Inbox")
        high(app.el("fold-tasks"))
        shot("inbox-dark")
        folds("fold-tasks", hides: "inbox-file", on: "inbox")

        go("files", until: "file-inbox.yaml")
        named("Files")
        high(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'file-'")).firstMatch)
        shot("files-dark")
        app.el("file-notebooks").tap()
        named("notebooks")
        shot("files-folder-dark")

        go("history", until: "actions-show")
        named("History")
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fold-'")).firstMatch
        high(day)
        XCTAssertLessThan(app.el("actions-show").frame.minY, day.frame.minY, "the kinds aren't over the days")
        shot("history-dark")
        folds(day.identifier, on: "history")
        app.el("history-about").tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'What you did on any device'")).firstMatch.waitForExistence(timeout: 5), "the (i) doesn't explain")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).tap()

        go("mytools", until: "mytools-ask")
        named("Your tools")
        high(app.el("fold-made"))
        shot("mytools-dark")
        folds("fold-ideas", hides: "mytools-idea-0", on: "mytools")

        go("reports", until: "report-new")
        named("Reports")
        high(app.el("report-new"))
        shot("reports-dark")
    }

    func testPrinterMailMessagesAndSettings() {
        start(["-NexusTestPrinter", "-NexusTestMail", "-NexusTestMessages", "-nexus-mail-tab-2", "all"])
        go("printer", until: "printer-job")
        named("3D printer")
        high(app.el("printer-camera-toggle"))
        shot("printer-dark")
        folds("printer-queue", on: "printer")

        go("mail", until: "mail-row-t1")
        named("Mail")
        high(app.el("mail-band"))
        shot("mail-dark")
        folds("mail-band", on: "mail")

        go("messages", until: "msg-setup-name")
        named("Messages")
        shot("messages-dark")

        go("settings", until: "settings-parts")
        named("Settings")
        high(app.el("settings-part-You and your day"))
        shot("settings-dark")
        let find = app.searchFields.firstMatch
        let part = "settings-part-Connected"
        XCTAssertTrue(app.turnFold(part, open: false), "Connected doesn't fold")
        XCTAssertTrue(app.el("settings-section-laptop").waitForNonExistence(timeout: 5), "a shut part still shows its rows")
        shot("settings-folded-dark")
        // a search finds what is in a shut part
        find.tap()
        find.typeText("smart home")
        XCTAssertTrue(app.buttons["settings-smarthome"].firstMatch.waitForExistence(timeout: 8), "the search doesn't reach into a shut part")
        let clear = app.buttons["Clear text"].firstMatch
        if clear.exists { clear.tap() }
        for name in ["Cancel", "Close", "close"] where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap(); break }
        folds(part, on: "settings")
    }

    func testStudyAndSubjectsInLight() {
        start(dark: false)
        for name in ["Study", "Subjects"] {
            let tab = app.tabBars.buttons[name].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no tab \(name)")
            tab.tap()
            sleep(1)
            named(name)
            high(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'fold-'")).firstMatch)
            shot(name.lowercased() + "-light")
        }
        go("home", until: "home-sky")
        // the name stays readable over the sky as it goes under the bar
        app.slide(to: app.el("fold-needs"))
        shot("home-lower-light")
        go("history", until: "actions-show")
        shot("history-light")
        go("inbox", until: "inbox-list")
        shot("inbox-light")
    }
}
