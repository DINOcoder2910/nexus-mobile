// covers: Sources/English/**, NC/{English,EnglishTable}.swift, NC/EnglishPaper1.swift, Sources/Study/{StudyPage,StudyLibrary,StudyViews}.swift, Sources/Claude/BackendClaude.swift
import XCTest

/// English on the iPhone with the demo (-NexusEnglishDemo: an English workstream in the sample data with quotes, feedback, a focus and a
/// marked essay): the Study page's English link and the Quotes deck in Memorise, the quote bank found by words, the map and a square
/// opening its quotes, Skills with next steps and a focus picked, and a marked essay read. The screenshots ("phone-english-…") are printed
/// in the ui-check log. The twin of EnglishPadTests; skips itself on the iPad.
final class EnglishPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func text(_ contains: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", contains)).firstMatch }
    func any(_ contains: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", contains)).firstMatch }
    func tab(_ name: String) {
        let b = app.segmentedControls.buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), "no \(name) tab")
        b.tap()
        sleep(1)
    }
    /// A list row below the fold: swipe up until it is made, a bounded number of times.
    func reveal(_ e: XCUIElement) {
        if app.studyShow(e) { return }
        var swipes = 0
        while !e.waitForExistence(timeout: 2) && swipes < 8 { app.swipeUp(); swipes += 1 }
    }

    func openStudyPage() {
        app.launchArguments = ["-NexusEnglishDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        // the iPhone's Study is under More
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        let study = el("sidebar-Study")
        var tries = 0
        while !study.waitForExistence(timeout: 2) && tries < 8 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(study.waitForExistence(timeout: 10), "no Study row in More")
        study.tap()
        let page = el("study-page-english-sl")
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 { app.swipeUp(); down += 1 }
        if !page.waitForExistence(timeout: 10) { shot("phone-english-no-study-page") }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no English SL")
        page.tap()
        XCTAssertTrue(el("study-english").waitForExistence(timeout: 15), "the Study page has no English link")
        sleep(1)
    }

    func testEnglishOnTheIPhone() {
        openStudyPage()
        // the Quotes deck sits in Memorise, made from the quote bank as the laptop makes it
        let deck = any("Quotes")
        reveal(deck)
        XCTAssertTrue(deck.waitForExistence(timeout: 10), "no Quotes deck in Memorise")
        shot("phone-english-study-page")
        let link = el("study-english")
        var ups = 0
        while !link.waitForExistence(timeout: 2) && ups < 8 { app.swipeDown(); ups += 1 }
        link.tap()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "the quote bank didn't open")
        sleep(1)
        shot("phone-english-quotes")

        // found by words (its technique too)
        let find = el("english-find")
        find.tap()
        find.typeText("metaphor")
        XCTAssertTrue(text("never try the door").waitForExistence(timeout: 5), "the coop quote isn't found by its technique")
        XCTAssertFalse(text("stranger in a city").exists, "a quote that doesn't match still shows")
        shot("phone-english-found")
        app.buttons["Clear"].firstMatch.tap()
        sleep(1)

        // the one table's views: each theme with its quotes, then the books' order again
        let theme = app.buttons["table-view-theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 5), "the quote bank has no views")
        theme.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'table-group-themes='")).firstMatch.waitForExistence(timeout: 5), "By theme has no headings")
        shot("phone-english-by-theme")
        app.buttons["table-view-all"].firstMatch.tap()

        // the map: a square opens its quotes
        tab("Map")
        XCTAssertTrue(el("english-map-white-tiger").waitForExistence(timeout: 10), "no map for The White Tiger")
        shot("phone-english-map")
        let square = app.buttons["Balram, Night 2: 1"].firstMatch
        XCTAssertTrue(square.waitForExistence(timeout: 5), "no square for Balram in Night 2")
        square.tap()
        XCTAssertTrue(text("never try the door").waitForExistence(timeout: 5), "the square didn't open Balram's quotes")
        XCTAssertFalse(text("stranger in a city").exists, "the map's filter kept the other work's quotes")
        app.buttons["Clear"].firstMatch.tap()

        // Skills: next steps from the feedback, then a focus picked
        tab("Skills")
        XCTAssertTrue(el("english-next").waitForExistence(timeout: 10), "no next steps")
        XCTAssertTrue(any("Answering the question").exists, "the focus skill isn't a next step")
        shot("phone-english-skills")
        let skill = el("english-skill-evidence")
        reveal(skill)
        skill.tap()
        let focus = el("english-focus-evidence")
        reveal(focus)
        XCTAssertTrue(focus.waitForExistence(timeout: 5), "no focus button under the evidence skill")
        shot("phone-english-skill-open")
        focus.tap()
        sleep(1)
        XCTAssertTrue(focus.label.contains("take it off"), "the focus wasn't kept: \(focus.label)")
        shot("phone-english-focus")

        // a marked essay, to read again
        tab("Essays")
        let essay = el("english-essay")
        XCTAssertTrue(essay.waitForExistence(timeout: 10), "no marked essay")
        XCTAssertTrue(any("20/30").exists, "the essay's mark isn't shown")
        shot("phone-english-essays")
        essay.tap()
        XCTAssertTrue(text("Both novels show servitude").waitForExistence(timeout: 10), "the essay didn't open")
        sleep(1)
        shot("phone-english-essay")
    }

    /// Paper 1 on the iPhone: the texts, one opened with its guide below it, and the text type guides.
    /// A Paper 2 essay written on the iPhone and marked (the demo's made-up Claude), opening as a marked essay.
    func testWriteAndMarkOnTheIPhone() {
        openStudyPage()
        el("study-english").tap()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "English didn't open")
        tab("Essays")
        let q = el("english-p2-question")
        XCTAssertTrue(q.waitForExistence(timeout: 10), "no Paper 2 question")
        q.tap()
        let answer = el("english-write-answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "the writing page didn't open on the answer")
        answer.tap()
        answer.typeText(String(repeating: "Both writers show freedom as something their characters must take for themselves, and each novel ends with a choice that costs them. ", count: 3))
        shot("phone-english-write-answer")
        let mark = el("english-write-mark")
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "no Mark it")
        mark.tap()
        XCTAssertTrue(any("A focused answer").waitForExistence(timeout: 60), "the marked essay didn't open")
        shot("phone-english-marked")
    }

    func testPaper1OnTheIPhone() {
        openStudyPage()
        el("study-english").tap()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "English didn't open")
        tab("Paper 1")
        let row = el("english-p1-text")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Paper 1 texts")
        shot("phone-english-p1-list")
        row.tap()
        XCTAssertTrue(el("english-p1-picture").waitForExistence(timeout: 10), "the text's picture isn't shown")
        shot("phone-english-p1-text")
        let guide = el("english-p1-count")
        reveal(guide)
        XCTAssertTrue(guide.waitForExistence(timeout: 5), "the guide isn't below the text")
        shot("phone-english-p1-guide")
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        (back.waitForExistence(timeout: 3) ? back : app.navigationBars.buttons.firstMatch).tap()
        sleep(1)
        tab("Types")
        XCTAssertTrue(el("english-type-speech").waitForExistence(timeout: 10), "no speech guide")
        shot("phone-english-types")
    }
}
