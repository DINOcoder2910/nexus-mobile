// covers: Sources/Learn/LearnWeb.swift, Sources/Shell/Sidebar.swift, Sources/Shell/SubjectPage.swift, Sources/Search/GoAnywhereSheet.swift, Packages/NexusCore/Sources/NexusCore/LivePage.swift, Resources/Tools/learn.html, Sources/Study/StudyShelf.swift
import XCTest

/// Learn on the iPad: Economics' Study has "Learn the course" first under Learn; it opens the laptop's Learn page (the course map),
/// Start here opens a lesson, Done is kept, the lesson's "Tutor and notes" asks the app's Claude beside it, and the bar's way back goes
/// to the map, then to Study. The screenshots ("pad-learn-…") are for the ship it. Skips itself on the iPhone (the page is the same there).
final class LearnPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// a button in the web page whose name holds the words
    func webButton(_ words: String) -> XCUIElement {
        app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
    }

    func webText(_ words: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
    }

    func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
    }

    func openStudy(_ pageId: String) {
        let study = el("sidebar-Study")
        XCTAssertTrue(study.waitForExistence(timeout: 20), "no Study row in the sidebar")
        study.tap()
        let page = el(pageId)
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 {
            if down < 2 { study.tap() } else { app.swipeUp() }
            down += 1
        }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no \(pageId)")
        page.tap()
        XCTAssertTrue(el("shelf-learn").waitForExistence(timeout: 15), "the Study page has no Learn group")
        sleep(1)
    }

    /// Study's Learn: pinned at the top ("pin-learn") or its own row lower down ("study-learn"). With the tab row (train 17) the page
    /// is 34 pt shorter and the lower row can sit past the List's lazy edge, so either one proves the crumb landed on Study.
    func studyLearn() -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'study-learn', 'pin-learn'}")).firstMatch
    }

    func testEconomicsCourseOnTheIPad() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        let row = el("study-learn")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Learn the course row")
        // the terms' row can be past the screen's edge, where a list has not made it yet
        let terms = el("study-econ-terms"), list = app.collectionViews.containing(.any, identifier: "study-learn").firstMatch
        for _ in 0..<4 where !terms.exists {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
        }
        XCTAssertTrue(terms.waitForExistence(timeout: 5), "no Key terms under Learn")
        XCTAssertLessThan(row.frame.minY, terms.frame.minY, "Learn the course is first under Learn")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the Learn page didn't open")

        // the course map: Start here (or Carry on) and the units
        var start = webButton("Start here")
        if !start.waitForExistence(timeout: 25) { start = webButton("Carry on") }
        XCTAssertTrue(start.waitForExistence(timeout: 10), "the course map has no Start here")
        XCTAssertTrue(webText("lessons done").exists, "the map says how many lessons are done")
        sleep(1)
        shot("pad-learn-map")

        // a lesson
        start.tap()
        let done = webButton("Mark this lesson done")
        let title = webText("The circular flow")
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the lesson didn't open")
        sleep(1)
        shot("pad-learn-lesson")

        // the tutor-and-notes panel: Claude opens beside the lesson with it
        let panel = webButton("Tutor and notes")
        if panel.waitForExistence(timeout: 5) {
            panel.tap()
            let ask = webButton("Ask Claude beside the lesson")
            XCTAssertTrue(ask.waitForExistence(timeout: 10), "the panel has no Ask Claude")
            sleep(1)
            shot("pad-learn-panel")
            ask.tap()
            if !el("claude-close").waitForExistence(timeout: 10) {
                // which step stopped: the page's ask (learn-host-claude), the open (learn-claude-presented), or the column showing it
                let host = el("learn-host")
                let got = host.exists ? host.label : "nothing from the page"
                shot("pad-learn-claude-missing")
                XCTFail("Claude didn't open beside the lesson: host got \(got); Claude asked \(el("learn-host-claude").exists); presented \(el("learn-claude-presented").exists)")
            } else {
                shot("pad-learn-claude")
                el("claude-close").tap()
            }
        }

        // Done at the foot of the lesson
        var n = 0
        while !done.isHittable && n < 12 { app.webViews.firstMatch.swipeUp(); n += 1 }
        if done.exists {
            done.tap()
            XCTAssertTrue(webButton("mark it not done").waitForExistence(timeout: 10), "Done wasn't kept")
        }

        // back to the map, then to Study
        n = 0
        let toMap = app.webViews.buttons.matching(NSPredicate(format: "label == 'Learn'")).firstMatch
        XCTAssertTrue(toMap.waitForExistence(timeout: 5), "the lesson's bar has no way back to the map")
        toMap.tap()
        let crumb = webButton("· Study")
        XCTAssertTrue(crumb.waitForExistence(timeout: 10), "the way back didn't open the map")
        while !crumb.isHittable && n < 16 { app.webViews.firstMatch.swipeDown(); n += 1 }
        crumb.tap()
        XCTAssertTrue(studyLearn().waitForExistence(timeout: 10), "the crumb didn't go back to Study")
    }

    /// Study › Learn › Workbench opens the laptop's Economics workbench in the same page; a case works there
    func testEconomicsWorkbenchOnTheIPad() {
        launch(["-NexusTestEcon"])
        openStudy("study-page-economics-hl")
        let row = el("study-bench")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Workbench row")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the workbench page didn't open")
        XCTAssertTrue(app.navigationBars["Economics workbench"].waitForExistence(timeout: 25), "the workbench's name isn't in the bar")
        let rateCut = webButton("An interest rate cut")
        if rateCut.waitForExistence(timeout: 5) { rateCut.tap(); sleep(1) }
        shot("pad-learn-workbench")
    }

    /// Dec 28 2026: Compact in the app is Compact on the Learn page
    func testCompactLearn() {
        launch(["-NexusTestEcon", "-NexusTestLayoutCompact"])
        openStudy("study-page-economics-hl")
        let row = el("study-learn")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Learn the course row")
        row.tap()
        let start = webButton("Start here")
        XCTAssertTrue(start.waitForExistence(timeout: 30), "the course map has no Start here")
        sleep(1)
        shot("pad-learn-map-compact")
        start.tap()
        XCTAssertTrue(app.webViews.buttons.matching(NSPredicate(format: "label == 'Learn'")).firstMatch.waitForExistence(timeout: 15), "the lesson didn't open")
        sleep(1)
        shot("pad-learn-lesson-compact")
    }

    /// Roadmap rv6-39: the physics and maths workbenches work inside the Learn web view too, not only economics'
    func bench(_ flag: String, _ pageId: String, _ title: String, _ name: String) {
        launch([flag])
        openStudy(pageId)
        let row = el("study-bench")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Workbench row on \(pageId)")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the workbench page didn't open")
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 25), "\(title) isn't in the bar")
        sleep(1)
        shot(name)
    }

    /// Dec 9 2026 ("like 7 buttons to navigate to all the lessons in Learn on iPad"): the course map is two taps away. The subject's
    /// name, then Learn among its parts; Learn on the subject's page; ⌘K "learn". The crumb from the sidebar's Learn goes to Study.
    func testLearnInTwoTaps() {
        launch(["-NexusTestEcon"])
        let sidebar = app.collectionViews["Sidebar"].exists ? app.collectionViews["Sidebar"] : app.collectionViews.firstMatch
        let name = sidebar.staticTexts["Economics HL"].firstMatch
        var n = 0
        while !(name.exists && name.isHittable) && n < 10 { sidebar.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(name.waitForExistence(timeout: 10) && name.isHittable, "can't reach Economics HL in the sidebar")
        name.tap()
        XCTAssertTrue(el("subject-back").waitForExistence(timeout: 10), "didn't step inside Economics HL")
        // 1. the sidebar: Learn among the subject's parts, with the question bank
        let learn = el("subject-learn-economics-hl")
        XCTAssertTrue(learn.waitForExistence(timeout: 15), "no Learn among Economics HL's parts")
        sleep(1)
        shot("pad-learn-sidebar-parts")
        learn.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the sidebar's Learn didn't open the course")
        XCTAssertTrue(webText("lessons done").waitForExistence(timeout: 25), "the sidebar's Learn didn't show the course map")
        sleep(1)
        shot("pad-learn-from-sidebar")
        // the crumb: the subject's Study
        n = 0
        let crumb = webButton("· Study")
        while !crumb.isHittable && n < 8 { app.webViews.firstMatch.swipeDown(); n += 1 }
        crumb.tap()
        XCTAssertTrue(studyLearn().waitForExistence(timeout: 15), "the crumb didn't go to the subject's Study")

        // 2. the subject's page: Learn in its ⋯, on any part
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 10), "no ⋯ on Economics HL's page")
        el("ws-menu").tap()
        let button = app.buttons["Learn"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no Learn on Economics HL's page")
        sleep(1)
        shot("pad-learn-page-button")
        button.tap()
        XCTAssertTrue(webText("lessons done").waitForExistence(timeout: 25), "the page's Learn didn't show the course map")
        n = 0
        while !crumb.isHittable && n < 8 { app.webViews.firstMatch.swipeDown(); n += 1 }
        crumb.tap()
        XCTAssertTrue(el("ws-menu").waitForExistence(timeout: 10), "the crumb didn't go back to the subject's page")

        // 3. ⌘K: "learn" lists each course
        let go = app.buttons["go-anywhere"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 8), "no Go anywhere button")
        go.tap()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText("econ learn")
        let item = app.buttons["go-t-economics-hl-learn"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "the box doesn't list Economics HL › Learn")
        sleep(1)
        shot("pad-learn-go-anywhere")
        item.tap()
        XCTAssertTrue(webText("lessons done").waitForExistence(timeout: 25), "the box's Learn didn't show the course map")
    }

    func testPhysicsWorkbenchOnTheIPad() { bench("-NexusTestPhysics", "study-page-physics-hl", "Physics workbench", "pad-learn-bench-physics") }

    func testMathsWorkbenchOnTheIPad() { bench("-NexusTestMaths", "study-page-math-aa-hl", "Maths workbench", "pad-learn-bench-maths") }
}
