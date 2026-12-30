// covers: Sources/Screens/{ProjectPage,ProjectBand,ProjectLogStream,ProjectPart,WorkstreamView}.swift, Sources/Shell/{SubjectPage,ClassHome,ClassBand,ClassSide,ClassNotesPart,SubjectHome,Sidebar}.swift, Sources/Study/{StudyPage,StudyViews,StudyUnitsList}.swift, Sources/Kit/{PagePart,PhonePage}.swift
import XCTest

/// A project's and a class's page on the iPhone as redrawn (Dec 30 2026, "so crowded and nothing is collapsible"): the name in the bar,
/// one row of tabs, one line that opens, and parts that fold and stay as he left them. Screenshots "project-class-phone-…".
final class ProjectClassPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) { sleep(1); tableShot("project-class-phone-" + name) }
    private var high: CGFloat { app.windows.firstMatch.frame.height }

    private func open(_ link: String, _ sign: String, dark: Bool = true, _ more: [String] = []) {
        app.launchForTables(["-NexusTestFresh", UUID().uuidString, "-NexusTestProject"] + (dark ? ["-NexusTestDark"] : []) + more)
        XCTAssertTrue(app.goStraight(to: link, until: app.el(sign)), "\(link) didn't open")
        sleep(1)
    }

    func testAProject() {
        open("nexus://project/nexus", "line-stage")
        XCTAssertTrue(app.navigationBars.staticTexts["Nexus"].firstMatch.exists, "the bar doesn't have the name")
        app.nameIsWhole("phone-head-words")
        let stage = app.el("line-stage")
        XCTAssertEqual(stage.value as? String, "Closed", "the stage line starts open")
        XCTAssertTrue(stage.label.hasPrefix("Building"), "the line doesn't say the stage: \(stage.label)")
        let days = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'fold-log-'"))
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 10), "the log has no days")
        XCTAssertLessThan(app.el("log-filter").frame.minY, high * 0.4, "the log starts too low")
        XCTAssertLessThan(days.firstMatch.frame.minY, high * 0.5, "the log's first day starts too low")
        XCTAssertEqual(days.element(boundBy: 0).value as? String, "Open", "the newest day is shut")
        XCTAssertEqual(days.element(boundBy: 1).value as? String, "Closed", "an older day starts open")
        shot("project-dark")

        // the box is a line until it is pressed
        XCTAssertFalse(app.el("project-log-send").exists, "the whole box stands on the page")
        app.el("project-log-open").tap()
        XCTAssertTrue(app.el("project-log-send").waitForExistence(timeout: 5), "the line didn't open the box")
        shot("project-box-dark")
        app.el("project-log-close").tap()
        XCTAssertTrue(app.el("project-log-open").waitForExistence(timeout: 5), "Close left the box open")

        XCTAssertTrue(app.unfold("line-stage"), "the stage line didn't open")
        XCTAssertTrue(app.el("project-step-testing").exists && app.el("project-brief-open").exists, "no stages or brief under the line")
        shot("project-stages-dark")
        XCTAssertTrue(app.turnFold("line-stage", open: false), "the stage line didn't shut")

        // a fold stays as it was left
        let first = days.element(boundBy: 0).identifier
        XCTAssertTrue(app.turnFold(first, open: false), "the day didn't fold")
        shot("project-folded-dark")
        app.buttons["Files"].firstMatch.tap()
        sleep(1)
        app.buttons["Overview"].firstMatch.tap()
        XCTAssertTrue(app.el(first).waitForExistence(timeout: 8))
        XCTAssertEqual(app.el(first).value as? String, "Closed", "the day didn't stay folded")
        app.unfold(first)
        app.swipeUp(velocity: .slow)
        shot("project-scrolled-dark")

        // the brief is in ⋯ too
        app.el("ws-menu").tap()
        let brief = app.el("project-menu-brief")
        XCTAssertTrue(brief.waitForExistence(timeout: 5), "no Brief in ⋯")
        brief.tap()
        XCTAssertTrue(app.el("detail-close").waitForExistence(timeout: 8), "the brief didn't open")
    }

    func testAClass() {
        open("subject?class=chemistry-hl", "line-units")
        XCTAssertTrue(app.navigationBars.staticTexts["Chemistry HL"].firstMatch.exists, "the bar doesn't have the name")
        app.nameIsWhole("phone-head-words")
        let next = app.el("fold-next")
        XCTAssertLessThan(next.frame.minY, high * 0.4, "Next up starts too low")
        XCTAssertEqual(next.value as? String, "Open", "Next up starts shut")
        shot("class-dark")
        XCTAssertTrue(app.turnFold("fold-next", open: false), "Next up didn't fold")
        XCTAssertTrue(app.turnFold("fold-coming", open: false), "Coming up didn't fold")
        shot("class-folded-dark")
        app.buttons["Files"].firstMatch.tap()
        sleep(1)
        app.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.el("fold-next").waitForExistence(timeout: 8))
        XCTAssertEqual(app.el("fold-next").value as? String, "Closed", "Next up didn't stay folded")
        XCTAssertTrue(app.unfold("fold-latest"), "Pages and files didn't open")
        shot("class-pages-dark")
        app.swipeUp(velocity: .slow)
        shot("class-scrolled-dark")
    }

    func testTheListsAndStudy() {
        open("subject?class=chemistry-hl", "line-units")
        app.buttons.matching(NSPredicate(format: "label == 'Study'")).allElementsBoundByIndex.first { $0.frame.minY < high * 0.5 }?.tap()
        XCTAssertTrue(app.el("study-list").waitForExistence(timeout: 10), "the class's Study didn't open")
        shot("study-dark")
        app.tabBars.buttons["Study"].firstMatch.tap()
        XCTAssertTrue(app.el("fold-study-chemistry-hl").waitForExistence(timeout: 10), "Study's subjects don't fold")
        shot("study-front-dark")
        let subjects = app.tabBars.buttons["Subjects"].firstMatch
        subjects.tap()
        usleep(500_000)
        if !app.el("fold-group-notebooks").exists { subjects.tap() }
        let group = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'fold-group-'")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 10), "Subjects has no groups that fold")
        shot("subjects-dark")
        XCTAssertTrue(app.turnFold(group.identifier, open: false), "a group didn't fold")
        shot("subjects-folded-dark")
    }

    func testLight() {
        open("nexus://project/nexus", "line-stage", dark: false)
        shot("project-light")
        app.terminate()
        open("subject?class=chemistry-hl", "line-units", dark: false, ["-NexusTestLayoutCompact"])
        shot("class-compact-light")
    }
}
