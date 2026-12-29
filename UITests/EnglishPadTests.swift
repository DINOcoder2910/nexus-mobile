// covers: Sources/English/**, NC/{English,EnglishTable}.swift, NC/EnglishPaper1.swift, Sources/Study/{StudyPage,StudyLibrary,StudyViews}.swift, Sources/Claude/BackendClaude.swift
import XCTest

/// English on the iPad with the demo (-NexusEnglishDemo: an English workstream in the sample data with quotes, feedback, a focus and a
/// marked essay): the Study page's English link and the Quotes deck in Memorise, the quote bank found by words, the map and a square
/// opening its quotes, Skills with next steps and a focus picked, and a marked essay read. The screenshots ("pad-english-…") are printed
/// in the ui-check log. Skips itself on the iPhone.
final class EnglishPadTests: XCTestCase {
    let app = XCUIApplication()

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

    /// The pushed page's Back (the system's BackButton; the first bar button if there's none).
    func goBack() {
        let b = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        (b.waitForExistence(timeout: 3) ? b : app.navigationBars.buttons.firstMatch).tap()
        sleep(1)
    }

    func openStudyPage() {
        app.launchArguments = ["-NexusEnglishDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let study = el("sidebar-Study")
        XCTAssertTrue(study.waitForExistence(timeout: 20), "no Study row in the sidebar")
        study.tap()
        let page = el("study-page-english-sl")
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 {
            if down < 2 { study.tap() } else { app.swipeUp() }
            down += 1
        }
        if !page.waitForExistence(timeout: 10) { shot("pad-english-no-study-page") }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no English SL")
        page.tap()
        XCTAssertTrue(el("study-english").waitForExistence(timeout: 15), "the Study page has no English link")
        sleep(1)
    }

    /// Taps the Study page's English link, swiping toward it: Practise now and the unit bars above it can push it below the screen
    /// as well as above (ui on 92c300f, Dec 4: only swiping down, Write and mark never reached it and "English didn't open").
    func openEnglish() {
        let link = el("study-english")
        var tries = 0
        while !(link.exists && link.isHittable) && tries < 8 {
            if link.exists && link.frame.midY > app.frame.midY { app.swipeUp(velocity: .slow) } else { app.swipeDown() }
            sleep(1)
            tries += 1
        }
        link.tap()
    }

    func testEnglishOnTheIPad() {
        openStudyPage()
        // the Quotes deck sits in Memorise, made from the quote bank as the laptop makes it
        let deck = any("Quotes")
        reveal(deck)
        XCTAssertTrue(deck.waitForExistence(timeout: 10), "no Quotes deck in Memorise")
        shot("pad-english-study-page")
        let link = el("study-english")
        var ups = 0
        while !link.waitForExistence(timeout: 2) && ups < 8 { app.swipeDown(); ups += 1 }
        link.tap()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "the quote bank didn't open")
        sleep(1)
        shot("pad-english-quotes")

        // found by words (its technique too)
        let find = el("english-find")
        find.tap()
        find.typeText("metaphor")
        XCTAssertTrue(text("never try the door").waitForExistence(timeout: 5), "the coop quote isn't found by its technique")
        XCTAssertFalse(text("stranger in a city").exists, "a quote that doesn't match still shows")
        shot("pad-english-found")
        app.buttons["Clear"].firstMatch.tap()
        sleep(1)

        // the one table's views: each theme with its quotes, then the books' order again
        let theme = app.buttons["table-view-theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 5), "the quote bank has no views")
        theme.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'table-group-themes='")).firstMatch.waitForExistence(timeout: 5), "By theme has no headings")
        shot("pad-english-by-theme")
        app.buttons["table-view-all"].firstMatch.tap()
        app.tableLook("Table")
        XCTAssertTrue(el("table-head-work").waitForExistence(timeout: 8), "the table look has no Work column")
        shot("pad-english-table")
        app.tableLook("List")
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 8), "List didn't come back")

