// covers: Sources/Spanish/**, Sources/Writing/{SpanishTools,BoardSpanish}.swift, NC/Spanish*.swift, Sources/Claude/{MarkdownView,ClaudePartsView}.swift, NC/{MarkdownBlocks,ClaudeParts}.swift, Sources/Study/StudyPage.swift, Sources/Shell/{SubjectPage,WorkstreamActions}.swift
import XCTest

/// Spanish on the iPad, through every part with the demo (-NexusSpanishDemo: a Spanish workstream in the sample data, canned answers in
/// place of Claude and LanguageTool): check a sentence, a word's meaning, Add to vocab, History and Move to chat, the tutor's checker
/// card, End chat and the memory review, SpanishDict, Writing and its marks, Skills. The screenshots ("pad-spanish-…") are printed in
/// the spanish-check log. Skips itself on the iPhone.
final class SpanishPadTests: XCTestCase {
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
    func type(_ id: String, _ s: String) {
        let f = el(id)
        XCTAssertTrue(f.waitForExistence(timeout: 10), "no \(id)")
        f.tap()
        f.typeText(s)
    }
    /// Hides the on-screen keyboard with its own hide key (the bottom-right key).
    func hideKeyboard() {
        guard app.keyboards.count > 0 else { return }
        let keys = app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide keyboard' OR label CONTAINS[c] 'dismiss'"))
        if keys.count > 0 { keys.firstMatch.tap() }
        sleep(1)
    }

