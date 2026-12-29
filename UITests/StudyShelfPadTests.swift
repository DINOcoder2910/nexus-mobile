// covers: Sources/Study/{StudyShelf,StudyToolHost}.swift, Sources/Study/StartStudy.swift, Sources/Shell/SidebarLayoutModel.swift, Sources/Study/StudyPage.swift, Sources/English/EnglishViews.swift, Sources/Study/EconPaper1.swift
import XCTest

/// A subject's Study page opens with its own tools by when you'd use them: Learn, Practise, Write and Exam, in that order, each
/// row going straight to its page (Spanish's Text types under Learn, one tap away; Economics' terms, diagrams and Paper 1 each
/// their own row). The screenshots ("pad-shelf-…") are for the ship it. Skips itself on the iPhone.
final class StudyShelfPadTests: XCTestCase {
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

    /// Taps a row, pressing again while the screen hasn't moved (a cold simulator can drop the first tap)
    func tap(_ id: String, _ why: String, until next: XCUIElement) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), why)
        e.tap()
        var n = 0
        while !next.waitForExistence(timeout: 4) && n < 2 && e.exists && e.isHittable { e.tap(); n += 1 }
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

    /// Scrolls the Study page until what has this id is in the tree and on screen: the launcher sits above the groups now, so
    /// Practise, Write and Exam start below the screen, where a List makes no rows (train 8 run 2). Drags held, from the lowest
    /// (or highest, going up) group header or launcher control on screen, never from `app`'s own points.
    func reveal(_ id: String, _ why: String, up: Bool = false) {
        if app.studyReach(id, timeout: 5) { return }
        let e = el(id)
        let marks: [String] = ["start-studying", "shelf-find", "shelf-all", "shelf-learn", "shelf-practise", "shelf-write", "shelf-exam"]
        for _ in 0..<8 {
            if e.exists && e.isHittable { break }
            var seen: [XCUIElement] = []
            for m in marks { let x = el(m); if x.exists && x.isHittable { seen.append(x) } }
            seen.sort { (p: XCUIElement, q: XCUIElement) -> Bool in p.frame.midY < q.frame.midY }
            guard let from = up ? seen.first : seen.last else { break }
            let start = from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let dy: CGFloat = up ? 260 : -260
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .default, thenHoldForDuration: 0.2)
            sleep(1)
        }
        XCTAssertTrue(e.exists, why)
    }

    /// The top of a subject's Study is a launcher (the laptop's Dec 9 Study): Start studying, the pinned tools, Find a tool and
    /// All tools; Start studying starts a focus timer on the subject and opens its block, most pressing step first.
    func testLauncherFindsAToolAndStartsABlock() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        XCTAssertTrue(el("start-studying").waitForExistence(timeout: 10), "no Start studying at the top of Study")
        XCTAssertTrue(el("pin-learn").exists, "the first tool of Learn is pinned when none is set")
        XCTAssertTrue(el("study-find-tool").exists, "no Find a tool")
        tap("start-studying", "no Start studying", until: el("block-lede"))
        XCTAssertTrue(el("block-lede").waitForExistence(timeout: 15), "the block didn't open")
        XCTAssertTrue(el("block-clock").waitForExistence(timeout: 10), "Start studying didn't start the timer")
        shot("pad-study-block")
        // back on the launcher: Find a tool (typed last, so the keyboard covers nothing still to tap)
        let bar = app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Studying' OR identifier BEGINSWITH 'Start studying'")).firstMatch
        let backButton = bar.exists ? bar.buttons.firstMatch : app.navigationBars.buttons.element(boundBy: 0)
        backButton.tap()
        XCTAssertTrue(el("shelf-learn").waitForExistence(timeout: 10), "back from the block isn't Study")
        // All tools folds the shelf away (open in the tests; folded is how it starts for him)
        el("shelf-all").tap()
        XCTAssertTrue(el("shelf-learn").waitForNonExistence(timeout: 5), "All tools didn't fold the shelf")
        shot("pad-study-launcher")
        el("study-find-tool").tap()
        let find = el("shelf-find")
        XCTAssertTrue(find.waitForExistence(timeout: 10), "Find a tool has no box")
        find.tap()
        find.typeText("diagr")
        XCTAssertTrue(el("found-econ-diagrams").waitForExistence(timeout: 5), "Find a tool didn't find Diagrams")
        shot("pad-study-launcher-find")
    }

    func testSpanishToolsByWhenYouUseThem() {
        launch(["-NexusSpanishDemo"])
        openStudy("study-page-spanish-ab")
        reveal("study-es-types", "Text types is under Learn")
        shot("pad-shelf-spanish")
        // the groups in order, along a line and then down the page (two stand side by side): checked while both are on screen
        var prev = "shelf-learn"
        for g in ["shelf-practise", "shelf-write", "shelf-exam"] {
            reveal(g, "no \(g)")
            let a = el(prev)
            if a.exists && a.isHittable {
                let f = a.frame, n = el(g).frame
                XCTAssertTrue(f.minY < n.minY - 1 || (abs(f.minY - n.minY) <= 1 && f.minX < n.minX), "\(prev) comes before \(g): \(f), \(n)")
            }
            prev = g
        }
        // every subject has the question bank (Dec 12 2026), Spanish too, under Practise
        reveal("study-shelf-bank", "no Question bank on Spanish's shelf", up: true)
        shot("pad-shelf-spanish-bank")
        reveal("study-es-types", "Text types is gone going back up", up: true)
        let types = app.navigationBars["Text types"].firstMatch
        tap("study-es-types", "no Text types", until: types)
        XCTAssertTrue(types.waitForExistence(timeout: 10), "Text types didn't open")
        shot("pad-shelf-spanish-types")
        // its name opens Spanish's other tools; one picked there takes its place, and back is still one step to Study
        let name = types.buttons["Text types"].firstMatch
        if name.exists && name.isHittable { name.tap() } else { types.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        // by its words: the rows of a bar title's menu don't carry their accessibilityIdentifier (Dec 22 2026)
        let writing = app.collectionViews.buttons["Writing"].firstMatch
        XCTAssertTrue(writing.waitForExistence(timeout: 10), "the tool's name doesn't open the other tools")
        shot("pad-tool-menu-spanish")
        writing.tap()
        XCTAssertTrue(types.waitForNonExistence(timeout: 10), "Writing didn't take Text types' place")
        shot("pad-tool-switched-spanish")
        app.navigationBars.buttons.matching(NSPredicate(format: "label == 'Back' OR label CONTAINS 'Study'")).firstMatch.tap()
        XCTAssertTrue(el("study-es-types").waitForExistence(timeout: 10), "back from a switched tool isn't Study")
    }

    func testEconomicsToolsByWhenYouUseThem() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        reveal("study-econ-terms", "Key terms under Learn")
        reveal("study-econ-diagrams", "Diagrams under Practise")
        reveal("study-shelf-bank", "no Question bank on Economics' shelf")
        shot("pad-shelf-econ")
        reveal("study-econ", "Paper 1 under Write")
        reveal("study-econ-diagrams", "Diagrams is gone going back up", up: true)
        let econ = app.navigationBars["Economics"].firstMatch
        tap("study-econ-diagrams", "no Diagrams", until: econ)
        XCTAssertTrue(econ.waitForExistence(timeout: 10), "Economics didn't open")
        XCTAssertTrue(app.buttons["Diagrams"].firstMatch.waitForExistence(timeout: 10), "no Diagrams tab")
        XCTAssertTrue(app.buttons["Diagrams"].firstMatch.isSelected, "opens on Diagrams")
        sleep(1)
        shot("pad-shelf-econ-diagrams")
    }

    /// In a class's exam week its Study opens with every tool out and says why (Roadmap i7bmhnia), and a pinned tool's own pages
    /// sit as rows under its pin (Roadmap in3ow3t6): the Chemistry lab pinned shows Molecules, VSEPR, Enthalpies, Acids and bases.
    /// `-NexusTestYourDay` puts Chemistry's paper 3 days away.
    func testExamWeekAndAPinnedToolsPages() {
        launch(["-NexusTestYourDay"])
        openStudy("study-page-chemistry-hl")
        XCTAssertTrue(el("shelf-examweek").waitForExistence(timeout: 10), "Chemistry's Study doesn't say it's its exam week")
        XCTAssertTrue((el("shelf-examweek").label).contains("Paper in 3 days"), "the exam week line: \(el("shelf-examweek").label)")
        shot("pad-study-exam-week")
        // the lab pinned (found by its name, held, Pin): its four pages under it
        el("study-find-tool").tap()
        let find = el("shelf-find")
        XCTAssertTrue(find.waitForExistence(timeout: 5), "Find a tool has no box")
        find.tap()
        find.typeText("lab")
        let lab = el("found-lab")
        XCTAssertTrue(lab.waitForExistence(timeout: 5), "Find a tool didn't find the Chemistry lab")
        lab.press(forDuration: 1.2)
        let pin = app.buttons["Pin to the top of Study"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 5), "no Pin on the held row")
        pin.tap()
        XCTAssertTrue(el("pin-lab").waitForExistence(timeout: 5), "the lab isn't pinned")
        for t in ["molecules", "vsepr", "enthalpies", "acidbase"] {
            XCTAssertTrue(el("pinsub-lab-\(t)").waitForExistence(timeout: 5), "no \(t) under the pinned lab")
        }
        if app.keyboards.firstMatch.exists { app.keyboards.buttons["Return"].firstMatch.tap() }
        sleep(1)
        shot("pad-study-pinned-lab-pages")
        // Fewer tools folds it for this paper and the line goes
        el("shelf-all").tap()
        XCTAssertTrue(el("shelf-examweek").waitForNonExistence(timeout: 5), "Fewer tools left the exam week line")
    }
}
