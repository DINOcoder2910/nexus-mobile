// covers: Sources/Learn/LearnWeb.swift, Packages/NexusCore/Sources/NexusCore/LivePage.swift, Resources/Tools/learn.html, Sources/Study/StudyShelf.swift
import XCTest

/// Learn on the iPad: Economics' Study has "Learn the course" first under Learn; it opens the laptop's Learn page (the course map),
/// Start here opens a lesson, Done is kept, the lesson's "Tutor and notes" asks the app's Claude beside it, and the crumb goes back
/// to Study. The screenshots ("pad-learn-…") are for the ship it. Skips itself on the iPhone (the page is the same there).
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
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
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

    func testEconomicsCourseOnTheIPad() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        let row = el("study-learn")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Learn the course row")
        XCTAssertLessThan(row.frame.minY, el("study-econ-terms").frame.minY, "Learn the course is first under Learn")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the Learn page didn't open")

        // the course map: Start here (or Continue) and the units
        var start = webButton("Start here")
        if !start.waitForExistence(timeout: 25) { start = webButton("Continue") }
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

        // back to Study from the crumb
        n = 0
        let crumb = webButton("· Study")
        while !crumb.isHittable && n < 16 { app.webViews.firstMatch.swipeDown(); n += 1 }
        crumb.tap()
        XCTAssertTrue(el("study-learn").waitForExistence(timeout: 10), "the crumb didn't go back to Study")
    }

    /// Study › Learn › Workbench opens the laptop's Economics workbench in the same page; a case works there
    func testEconomicsWorkbenchOnTheIPad() {
        launch(["-NexusTestEcon"])
        openStudy("study-page-economics-hl")
        let row = el("study-bench")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Workbench row")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the workbench page didn't open")
        XCTAssertTrue(webText("Economics workbench").waitForExistence(timeout: 25), "the workbench didn't show")
        let rateCut = webButton("An interest rate cut")
        if rateCut.waitForExistence(timeout: 5) { rateCut.tap(); sleep(1) }
        shot("pad-learn-workbench")
    }

    /// Roadmap rv6-39: the physics and maths workbenches work inside the Learn web view too, not only economics'
    func bench(_ flag: String, _ pageId: String, _ title: String, _ name: String) {
        launch([flag])
        openStudy(pageId)
        let row = el("study-bench")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Workbench row on \(pageId)")
        row.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the workbench page didn't open")
        XCTAssertTrue(webText(title).waitForExistence(timeout: 25), "\(title) didn't show")
        sleep(1)
        shot(name)
    }

    func testPhysicsWorkbenchOnTheIPad() { bench("-NexusTestPhysics", "study-page-physics-hl", "Physics workbench", "pad-learn-bench-physics") }

    func testMathsWorkbenchOnTheIPad() { bench("-NexusTestMaths", "study-page-math-aa-hl", "Maths workbench", "pad-learn-bench-maths") }
}