    /// Closes a popover by tapping outside it.
    func closePopover() {
        let dismiss = app.otherElements["PopoverDismissRegion"].firstMatch
        if dismiss.exists { dismiss.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.98)).tap() }
        sleep(1)
    }

    func openSpanish(_ more: [String] = []) {
        app.launchArguments = ["-NexusSpanishDemo"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        // Spanish opens from its class's Study page (the sidebar has no Spanish row of its own)
        let study = el("sidebar-Study")
        XCTAssertTrue(study.waitForExistence(timeout: 20), "no Study row in the sidebar")
        study.tap()
        let page = el("study-page-spanish-ab")
        // a tap on the sidebar right after launch can be lost while the sidebar's notebooks still load (main, Nov 25: it stayed
        // on Today, then on the Study page without opening Spanish): press again while the screen hasn't moved
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 {
            if down < 2 { study.tap() } else { app.swipeUp() }
            down += 1
        }
        if !page.waitForExistence(timeout: 10) { shot("pad-spanish-no-study-page") }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no Spanish ab initio")
        page.tap()
        let link = el("study-spanish")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "the Study page has no Spanish link")
        link.tap()
        if !el("spanish-sentence").waitForExistence(timeout: 10) && link.exists && link.isHittable { link.tap() }
        XCTAssertTrue(el("spanish-sentence").waitForExistence(timeout: 10), "the Spanish screen didn't open")
        sleep(1)
    }

    func testEverySpanishPartOnTheIPad() {
        openSpanish(["-debug.blockDump", "YES"])
        shot("pad-spanish-home")

        // check a sentence: the dictionary and LanguageTool first, then Claude
        type("spanish-sentence", "Ayer yo voy a la playa con mi amigos y comi un helado.")
        el("spanish-check").tap()
        XCTAssertTrue(text("Ayer yo fui a la playa").waitForExistence(timeout: 20), "the check didn't finish")
        sleep(1)
        shot("pad-spanish-checked")

        // a mark, then a word: its meaning, then Add to vocab
        let voy = app.buttons["voy, should be fui"].firstMatch
        XCTAssertTrue(voy.waitForExistence(timeout: 5), "no mark on voy")
        voy.tap()
        sleep(1)
        shot("pad-spanish-mark")
        closePopover()
        app.buttons["playa"].firstMatch.tap()
        XCTAssertTrue(text("beach").waitForExistence(timeout: 5), "no meaning for playa")
        shot("pad-spanish-word")
        app.buttons["Add to vocab"].firstMatch.tap()
        XCTAssertTrue(el("spanish-card-front").waitForExistence(timeout: 5), "no Add to vocab sheet")
        sleep(1)
        shot("pad-spanish-add-card")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)

        // History: pick two checks and move them to a chat
        el("spanish-history-toggle").tap()
        sleep(1)
        shot("pad-spanish-history")
        // the history is a list of its own (380 high) that starts below the fold, oldest first and opened at the newest: bring it up,
        // then scroll back inside it, as its rows are only made when they show
        let hist = app.collectionViews.containing(NSPredicate(format: "label BEGINSWITH 'Pick:'")).firstMatch
        func pick(_ label: String) {
            let b = app.buttons["Pick: " + label].firstMatch
            var lift = 0
            while !(b.exists && b.isHittable) && lift < 10 {
                if hist.exists && hist.isHittable && hist.frame.maxY < app.windows.firstMatch.frame.maxY { hist.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
                lift += 1; sleep(1)
            }
            XCTAssertTrue(b.exists, "no \(label) in the history")
            b.tap()
        }
        pick("Me gusta los deportes.")
        pick("Ayer compre una camiseta para mi madre.")
        sleep(1)
        print("UISTEP move enabled: \(el("spanish-move").isEnabled)")
        shot("pad-spanish-picked")
        el("spanish-move").tap()

        // the tutor: its answer streams, its question is a checker card
        let answer = el("spanish-answer")
        if !answer.waitForExistence(timeout: 20) { shot("pad-spanish-zz-no-card") }
        XCTAssertTrue(answer.exists, "no checker card from the tutor")
        sleep(1)
        shot("pad-spanish-chat")
        answer.tap()
        answer.typeText("Fui a Madrid con mi familia.")
        el("spanish-answer-check").tap()
        XCTAssertTrue(text("Muy bien").waitForExistence(timeout: 25), "the tutor didn't answer the check")
        sleep(2)
        shot("pad-spanish-chat-answered")

        // End chat: the memory review, then Save
        el("spanish-end-chat").tap()
        XCTAssertTrue(el("spanish-memory-save").waitForExistence(timeout: 15), "no memory review")
        sleep(1)
        shot("pad-spanish-memory")
        el("spanish-memory-save").tap()
        XCTAssertTrue(el("spanish-sentence").waitForExistence(timeout: 10), "didn't go back to Spanish after saving")
        sleep(2)
        shot("pad-spanish-after-chat")

        // SpanishDict beside the screen
        el("spanish-dict").tap()
        XCTAssertTrue(el("spanishdict-page").waitForExistence(timeout: 5), "no SpanishDict panel")
        shot("pad-spanish-dict")
        app.buttons["Close SpanishDict"].firstMatch.tap()

        // Writing: a prompt, a piece, the IB count, Mark it
        let prompt = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'spanish-prompt-2'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "no prompt")
        prompt.tap()
        // the text type's guide beside the piece: the one the prompt offers, a step of its structure ticked
        XCTAssertTrue(el("spanish-guide-panel").waitForExistence(timeout: 10), "no text type guide beside the piece")
        XCTAssertTrue(el("spanish-guide-step-0").waitForExistence(timeout: 5), "the guide has no structure")
        el("spanish-guide-step-0").tap()
        type("spanish-piece", "¡Hola Marta!\n\nLa semana pasada fui a la playa con mi familia. Fuimos en coche y el viaje fue muy largo, pero divertido. Nos quedamos en un hotel pequeño cerca del mar.\n\nCada día nadamos y comimos paella en un restaurante. Ayer compre una camiseta para mi hermano. Lo que más me gustó fue el atardecer en la playa porque fue muy bonito.\n\n¿Y tú? ¿Qué hiciste en las vacaciones?\n\nUn abrazo,\nAli")
        hideKeyboard()
        let typed = el("spanish-piece").value as? String ?? ""
        XCTAssertTrue(typed.contains("Cada día nadamos") && typed.contains("mi hermano") && typed.contains("Un abrazo,\nAli"), "the piece lost letters as it was typed: \(typed.replacingOccurrences(of: "\n", with: " / "))")
        // the piece is read as it is written: its mistake (compre) is underlined, as in the tutor's box
        let dump = el("esbox")
        var seen = ""
        for _ in 0..<20 {
            if dump.exists { seen = dump.label; if seen.range(of: "box:[1-9]", options: .regularExpression) != nil { break } }
            sleep(1)
        }
        print("UISTEP ESBOX \(seen)")
        shot("pad-spanish-write-underlined")
        XCTAssertTrue(seen.range(of: "box:[1-9]", options: .regularExpression) != nil, "the essay box has no underlines: \(seen)")
        // a sentence stem tapped goes into the piece
        let stem = el("spanish-stem-0-0")
        var down = 0
        while !stem.isHittable && down < 5 { el("spanish-guide-panel").swipeUp(); down += 1 }
        stem.tap()
        sleep(1)
        XCTAssertTrue((el("spanish-piece").value as? String ?? "").contains("¿Qué tal todo?"), "the stem didn't go into the piece")
        shot("pad-spanish-write")
        el("spanish-mark").tap()
        XCTAssertTrue(el("spanish-grade-total").waitForExistence(timeout: 20), "the piece wasn't marked")
        XCTAssertTrue(el("spanish-graded-piece").waitForExistence(timeout: 5), "the marked piece isn't shown with its mistakes")
        sleep(1)
        shot("pad-spanish-marked")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)

        // Text types: the guides, one with its exemplar, Practise with the tutor
        let types = el("spanish-text-types")
        var more = 0
        while !types.isHittable && more < 6 { app.swipeUp(); more += 1 }
        types.tap()
        let guide = el("spanish-guide-correo-informal")
        XCTAssertTrue(guide.waitForExistence(timeout: 10), "the demo's guide isn't listed")
        shot("pad-spanish-types")
        guide.tap()
        XCTAssertTrue(el("spanish-guide-exemplar").waitForExistence(timeout: 10), "the guide has no exemplar")
        sleep(1)
        shot("pad-spanish-guide")
        el("spanish-guide-practise").tap()
        XCTAssertTrue(el("spanish-chat-input").waitForExistence(timeout: 10), "Practise didn't open a chat")
        sleep(4)
        shot("pad-spanish-guide-practise")
        el("spanish-guide-chat-close").tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)

        // Skills
        el("spanish-all-skills").tap()
        sleep(2)
        shot("pad-spanish-skills")
        // a skill with a lesson opens it in Learn (needs a core and a learn.html from a nexus that has learn/spanish)
        let lesson = el("spanish-lesson-verb.imperfecto")
        for _ in 0..<8 where !(lesson.exists && lesson.isHittable) { app.swipeUp(); sleep(1) }
        XCTAssertTrue(lesson.isHittable, "the imperfect has no Lesson button")
        lesson.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the lesson's page didn't open")
        XCTAssertTrue(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'What it is for'")).firstMatch.waitForExistence(timeout: 20), "the imperfect lesson isn't there")
        shot("pad-spanish-lesson")
    }

    /// A practice paper: Claude writes practice prompts (marked Claude's), one picked for each task, the clock, both written in exam
    /// conditions, handed in and marked out of 30.
    func testAPracticePaperOnTheIPad() {
        openSpanish()
        let open = el("spanish-paper-open")
        var down = 0
        while !open.isHittable && down < 6 { app.swipeUp(); down += 1 }
        open.tap()
        XCTAssertTrue(el("spanish-paper-A").waitForExistence(timeout: 10), "the practice paper didn't open")
        if !el("spanish-claudes").exists {
            el("spanish-paper-ask").tap()
            XCTAssertTrue(el("spanish-claudes").waitForExistence(timeout: 15), "Claude's prompts aren't shown as Claude's")
        }
        sleep(1)
        let optA = el("spanish-paper-A").descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'spanish-paper-opt-'")).firstMatch
        let optB = el("spanish-paper-B").descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'spanish-paper-opt-'")).firstMatch
        XCTAssertTrue(optA.waitForExistence(timeout: 5) && optB.waitForExistence(timeout: 5), "a task has no prompt to pick")
        optA.tap()
        var lift = 0
        while !optB.isHittable && lift < 4 { app.swipeUp(); lift += 1 }
        optB.tap()
        sleep(1)
        shot("pad-spanish-paper-pick")
        let start = el("spanish-paper-start")
        lift = 0
        while !start.isHittable && lift < 4 { app.swipeUp(); lift += 1 }
        start.tap()
        XCTAssertTrue(el("spanish-paper-clock").waitForExistence(timeout: 10), "the clock didn't start")
        type("spanish-paper-in-A", "¡Hola Marta!\n\nLa semana pasada fui a la playa con mi familia. Fuimos en coche y nos quedamos en un hotel cerca del mar.\n\nUn abrazo,\nAli")
        hideKeyboard()
        let taskB = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Task B'")).firstMatch
        XCTAssertTrue(taskB.waitForExistence(timeout: 5), "no Task B to switch to")
        taskB.tap()
        // the first tap after the keyboard went was lost once (Dec 22: aimed at the switch, which never showed a press)
        if !el("spanish-paper-in-B").waitForExistence(timeout: 5) { taskB.tap() }
        type("spanish-paper-in-B", "Estimados lectores:\n\nEl centro deportivo de mi ciudad es muy bueno. Hay una piscina grande y clases de yoga.\n\nAli")
        hideKeyboard()
        sleep(1)
        shot("pad-spanish-paper-writing")
        el("spanish-paper-hand").tap()
        XCTAssertTrue(el("spanish-paper-total").waitForExistence(timeout: 25), "the paper wasn't marked")
        XCTAssertTrue(el("spanish-graded-piece").waitForExistence(timeout: 5), "the marked pieces aren't shown")
        sleep(1)
        shot("pad-spanish-paper-marked")
    }

    /// Spanish study sets itself up only in a workstream whose name says Spanish (SpanishAutoSetup), and no … menu offers a
    /// "Set up Spanish study" any more: Physics HL's has none. The gate itself is NexusCore's Spanish.offersSetup (SpanishTests).
    func testSetUpNotOfferedOutsideSpanish() {
        openSpanish()
        // the sidebar's find field and Drop row put Classes at its foot (main, Nov 25): scroll the sidebar to the row, and lift it clear
        // of the footer icons (NewLookTests' reach)
        let phys = app.staticTexts["Physics HL"].firstMatch
        var tries = 0
        while !(phys.exists && phys.isHittable) && tries < 10 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); tries += 1 }
        if phys.exists && phys.frame.maxY > app.windows.firstMatch.frame.maxY - 140 { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
        XCTAssertTrue(phys.waitForExistence(timeout: 5) && phys.isHittable, "can't reach Physics HL in the sidebar")
        phys.tap()
        let more = app.navigationBars.buttons["More"].firstMatch
        if more.waitForExistence(timeout: 5) {
            more.tap()
            sleep(1)
            shot("pad-spanish-setup-menu")
        }
        XCTAssertFalse(app.buttons["Set up Spanish study"].firstMatch.exists, "Physics HL offers Set up Spanish study")
        XCTAssertFalse(app.staticTexts["Spanish study is ready in Physics HL."].exists, "Physics HL got Spanish study")
    }

    /// With my tutor: a session from a prompt's page (the draft carried over), Done, her note on words of the piece, Claude's turn,
    /// Mark it with her notes, and the session in Writing's list.
    /// The tutor's reply reads as a page (Dec 16 2026, his "the tables aren't formatted, it's so cramped"): a heading, a table drawn as
    /// a table (no pipes), steps and a quote, and a quick question as Choices that send the answer when pressed.
    func testTheTutorsReplyAsAPageOnTheIPad() {
        openSpanish()
        let chat = el("spanish-new-chat")
        var lift = 0
        while !(chat.exists && chat.isHittable) && lift < 8 { app.swipeUp(velocity: .slow); lift += 1; sleep(1) }
        XCTAssertTrue(chat.exists, "no New chat")
        chat.tap()
        type("spanish-chat-input", "Give me structures for all three units.")
        // the board tutor's row (Dec 22): Hints only, Try one (nothing to try before a chat has started) and Ask
        let hints = el("spanish-hints"), practise = el("spanish-try-one"), send = el("spanish-ask")
        XCTAssertTrue(send.waitForExistence(timeout: 5), "no Ask")
        XCTAssertFalse(practise.isEnabled, "Try one before there is anything to practise")
        hints.tap()
        XCTAssertEqual(hints.label, "Hints only: on")
        shot("pad-tutor-row")
        hints.tap()
        send.tap()
        let table = el("md-table")
        if !table.waitForExistence(timeout: 25) { shot("pad-tutor-zz-no-table") }
        XCTAssertTrue(table.exists, "the tutor's table isn't drawn as a table")
        let choice = app.buttons["Si tuviera tiempo, viajaría"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 20), "no choices from the tutor")
        XCTAssertFalse(text("| Structure").exists, "pipes left in the tutor's words")
        XCTAssertTrue(text("Six structures").exists, "no heading")
        hideKeyboard()
        sleep(1)
        shot("pad-tutor-page")
        choice.tap()
        XCTAssertTrue(text("Exacto").waitForExistence(timeout: 20), "the choice wasn't sent as the answer")
        sleep(1)
        shot("pad-tutor-choice")
        XCTAssertTrue(practise.isEnabled, "Try one stays off after an answer")
        practise.tap()
        XCTAssertTrue(text("Give me one to try on this.").waitForExistence(timeout: 10), "Try one asked nothing")
    }

    func testATutorSessionOnTheIPad() {
        openSpanish()
        let prompt = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'spanish-prompt-2'")).firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "no prompt")
        var down = 0
        while !prompt.isHittable && down < 6 { app.swipeUp(); down += 1 }
        prompt.tap()
        type("spanish-piece", "¡Hola Marta!")
        hideKeyboard()
        el("spanish-session-start").tap()
        XCTAssertTrue(el("spanish-s-step-1").waitForExistence(timeout: 10), "the tutor session didn't open")
        XCTAssertTrue((el("spanish-s-in").value as? String ?? "").contains("Hola Marta"), "the draft didn't come into the session")
        type("spanish-s-in", "\n\nEl sábado iba a la playa con mi familia y comimos paella. Fue muy divertido.\n\nUn abrazo,\nAli")
        hideKeyboard()
        shot("pad-spanish-session-write")
        el("spanish-s-done").tap()
        XCTAssertTrue(el("spanish-s-text").waitForExistence(timeout: 10), "Done didn't lead to the tutor's step")
        type("spanish-s-on-in", "iba a la playa")
        writeWords("Una vez, ya terminado: fui, no iba", in: "spanish-s-note-in", app)
        hideKeyboard()
        el("spanish-s-add").tap()
        XCTAssertTrue(el("spanish-s-note").waitForExistence(timeout: 5), "her note wasn't added")
        shot("pad-spanish-session-tutor")
        el("spanish-s-tutordone").tap()
        XCTAssertTrue(el("spanish-s-check").waitForExistence(timeout: 10), "Claude's step didn't open")
        sleep(2)
        shot("pad-spanish-session-claude")
        el("spanish-s-mark").tap()
        XCTAssertTrue(el("spanish-grade-total").waitForExistence(timeout: 20), "the session's piece wasn't marked")
        XCTAssertTrue(el("spanish-s-marked").waitForExistence(timeout: 5), "the marking wasn't written back to the session")
        sleep(1)
        shot("pad-spanish-session-marked")
    }
}