        // quotes added here from the copy of the book (Dec 4: no laptop needed): its words looked up, then Claude (the demo's) finding
        // some, each checked word for word against the copy, and one kept
        el("english-add-quotes").tap()
        XCTAssertTrue(el("english-finder-copy").waitForExistence(timeout: 15), "Add quotes doesn't show the copy of The White Tiger")
        let words = el("english-finder-words")
        words.tap()
        words.typeText("coop")
        app.buttons["Find"].firstMatch.tap()
        XCTAssertTrue(text("The roosters in the coop smell the blood").waitForExistence(timeout: 10), "the copy's sentence with the word isn't found")
        let ask = el("english-finder-ask")
        ask.tap()
        ask.typeText("the rooster coop")
        el("english-finder-claude").tap()
        XCTAssertTrue(text("do not rebel. They do not try").waitForExistence(timeout: 20), "Claude's quote from the copy isn't shown")
        XCTAssertTrue(any("weren't word for word").exists, "the quote not in the copy wasn't left out")
        shot("pad-english-add-quotes")
        app.buttons.matching(identifier: "english-finder-keep").element(boundBy: app.buttons.matching(identifier: "english-finder-keep").count - 1).tap()
        sleep(1)
        app.buttons["Done"].firstMatch.tap()
        // the list draws only the rows near the screen: scroll until the kept one shows; say what the bank holds when it doesn't
        let kept = any("do not try to get out of the coop")
        var keptSwipes = 0
        while !kept.waitForExistence(timeout: 2) && keptSwipes < 8 { app.swipeUp(); keptSwipes += 1 }
        var bank: [String] = []
        for q in app.descendants(matching: .any).matching(identifier: "english-quote").allElementsBoundByIndex {
            let line: String = String(q.label.prefix(60))
            bank.append(line)
        }
        XCTAssertTrue(kept.exists, "the kept quote isn't in the bank; it shows: \(bank)")
        shot("pad-english-quote-kept")

        // the map: a square opens its quotes
        tab("Map")
        XCTAssertTrue(el("english-map-white-tiger").waitForExistence(timeout: 10), "no map for The White Tiger")
        shot("pad-english-map")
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
        shot("pad-english-skills")
        let skill = el("english-skill-evidence")
        reveal(skill)
        skill.tap()
        let focus = el("english-focus-evidence")
        reveal(focus)
        XCTAssertTrue(focus.waitForExistence(timeout: 5), "no focus button under the evidence skill")
        shot("pad-english-skill-open")
        focus.tap()
        sleep(1)
        XCTAssertTrue(focus.label.contains("take it off"), "the focus wasn't kept: \(focus.label)")
        shot("pad-english-focus")

