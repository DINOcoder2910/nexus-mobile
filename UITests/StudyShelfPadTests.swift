// covers: Sources/Study/StudyShelf.swift, Sources/Study/StartStudy.swift, Sources/Shell/SidebarLayoutModel.swift, Sources/Study/StudyPage.swift, Sources/English/EnglishViews.swift, Sources/Study/EconPaper1.swift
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

    /// The top of a subject's Study is a launcher (the laptop's Dec 9 Study): Start studying, the pinned tools, Find a tool and
    /// All tools; Start studying starts a focus timer on the subject and opens its block, most pressing step first.
    func testLauncherFindsAToolAndStartsABlock() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        XCTAssertTrue(el("start-studying").waitForExistence(timeout: 10), "no Start studying at the top of Study")
        XCTAssertTrue(el("pin-learn").exists, "the first tool of Learn is pinned when none is set")
        let find = el("shelf-find")
        XCTAssertTrue(find.exists, "no Find a tool")
        find.tap()
        find.typeText("diagr")
        XCTAssertTrue(el("found-econ-diagrams").waitForExistence(timeout: 5), "Find a tool didn't find Diagrams")
        shot("pad-study-launcher-find")
        // All tools folds the shelf away (open in the tests; folded is how it starts for him)
        find.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        if app.keyboards.count > 0 { app.swipeDown() }
        el("shelf-all").tap()
        XCTAssertTrue(el("shelf-learn").waitForNonExistence(timeout: 5), "All tools didn't fold the shelf")
        shot("pad-study-launcher")
        tap("start-studying", "no Start studying", until: el("block-lede"))
        XCTAssertTrue(el("block-lede").waitForExistence(timeout: 15), "the block didn't open")
        XCTAssertTrue(el("block-clock").waitForExistence(timeout: 10), "Start studying didn't start the timer")
        shot("pad-study-block")
    }

    func testSpanishToolsByWhenYouUseThem() {
        launch(["-NexusSpanishDemo"])
        openStudy("study-page-spanish-ab")
        for g in ["shelf-practise", "shelf-write", "shelf-exam"] { XCTAssertTrue(el(g).exists, "no \(g)") }
        XCTAssertLessThan(el("shelf-learn").frame.minY, el("shelf-practise").frame.minY, "Learn comes before Practise")
        XCTAssertLessThan(el("shelf-practise").frame.minY, el("shelf-write").frame.minY, "Practise comes before Write")
        XCTAssertTrue(el("study-es-types").exists, "Text types is under Learn")
        shot("pad-shelf-spanish")
        let types = app.navigationBars["Text types"].firstMatch
        tap("study-es-types", "no Text types", until: types)
        XCTAssertTrue(types.waitForExistence(timeout: 10), "Text types didn't open")
        shot("pad-shelf-spanish-types")
    }

    func testEconomicsToolsByWhenYouUseThem() {
        launch(["-NexusTestEcon", "-NexusClaudeDemo"])
        openStudy("study-page-economics-hl")
        XCTAssertTrue(el("study-econ-terms").exists, "Key terms under Learn")
        XCTAssertTrue(el("study-econ-diagrams").exists && el("study-econ").exists, "Diagrams under Practise, Paper 1 under Write")
        shot("pad-shelf-econ")
        let econ = app.navigationBars["Economics"].firstMatch
        tap("study-econ-diagrams", "no Diagrams", until: econ)
        XCTAssertTrue(econ.waitForExistence(timeout: 10), "Economics didn't open")
        XCTAssertTrue(app.buttons["Diagrams"].firstMatch.waitForExistence(timeout: 10), "no Diagrams tab")
        XCTAssertTrue(app.buttons["Diagrams"].firstMatch.isSelected, "opens on Diagrams")
        sleep(1)
        shot("pad-shelf-econ-diagrams")
    }
}
