// covers: Sources/Tutor/**, NC/{TutorDraw,TutorReply,TutorSession,TutorSteps,HandwritingShare,SpeechJoin}.swift, Sources/Boards/{HistoryViewController,BoardController+History}.swift, Sources/Search/HandwritingIndex.swift, Sources/Render/**, Resources/Render/**, @rustcore, @boardbar
import XCTest

/// The tutor's chat panel on a board (Nov 13 redesign), going through real turns with the demo tutor (-NexusTutorDemo: canned replies
/// and a steady pace instead of Claude and the voice). The screenshots named "tutor-…" are printed into the ui-check log, so a cloud
/// thread can see the panel as it is before asking for a ship.
final class TutorPanelTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func launch(_ extra: [String] = []) {
        app.launchArguments = ["-NexusTutorDemo"] + extra
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// A new notebook with a blank board, open.
    func openBoard(_ notebook: String) {
        let make = app.buttons["New notebook…"]
        var tries = 0
        // train 12 run 5: with History and Exams added the row sat at y 769-813 of 834, under the sidebar's footer bar, so the
        // tap went to the footer and no alert came: bring it up off the foot too
        let foot = app.windows.firstMatch.frame.maxY - 110
        while (!make.isHittable || make.frame.maxY > foot) && tries < 6 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(make.waitForExistence(timeout: 10), "no New notebook… row")
        make.tap()
        let alert = app.alerts.firstMatch
        // train 7 run 5 (slow simulator): the first tap opened no name alert: tap once more
        if !alert.waitForExistence(timeout: 5) { make.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "New notebook… opened no name alert")
        alert.textFields.firstMatch.typeText(notebook)
        alert.buttons["Make"].tap()
        // the sidebar is scrolled to its foot for New notebook…, and a name early in the alphabet ("Maths check") lands above
        // the fold, where the list hasn't made its row: scroll back up to it (Nov 24, once Drop's row lengthened the sidebar)
        let row = app.staticTexts[notebook].firstMatch
        var ups = 0
        while !row.waitForExistence(timeout: ups == 0 ? 6 : 2) && ups < 5 { app.collectionViews.firstMatch.swipeDown(); ups += 1 }
        XCTAssertTrue(row.exists, "the new notebook isn't in the sidebar")
        row.tap()
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["Blank board"].firstMatch.tap()
        let name = app.alerts.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.textFields.firstMatch.typeText("Algebra")
        name.buttons["Make"].tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 15), "the board didn't open")
        // a new board's bar came up with Draw stretched over Undo, the tutor and ⋯ (Dec 24 2026)
        if app.windows.firstMatch.frame.width > 700 {
            sleep(1)
            let draw = app.descendants(matching: .any)["board-mode-draw"].firstMatch
            if draw.exists { XCTAssertLessThan(draw.frame.width, 160, "Draw, Insert, View are stretched over the bar") }
        }
    }

    func openTutor() {
        let button = app.buttons["Tutor: hold to ask, tap to type"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no tutor button on the board's bar")
        button.tap()
    }

    /// Waits until it has started answering (the talking bar is up) and then finished (the bar is gone again).
    func waitForAnswer(_ what: String) {
        let pause = app.buttons["Pause"].firstMatch
        _ = pause.waitForExistence(timeout: 20) // (already gone if it answered quickly)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 90), .completed, "it didn't finish answering: " + what)
        sleep(1)
    }

    func testTutorChat() {
        launch()
        openBoard("Tutor test")
        openTutor()
        let explain = app.buttons["Explain what's on my board"].firstMatch
        XCTAssertTrue(explain.waitForExistence(timeout: 10), "the panel's welcome isn't there")
        sleep(1)
        shot("tutor-1-welcome")
        let ring = app.descendants(matching: .any)["quick-ring"].firstMatch
        if ring.exists { XCTAssertLessThanOrEqual(ring.frame.maxX, explain.frame.minX, "the quick ring sits on the tutor's buttons") }

        explain.tap()
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 20), "no talking bar while it answers")
        sleep(7)
        shot("tutor-2-talking")
        waitForAnswer("explain")

        app.buttons["Try one"].firstMatch.tap()
        waitForAnswer("practice")
        let check = app.buttons["Check my work"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10), "no your-turn card after a practice problem")
        shot("tutor-3-your-turn")

        app.buttons["Minimise the tutor"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Open the tutor"].firstMatch.waitForExistence(timeout: 10), "the pill isn't there")
        sleep(1)
        shot("tutor-4-pill")
        app.buttons["Open the tutor"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Minimise the tutor"].firstMatch.waitForExistence(timeout: 10), "the pill doesn't open the panel again")
    }

    /// A question on page 20 of a 30-page PDF (Dec 8, his slipped ask): the answer is written in a column beside page 20 and the view
    /// shows the page and the answer together; before, it went under the page, which pushed it after the last page.
    func testLongPdfAnswersBesideThePage() {
        launch(["-NexusTestLongPdf"])
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 20), "the long PDF board didn't open")
        sleep(2)
        openTutor()
        let box = app.descendants(matching: .any)["tutor-ask"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no ask box")
        box.tap()
        box.typeText("Explain question 20")
        app.buttons["Ask"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 20), "no talking bar while it answers")
        sleep(6)
        shot("tutor-longpdf-1-writing")
        waitForAnswer("long pdf")
        shot("tutor-longpdf-2-beside-page-20")
        let spot = app.descendants(matching: .any)["tutor-turn-spot"].firstMatch
        XCTAssertTrue(spot.waitForExistence(timeout: 5), "no turn spot")
        let xy = spot.label.split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(xy.count, 2, "turn spot: \(spot.label)")
        // pages 820 wide from x 60; page 20 runs from y 20679 to 21740, page 30 ends at 32603
        let pageH = 820.0 * 792 / 612, top = 60 + 19 * (pageH + 24)
        XCTAssertGreaterThan(xy[0], 880, "the answer starts beside the PDF, not on or under it: \(spot.label)")
        // (level with the top of the view: page 19's foot may show above page 20, so the column can start a little above the page)
        XCTAssertTrue(xy[1] >= top - 300 && xy[1] < top + pageH, "the answer is level with page 20: \(spot.label)")
    }

    /// The model switch in the panel (Dec 4: Auto, Haiku, Sonnet, Opus, kept) and the picture widgets drawn by the laptop's own code: a
    /// circuit with a parallel pair and an economics diagram pointed at by its own numbers. Who answered shows under each answer.
    func testModelSwitchAndDiagrams() {
        launch()
        openBoard("Tutor diagrams")
        openTutor()
        let chip = app.descendants(matching: .any)["tutor-model"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "no model switch in the panel")
        chip.tap()
        let opus = app.buttons["Opus: Best for worked solutions"].firstMatch
        XCTAssertTrue(opus.waitForExistence(timeout: 5), "the model menu has no Opus")
        sleep(1)
        shot("tutor-model-menu")
        opus.tap()
        let box = app.descendants(matching: .any)["tutor-ask"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no ask box")
        box.tap()
        box.typeText("Draw the circuit for me")
        app.buttons["Ask"].firstMatch.tap()
        waitForAnswer("circuit")
        XCTAssertTrue(app.descendants(matching: .any)["tutor-by"].firstMatch.waitForExistence(timeout: 10), "no answered-by tag")
        XCTAssertEqual(app.descendants(matching: .any)["tutor-by"].firstMatch.label, "Answered by Opus")
        shot("tutor-widget-circuit")
        box.tap()
        box.typeText("What does a tax do to the market")
        app.buttons["Ask"].firstMatch.tap()
        waitForAnswer("tax")
        shot("tutor-widget-econ")
    }

    /// The live cards (Dec 22: the laptop's tutor on the iPad): a drawing Claude writes itself is said to be coming, put on the board and
    /// moved as it is talked about; a molecule from the app's own page is turned. The pages answer the tutor, so they really ran.
    func testLiveCards() {
        launch()
        openBoard("Tutor live")
        openTutor()
        let box = app.descendants(matching: .any)["tutor-ask"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no ask box")
        box.tap()
        box.typeText("Why does the ladder speed up")
        app.buttons["Ask"].firstMatch.tap()
        let coming = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'A ladder sliding down a wall'")).firstMatch
        if coming.waitForExistence(timeout: 12) { shot("tutor-live-coming") }
        waitForAnswer("the ladder")
        shot("tutor-live-ladder")
        let cards = app.staticTexts["tutor-turn-cards"].firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 10), "nothing said about the turn's cards")
        XCTAssertEqual(cards.label, "2 answered, 0 problems", "the drawing didn't run, or didn't move")
        box.tap()
        box.typeText("What shape is water")
        app.buttons["Ask"].firstMatch.tap()
        waitForAnswer("the molecule")
        shot("tutor-live-molecule")
        XCTAssertEqual(cards.label, "5 answered, 0 problems", "the molecule didn't show, or didn't turn")
    }

    /// Demos (Dec 5: the laptop's recipe banks on the iPad): the board's subject's bank first (a notebook named for Physics), found by
    /// its words and played at once without asking Claude; then Claude's equations that change: each line written from the last, one
    /// rewritten in place, the answer moved to a cell.
    func testDemosAndEquationsThatChange() {
        launch()
        openBoard("Physics demos")
        openTutor()
        let demos = app.buttons["tutor-demos"].firstMatch
        XCTAssertTrue(demos.waitForExistence(timeout: 10), "no Demos chip in the panel")
        if !demos.isHittable { app.scrollViews.containing(.button, identifier: "tutor-demos").firstMatch.swipeLeft() }
        demos.tap()
        let find = app.textFields["tutor-demos-find"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "the Demos list didn't open")
        sleep(1)
        shot("tutor-demos-list")
        find.tap()
        find.typeText("rough slope")
        let row = app.buttons["tutor-demo-incline-forces"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no incline demo for 'rough slope'")
        shot("tutor-demos-find")
        row.tap()
        waitForAnswer("the incline demo")
        XCTAssertTrue(app.descendants(matching: .any)["tutor-by"].firstMatch.waitForExistence(timeout: 10), "no answered-by tag")
        XCTAssertEqual(app.descendants(matching: .any)["tutor-by"].firstMatch.label, "Answered by Demo, no Claude")
        shot("tutor-demo-played")
        let box = app.descendants(matching: .any)["tutor-ask"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no ask box")
        box.tap()
        box.typeText("Rearrange 3x + 5 = 20 for me")
        app.buttons["Ask"].firstMatch.tap()
        waitForAnswer("rearrange")
        shot("tutor-equations-change")
    }

    /// The ask box keeps what you typed across a pause (Nov 16: typing, stopping a few seconds and typing on lost the first part),
    /// both while the tutor is quiet and while it talks (the panel redraws with every sentence then).
    func testTypingSurvivesAPause() {
        launch()
        openBoard("Tutor typing")
        openTutor()
        let box = app.descendants(matching: .any)["tutor-ask"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no ask box")

        box.tap()
        box.typeText("What is a mole")
        sleep(6)
        box.typeText(" and how do I use it")
        sleep(1)
        XCTAssertEqual(box.value as? String, "What is a mole and how do I use it", "the first part was lost after a pause (quiet)")
        shot("tutor-6-typed")

        // clear it, then the same while it talks
        app.buttons["Ask"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 20), "no talking bar while it answers")
        box.tap()
        box.typeText("Wait, why")
        sleep(6)
        box.typeText(" is it divided by two")
        sleep(1)
        XCTAssertEqual(box.value as? String, "Wait, why is it divided by two", "the first part was lost after a pause (talking)")
        shot("tutor-7-typed-while-talking")
        waitForAnswer("typed question")
        XCTAssertEqual(box.value as? String, "Wait, why is it divided by two", "the box lost its words when the answer ended")
    }

    /// Talking with a pause in it keeps the whole question (Nov 16). The demo's listening plays the recogniser's results for "What is a
    /// mole", a pause, then its text starting over with "And how do I use it?", as Apple's does.
    func testTalkingSurvivesAPause() {
        launch()
        openBoard("Tutor talking")
        openTutor()
        let mic = app.buttons["Talk to the tutor"].firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 10), "no microphone in the panel")
        mic.tap() // (a tap: it listens until tapped again)
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'use it'")).firstMatch
        let found = said.waitForExistence(timeout: 15)
        sleep(1)
        shot("tutor-8-listening")
        let labels = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        print("UISTEP texts: " + labels.joined(separator: " | "))
        XCTAssertTrue(found, "the words after the pause never showed")
        XCTAssertTrue(app.staticTexts["What is a mole And how do I use it?"].firstMatch.exists, "what was said before the pause is gone")
        app.buttons["Send what you said"].firstMatch.tap()
        waitForAnswer("asked out loud")
        XCTAssertTrue(app.staticTexts["What is a mole And how do I use it?"].firstMatch.exists, "the asked question isn't the whole of it")
        shot("tutor-9-asked")
    }

    func testTutorChatDark() {
        launch(["-board.dark", "always"])
        openBoard("Tutor dark")
        openTutor()
        let explain = app.buttons["Explain what's on my board"].firstMatch
        XCTAssertTrue(explain.waitForExistence(timeout: 10))
        explain.tap()
        waitForAnswer("explain")
        // the typed maths it wrote (2x + 6 = 14 and the steps under it) reads light on the dark paper (Nov 16: it was drawn black, unseen)
        sleep(1)
        shot("tutor-6-dark-maths")
        app.buttons["Try one"].firstMatch.tap()
        waitForAnswer("practice")
        app.buttons["Hint"].firstMatch.tap()
        waitForAnswer("hint")
        sleep(1)
        shot("tutor-5-dark")
    }

    /// Check my maths: lines of working checked by the shared Rust core (the laptop's maths.rs), the first slip marked, then a hint
    /// about it from the tutor. The screenshots "tutor-maths-…" are printed into the ui-check log.
    func testCheckMyMaths() {
        launch()
        openBoard("Maths check")
        openTutor()
        let start = app.buttons["Check my maths"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "no Check my maths on the panel's welcome")
        var swipes = 0
        while !start.isHittable && swipes < 3 { start.swipeUp(); swipes += 1 } // (the welcome's last starter, below the fold on a short panel)
        start.tap()
        let input = app.textViews["maths-input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the Check my maths sheet didn't open")
        sleep(1)
        shot("tutor-maths-0-empty")
        input.tap()
        // the sheet can still be settling: a tap that lands before the field takes focus leaves typeText nowhere to type
        // ("Neither element nor any descendant has keyboard focus", Nov 24)
        var focusTries = 0
        while !(input.value(forKey: "hasKeyboardFocus") as? Bool ?? false) && focusTries < 3 { sleep(1); input.tap(); focusTries += 1 }
        input.typeText("2x + 6 = 14\n2x = 8\nx = -4")
        app.buttons["maths-check"].firstMatch.tap()
        let verdict = app.otherElements["maths-verdict"].firstMatch
        XCTAssertTrue(verdict.waitForExistence(timeout: 10), "no verdict after Check")
        XCTAssertTrue(app.descendants(matching: .any)["Line 3 is the first slip"].firstMatch.waitForExistence(timeout: 5), "the slip in the last line isn't named")
        XCTAssertTrue(app.descendants(matching: .any)["The first equation's solutions: x = 4"].firstMatch.exists, "no solutions line")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "maths-line").count, 3, "one row a written line")
        sleep(1)
        shot("tutor-maths-1-slip")
        let hint = app.buttons["maths-hint"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "no Ask the tutor for a hint")
        hint.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: input)
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 10), .completed, "the sheet stays open after asking for a hint")
        waitForAnswer("maths hint")
        sleep(1)
        shot("tutor-maths-2-hint")
    }

    /// Check my maths reads the board when it opens (the demo's stand-in for Claude: the question, the equation it gives and the
    /// working after it), shows the question, puts the equation first in the box, and checks it.
    func testCheckMyMathsReadsHandwriting() {
        launch(["-NexusTestFakeHandwriting"])
        openBoard("Maths check")
        openTutor()
        let start = app.buttons["Check my maths"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "no Check my maths on the panel's welcome")
        var swipes = 0
        while !start.isHittable && swipes < 3 { start.swipeUp(); swipes += 1 }
        start.tap()
        let input = app.textViews["maths-input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the Check my maths sheet didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["maths-from-ink"].firstMatch.waitForExistence(timeout: 10), "the board wasn't read on opening")
        XCTAssertTrue(app.descendants(matching: .any)["maths-question"].firstMatch.exists, "the question read off the board isn't shown")
        XCTAssertEqual(input.value as? String, "2x + 6 = 14\n2x = 8\nx = -4", "the question's equation isn't first, or the working is wrong")
        XCTAssertTrue(app.descendants(matching: .any)["Line 3 is the first slip"].firstMatch.waitForExistence(timeout: 5), "the read working wasn't checked")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "maths-line").count, 3, "one row a handwritten line")
        sleep(1)
        shot("tutor-maths-3-handwriting")
    }
}