        // a marked essay, to read again
        tab("Essays")
        let essay = el("english-essay")
        XCTAssertTrue(essay.waitForExistence(timeout: 10), "no marked essay")
        XCTAssertTrue(any("20/30").exists, "the essay's mark isn't shown")
        shot("pad-english-essays")
        essay.tap()
        XCTAssertTrue(text("Both novels show servitude").waitForExistence(timeout: 10), "the essay didn't open")
        sleep(1)
        shot("pad-english-essay")
    }

    /// Paper 1: a text read from a photo opens beside the guide for its kind (ticked as things are found, the 15-minute clock),
    /// a checked plan reads, Types lists the guides and every term, and Annotate opens the text on a board.
    /// Write and mark here (the laptop's marking, through the backend, with the demo's made-up Claude): a Paper 1 plan checked, then a
    /// Paper 2 essay written on a question and marked, opening as a marked essay.
    func testWriteAndMarkOnTheIPad() {
        openStudyPage()
        openEnglish()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "English didn't open")

        // Paper 1: a text's Write, its plan checked
        tab("Paper 1")
        let row = el("english-p1-text")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Paper 1 texts")
        row.tap()
        let write = el("english-p1-write")
        XCTAssertTrue(write.waitForExistence(timeout: 10), "no Write on the text")
        write.tap()
        let plan = el("english-write-plan")
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "the writing page didn't open on the plan")
        plan.tap()
        plan.typeText("Line: the appeal turns guilt into hope. One: the girl's direct gaze and the jug. Two: the short contrasting sentences. Three: the small cost made concrete.")
        XCTAssertTrue(el("english-write-clock").exists, "no exam clock")
        shot("pad-english-write-plan")
        el("english-write-check").tap()
        XCTAssertTrue(any("A workable plan").waitForExistence(timeout: 60), "the plan's feedback didn't open: \(el("english-write-problem").label)")
        shot("pad-english-plan-checked")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        goBack(); goBack()

        // Paper 2: a question written on and marked
        tab("Essays")
        let q = el("english-p2-question")
        XCTAssertTrue(q.waitForExistence(timeout: 10), "no Paper 2 question")
        q.tap()
        let answer = el("english-write-answer")
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "the writing page didn't open on the answer")
        answer.tap()
        answer.typeText(String(repeating: "Both writers show freedom as something their characters must take for themselves, and each novel ends with a choice that costs them. ", count: 3))
        shot("pad-english-write-answer")
        el("english-write-mark").tap()
        XCTAssertTrue(any("A focused answer").waitForExistence(timeout: 60), "the marked essay didn't open: \(el("english-write-problem").label)")
        shot("pad-english-marked")
    }

    func testPaper1OnTheIPad() {
        openStudyPage()
        openEnglish()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "English didn't open")
        tab("Paper 1")
        let row = el("english-p1-text")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Paper 1 texts")
        XCTAssertTrue(any("Every drop counts").exists, "the appeal read from a photo isn't listed")
        XCTAssertTrue(any("A mayor's speech").exists, "the speech found on the web isn't listed")
        XCTAssertTrue(el("english-p1-plan").exists, "the plan Claude checked isn't listed")
        shot("pad-english-p1-list")

        // the appeal: its picture, the guiding question, the appeal guide beside it
        row.tap()
        XCTAssertTrue(el("english-p1-picture").waitForExistence(timeout: 10), "the text's picture isn't shown")
        XCTAssertTrue(el("english-p1-guiding").exists, "no guiding question")
        XCTAssertTrue(any("Charity appeal or campaign").waitForExistence(timeout: 5), "the appeal's guide isn't beside it")
        let count = el("english-p1-count")
        XCTAssertTrue(count.waitForExistence(timeout: 5), "no Look for count")
        XCTAssertTrue(count.label.hasPrefix("0/"), "ticks before any: \(count.label)")
        let tick = el("english-p1-tick")
        tick.tap()
        sleep(1)
        XCTAssertTrue(count.label.hasPrefix("1/"), "the tick wasn't counted: \(count.label)")
        let clock = el("english-p1-clock")
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "no plan clock")
        clock.tap()
        sleep(2)
        XCTAssertTrue(el("english-p1-clock").label.contains("left"), "the plan clock didn't start: \(el("english-p1-clock").label)")
        shot("pad-english-p1-text")

        // Annotate: the text on a board to write on
        let annotate = el("english-p1-annotate")
        XCTAssertTrue(annotate.waitForExistence(timeout: 5), "no Annotate")
        annotate.tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 60), "the annotation board didn't open")
        sleep(2)
        shot("pad-english-p1-board")
    }

    func testTextTypesOnTheIPad() {
        openStudyPage()
        openEnglish()
        XCTAssertTrue(el("english-quote").waitForExistence(timeout: 10), "English didn't open")

        // the plan Claude checked, to read
        tab("Paper 1")
        let plan = el("english-p1-plan")
        reveal(plan)
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "no checked plan")
        plan.tap()
        XCTAssertTrue(text("Not money. Not time.").waitForExistence(timeout: 10), "the plan didn't open")
        shot("pad-english-p1-plan")
        goBack()

        // Add a text: a Paper 1 text pasted in here, then listed with the others
        let add = el("english-p1-add")
        reveal(add)
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no Add a text")
        add.tap()
        let title = el("english-p1-add-title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the Add a text sheet didn't open")
        title.tap()
        title.typeText("Pasted op-ed")
        let passage = el("english-p1-add-passage")
        passage.tap()
        passage.typeText(String(repeating: "Cities should plant more trees because shade cools streets and saves lives. ", count: 4))
        shot("pad-english-p1-add")
        el("english-p1-add-save").tap()
        XCTAssertTrue(any("Pasted op-ed").waitForExistence(timeout: 10), "the pasted text isn't listed")

        tab("Types")
        let speech = el("english-type-speech")
        XCTAssertTrue(speech.waitForExistence(timeout: 10), "no speech guide")
        XCTAssertTrue(el("english-type-approach").exists, "no guide to any text")
        shot("pad-english-types")
        speech.tap()
        XCTAssertTrue(el("english-guide-look").waitForExistence(timeout: 10), "the guide has no Look for")
        sleep(1)
        shot("pad-english-type-guide")
        goBack()

        let terms = el("english-terms-open")
        XCTAssertTrue(terms.waitForExistence(timeout: 10), "no list of every term")
        terms.tap()
        let find = el("english-terms-find")
        XCTAssertTrue(find.waitForExistence(timeout: 10), "no term finder")
        find.tap()
        find.typeText("epistrophe")
        XCTAssertTrue(el("english-term").waitForExistence(timeout: 5), "epistrophe isn't found")
        shot("pad-english-terms")
    }
}
