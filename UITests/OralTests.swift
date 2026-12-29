// covers: Sources/Spanish/{OralViews,OralLiveView,OralPracticeView,OralLibrary,SpanishHome,SpanishTextBox,SpanishChatView,SpanishChecker,SpanishDemo}.swift, Sources/Writing/{BoardSpanish,SpanishTools,MarkViews}.swift, NC/{SpanishOral,SpanishOralRun,SpanishBlock,SpanishCheck,SpanishCore,SpanishYAML,Recording}.swift, Sources/Tutor/TutorPanel.swift, Sources/Claude/BackendClaude.swift
import XCTest

/// Spanish › Oral and the board's Spanish underlines on the iPad, with the demo (-NexusSpanishDemo: three past orals in the sample's
/// Spanish class, canned answers in place of Claude, no microphone). The Oral page: the list with its marks, one oral (Claude's marks,
/// what the ears heard), Add a recording made here (it waits for the laptop), the hearing check read line by line and sent. Then a
/// Spanish paragraph typed in a board block is underlined after a pause, and the closed block keeps the marks; and the tutor's
/// message box underlines it too. The screenshots ("pad-oral-…") are kept in the result bundle; the iPad's come out turned a quarter
/// (landscape). Skips itself on the iPhone. Its iPhone twin, OralPhoneTests, is in this file (a *PhoneTests.swift file would start
/// phone-check too), so `[ui-only: OralTests]` runs both.
final class OralTests: XCTestCase {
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
    /// Any element whose label holds the words (a list row's texts are one button's label).
    func text(_ contains: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", contains)).firstMatch }

    /// Scrolls (down, then back up) until the element is on screen.
    func reveal(_ e: XCUIElement, _ what: String) {
        if app.studyShow(e) { return }
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        while !(e.exists && e.isHittable) && swipes < 16 { app.swipeDown(velocity: .slow); swipes += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), "no \(what)")
    }

    /// A row low on the screen can sit under the running timer's pill (the sample data's timer) or the tab bar, and a tap there
    /// opens the timer's task instead (train 2, Dec 5 2026): swipe it up until it is clear of both.
    func clearOfFoot(_ e: XCUIElement) {
        var n = 0
        while n < 4 && e.exists && underFoot(e) { app.swipeUp(velocity: .slow); n += 1 }
    }

    func underFoot(_ e: XCUIElement) -> Bool {
        var top = app.frame.maxY
        let pill = el("timer-pill")
        if pill.exists { top = min(top, pill.frame.minY) }
        let bar = app.tabBars.firstMatch
        if bar.exists { top = min(top, bar.frame.minY) }
        return e.frame.maxY > top - 8
    }

    func launch(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusSpanishDemo"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        if sample.offered(timeout: 2) && sample.isHittable { sample.tap() }
    }

    /// Spanish ab initio's Spanish screen, through its Study page.
    func openSpanish(_ more: [String] = []) {
        launch(more)
        let study = el("sidebar-Study")
        let found = study.waitForExistence(timeout: 20)
        if !found {
            // what the screen shows instead (train 2 run 1: no Study row, no shot)
            shot("pad-oral-no-study-row")
            for b in app.navigationBars.allElementsBoundByIndex { print("UISTEP navbar \(b.identifier)") }
            for c in app.cells.allElementsBoundByIndex.prefix(16) { print("UISTEP cell \(c.identifier) \(c.label)") }
        }
        XCTAssertTrue(found, "no Study row in the sidebar")
        study.tap()
        let page = el("study-page-spanish-ab")
        // the tap on Study can be dropped while the sample data lands (train 2 run 4 stayed on Today): tap until it is selected
        var again = 0
        while !page.waitForExistence(timeout: 3) && !study.isSelected && again < 3 { study.tap(); again += 1 }
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 { app.swipeUp(); down += 1 }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no Spanish ab initio")
        page.tap()
        let link = el("study-spanish")
        // the first tap on the subject can be lost while the list still scrolls: tap it again once
        if !link.waitForExistence(timeout: 10) && page.exists && page.isHittable { page.tap() }
        XCTAssertTrue(link.waitForExistence(timeout: 10), "the Study page has no Spanish link")
        link.tap()
        XCTAssertTrue(el("spanish-sentence").waitForExistence(timeout: 10), "the Spanish screen didn't open")
    }

    func openOral() {
        openSpanish()
        let open = el("spanish-oral")
        reveal(open, "Oral practice card on the Spanish screen")
        shot("pad-oral-spanish-card")
        open.tap()
        XCTAssertTrue(el("oral-row").waitForExistence(timeout: 15), "the Oral page lists no orals")
        sleep(1)
    }

    func testTheOralPage() {
        openOral()
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "oral-row").count, 3, "the demo's three orals aren't listed")
        XCTAssertTrue(el("oral-trend").exists, "no marks over time")
        reveal(text("Formative IO"), "the teacher's oral, listed by its title")
        XCTAssertTrue(text("23/30").exists, "the teacher's mark isn't shown")
        shot("pad-oral-list")

        // one oral: the practice oral Claude marked, with what the ears heard (by its summary: a recording added in an earlier run is newer)
        let practice = text("A clear description of the festival")
        reveal(practice, "the practice oral")
        practice.tap()
        XCTAssertTrue(el("oral-claude").waitForExistence(timeout: 10), "no Claude's marks on the practice oral")
        XCTAssertTrue(text("Claude: 20/30").exists, "Claude's total isn't shown")
        XCTAssertTrue(el("oral-listen").exists, "no listening summary")
        XCTAssertTrue(text("You spoke 62% of the time").exists, "the share of the talk isn't shown")
        shot("pad-oral-one")
        let back = app.navigationBars.buttons["Oral practice"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back to the Oral page")
        back.tap()
        XCTAssertTrue(el("oral-add").waitForExistence(timeout: 10), "not back on the Oral page")

        // Add a recording, made here: it waits for the laptop
        el("oral-add").tap()
        let record = el("oral-i-record")
        XCTAssertTrue(record.waitForExistence(timeout: 10), "no Record it now")
        record.tap()
        let stop = el("oral-i-stop")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the recording didn't start")
        sleep(2)
        shot("pad-oral-add-recording")
        stop.tap()
        XCTAssertTrue(text("Recorded here").waitForExistence(timeout: 5), "the recording isn't named")
        let total = el("oral-i-total")
        reveal(total, "Total field")
        total.tap(); total.typeText("7")
        let max = el("oral-i-max")
        // the Total field's keyboard can cover Max (train 3 runs 4 and 6, iPad landscape): swipe it clear first
        if !max.isHittable { reveal(max, "Max field") }
        max.tap(); max.typeText("10")
        shot("pad-oral-add-form")
        // Max's keyboard can cover Add too (train 4 run 14: no waiting note, the tap missed): bring it clear first
        let add = el("oral-i-add")
        if !add.isHittable { reveal(add, "Add button") }
        add.tap()
        let waiting = el("oral-waiting")
        reveal(waiting, "waiting note")
        XCTAssertTrue(text("Waiting for the laptop").waitForExistence(timeout: 10), "the new recording isn't marked as waiting")
        shot("pad-oral-waiting")

        // the hearing check: every line read, then sent to the laptop
        let row = el("oral-test-row")
        reveal(row, "Hearing check row")
        row.tap()
        for id in ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "control"] {
            let rec = el("oral-t-rec-\(id)")
            reveal(rec, "Record for \(id)")
            clearOfFoot(rec)
            rec.tap()
            let s = el("oral-t-stop")
            // a row near the foot can sit under the tab bar: a missed tap is swiped up and tried once more
            if !s.waitForExistence(timeout: 5) && rec.exists {
                app.swipeUp(velocity: .slow)
                reveal(rec, "Record for \(id)")
                clearOfFoot(rec)
                rec.tap()
            }
            XCTAssertTrue(s.waitForExistence(timeout: 10), "line \(id) didn't start recording")
            if id == "t5" { shot("pad-oral-test-recording") }
            s.tap()
        }
        let send = el("oral-t-send")
        reveal(send, "Send to the laptop")
        XCTAssertTrue(send.isEnabled, "Send isn't on with every line read")
        send.tap()
        let take = el("oral-t-take")
        reveal(take, "the sent take")
        shot("pad-oral-test-sent")
    }

    /// A practice oral with the examiner on the iPad (the demo's two pictures, no microphone, canned questions and marks): a picture
    /// picked, the prep's notes, Part 1, a question in Part 2, Part 3, then marked here and opened.
    func testAPracticeOral() {
        openOral()
        let row = el("oral-practice-row")
        reveal(row, "Practice an oral")
        row.tap()
        let pic = el("oral-practice-pic")
        XCTAssertTrue(pic.waitForExistence(timeout: 15), "no pictures offered")
        shot("pad-oral-practice-setup")
        el("oral-practice-start").tap()
        let notes = el("oral-practice-notes")
        XCTAssertTrue(notes.waitForExistence(timeout: 10), "the prep didn't open")
        notes.tap()
        notes.typeText("- playa, verano\n- familia contenta\n- en mi país")
        shot("pad-oral-practice-prep")
        el("oral-practice-part1").tap()
        let done = el("oral-practice-done")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Part 1 isn't recording")
        shot("pad-oral-practice-part1")
        done.tap()
        let q = el("oral-practice-question")
        XCTAssertTrue(q.waitForExistence(timeout: 30), "the examiner asked nothing in Part 2")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Part 2's answer isn't recording")
        shot("pad-oral-practice-part2")
        el("oral-practice-next").tap()
        XCTAssertTrue(text("Part 3").waitForExistence(timeout: 30), "Part 3 didn't start")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Part 3's answer isn't recording")
        el("oral-practice-next").tap()
        let marked = el("oral-practice-marked")
        XCTAssertTrue(marked.waitForExistence(timeout: 90), "the oral wasn't marked")
        // the demo presses on at once, so the presentation is under 30 s: Nexus caps B1 at 2 (8 + 2 + 4 + 4)
        XCTAssertTrue(text("Marked: 18/30").exists, "the marks' total isn't shown")
        shot("pad-oral-practice-marked")
        el("oral-practice-open").tap()
        XCTAssertTrue(el("oral-claude").waitForExistence(timeout: 10), "the marked oral didn't open with Claude's marks")
        XCTAssertTrue(el("oral-feedback").exists, "no link to Claude's feedback")
        shot("pad-oral-practice-detail")
    }

    /// Speak live: a typed piece checked by the backend here (the demo's Haiku), its mistake shown; the next piece puts it right.
    func testSpeakLive() {
        openOral()
        el("oral-live").tap()
        let input = el("oral-live-in")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "Speak live didn't open")
        XCTAssertTrue(el("oral-live-speak").exists, "no Speak button")
        XCTAssertTrue(el("oral-live-keep").exists, "no Keep listening button")
        input.tap()
        input.typeText("Yo es de India")
        el("oral-live-check").tap()
        XCTAssertTrue(el("oral-live-mark").waitForExistence(timeout: 20), "the piece's mistake isn't shown")
        sleep(1)
        shot("pad-oral-live-mark")
        input.tap()
        input.typeText("Perdón, yo soy de India")
        el("oral-live-check").tap()
        XCTAssertTrue(el("oral-live-fixed").waitForExistence(timeout: 20), "the mistake put right isn't marked fixed")
        XCTAssertTrue(el("oral-live-row").waitForExistence(timeout: 10), "the session isn't listed")
        sleep(1)
        shot("pad-oral-live-fixed")
    }

    /// A Spanish paragraph in a board block: underlined a moment after the typing stops, and the closed block keeps them.
    func testBoardUnderlines() {
        launch(["-debug.blockDump", "YES"])
        let make = app.buttons["New notebook…"]
        var tries = 0
        while !make.isHittable && tries < 6 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        XCTAssertTrue(make.waitForExistence(timeout: 10), "no New notebook… row")
        make.tap()
        var alert = app.alerts.firstMatch
        // train 5 run 1 (slow simulator): the first tap didn't open the name alert: tap once more
        if !alert.waitForExistence(timeout: 5) { make.tap() }
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "New notebook… opened no name alert")
        // train 3 run 3: the typing came before the field had the keyboard and the notebook was made with no name: tap it first
        let name = alert.textFields.firstMatch
        name.tap()
        name.typeText("Español")
        if !(((name.value as? String) ?? "").contains("Espa")) { sleep(1); name.tap(); name.typeText("Español") }
        alert.buttons["Make"].tap()
        // above the fold once the sidebar was scrolled to New notebook…: scroll back up to it (as TutorPanelTests.openBoard)
        let nb = app.staticTexts["Español"].firstMatch
        var ups = 0
        while !nb.waitForExistence(timeout: ups == 0 ? 6 : 2) && ups < 5 { app.collectionViews.firstMatch.swipeDown(); ups += 1 }
        XCTAssertTrue(nb.exists, "the new notebook isn't in the sidebar")
        nb.tap()
        let new = app.buttons["New"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        app.buttons["Blank board"].firstMatch.tap()
        alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Mis vacaciones")
        alert.buttons["Make"].tap()
        XCTAssertTrue(app.buttons["Insert"].firstMatch.waitForExistence(timeout: 15), "the board didn't open")

        let tool = app.buttons["Text"].firstMatch
        XCTAssertTrue(tool.waitForExistence(timeout: 10), "no Text tool")
        tool.tap()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.28)).tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 15), "the block didn't open")
        sleep(2)
        web.tap()
        app.typeText("Ayer yo voy a la playa con mi amigos y comi un helado.")
        // the checker reads the paragraph after a pause; the demo answers at once
        let dump = el("esdump")
        var open = ""
        for _ in 0..<20 {
            if dump.exists { open = dump.label; if open.contains("checks:") && !open.contains("checks:0") { break } }
            sleep(1)
        }
        print("UISTEP ESDUMP open \(open)")
        sleep(1)
        shot("pad-board-spanish-open")
        app.buttons["Done"].firstMatch.tap()
        sleep(2)
        shot("pad-board-spanish-closed")
        let closed = dump.exists ? dump.label : ""
        print("UISTEP ESDUMP closed \(closed)")
        XCTAssertFalse(open.contains("checks:0") || open.isEmpty, "the paragraph was never read: \(open)")
        XCTAssertTrue(closed.range(of: "closed:[1-9]", options: .regularExpression) != nil, "the closed block has no underlines: \(closed)")
    }

    /// The tutor's message box: a Spanish sentence typed there is underlined after a pause, as on a board (not sent).
    func testTutorBoxUnderlines() {
        openSpanish(["-debug.blockDump", "YES"])
        let chat = el("spanish-new-chat")
        reveal(chat, "New chat")
        chat.tap()
        let box = el("spanish-chat-input")
        XCTAssertTrue(box.waitForExistence(timeout: 15), "the chat has no message box")
        box.tap()
        box.typeText("Ayer yo voy a la playa con mi amigos y comi un helado.")
        let dump = el("esbox")
        var seen = ""
        for _ in 0..<20 {
            if dump.exists { seen = dump.label; if seen.range(of: "box:[1-9]", options: .regularExpression) != nil { break } }
            sleep(1)
        }
        print("UISTEP ESBOX \(seen)")
        shot("pad-tutor-box-underlined")
        XCTAssertTrue(seen.range(of: "box:[1-9]", options: .regularExpression) != nil, "the message box has no underlines: \(seen)")
    }
}


/// Spanish › Oral on the iPhone, with the demo (-NexusSpanishDemo: three past orals in the sample's Spanish class, canned answers in
/// place of Claude, no microphone): the list with its marks, one oral, Add a recording made here (it waits for the laptop), the
/// hearing check read line by line and sent; the tutor's message box underlining a Spanish sentence. The board's underlines are in OralTests. The screenshots ("phone-oral-…") are
/// kept in the result bundle. Skips itself on the iPad.
final class OralPhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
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
    /// Any element whose label holds the words (a list row's texts are one button's label).
    func text(_ contains: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", contains)).firstMatch }

    /// Scrolls (down, then back up) until the element is on screen.
    func reveal(_ e: XCUIElement, _ what: String) {
        if app.studyShow(e) { return }
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        while !(e.exists && e.isHittable) && swipes < 16 { app.swipeDown(velocity: .slow); swipes += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), "no \(what)")
    }

    /// A row low on the screen can sit under the running timer's pill (the sample data's timer) or the tab bar, and a tap there
    /// opens the timer's task instead (train 2, Dec 5 2026): swipe it up until it is clear of both.
    func clearOfFoot(_ e: XCUIElement) {
        var n = 0
        while n < 4 && e.exists && underFoot(e) { app.swipeUp(velocity: .slow); n += 1 }
    }

    func underFoot(_ e: XCUIElement) -> Bool {
        var top = app.frame.maxY
        let pill = el("timer-pill")
        if pill.exists { top = min(top, pill.frame.minY) }
        let bar = app.tabBars.firstMatch
        if bar.exists { top = min(top, bar.frame.minY) }
        return e.frame.maxY > top - 8
    }

    func launch(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusSpanishDemo"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        if sample.offered(timeout: 2) && sample.isHittable { sample.tap() }
    }

    /// Spanish ab initio's Spanish screen, through its Study page.
    func openSpanish(_ more: [String] = []) {
        launch(more)
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        // a tap while the sample data is still landing can be dropped (the app stayed on Today, train 1): tap until it's selected
        var taps = 0
        repeat { more.tap(); sleep(1); taps += 1 } while !more.isSelected && taps < 4
        let study = el("sidebar-Study")
        var tries = 0
        while !study.waitForExistence(timeout: 2) && tries < 8 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(study.waitForExistence(timeout: 10), "no Study row in More")
        study.tap()
        let page = el("study-page-spanish-ab")
        var down = 0
        while !page.waitForExistence(timeout: 3) && down < 6 { app.swipeUp(); down += 1 }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Study has no Spanish ab initio")
        page.tap()
        let link = el("study-spanish")
        // the first tap on the subject can be lost while the list still scrolls: tap it again once
        if !link.waitForExistence(timeout: 10) && page.exists && page.isHittable { page.tap() }
        XCTAssertTrue(link.waitForExistence(timeout: 10), "the Study page has no Spanish link")
        link.tap()
        XCTAssertTrue(el("spanish-sentence").waitForExistence(timeout: 10), "the Spanish screen didn't open")
    }

    func openOral() {
        openSpanish()
        let open = el("spanish-go-Oral practice")
        reveal(open, "Oral practice row")
        shot("phone-oral-spanish-row")
        open.tap()
        XCTAssertTrue(el("oral-row").waitForExistence(timeout: 15), "the Oral page lists no orals")
        sleep(1)
    }

    func testTheOralPage() {
        openOral()
        // (the iPhone shows two under Practice an oral and the other rows; Formative IO, the third, is found below)
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "oral-row").count, 2, "the demo's orals aren't listed")
        XCTAssertTrue(el("oral-trend").exists, "no marks over time")
        reveal(text("Formative IO"), "the teacher's oral, listed by its title")
        XCTAssertTrue(text("23/30").exists, "the teacher's mark isn't shown")
        shot("phone-oral-list")

        // one oral: the practice oral Claude marked, with what the ears heard (by its summary: a recording added in an earlier run is newer)
        let practice = text("A clear description of the festival")
        reveal(practice, "the practice oral")
        practice.tap()
        XCTAssertTrue(el("oral-claude").waitForExistence(timeout: 10), "no Claude's marks on the practice oral")
        XCTAssertTrue(text("Claude: 20/30").exists, "Claude's total isn't shown")
        XCTAssertTrue(el("oral-listen").exists, "no listening summary")
        XCTAssertTrue(text("You spoke 62% of the time").exists, "the share of the talk isn't shown")
        shot("phone-oral-one")
        let back = app.navigationBars.buttons["Oral practice"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back to the Oral page")
        back.tap()
        XCTAssertTrue(el("oral-add").waitForExistence(timeout: 10), "not back on the Oral page")

        // Add a recording, made here: it waits for the laptop
        el("oral-add").tap()
        let record = el("oral-i-record")
        XCTAssertTrue(record.waitForExistence(timeout: 10), "no Record it now")
        record.tap()
        let stop = el("oral-i-stop")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the recording didn't start")
        sleep(2)
        shot("phone-oral-add-recording")
        stop.tap()
        XCTAssertTrue(text("Recorded here").waitForExistence(timeout: 5), "the recording isn't named")
        let total = el("oral-i-total")
        reveal(total, "Total field")
        total.tap(); total.typeText("7")
        let max = el("oral-i-max")
        // the Total field's keyboard can cover Max (train 3 runs 4 and 6, iPad landscape): swipe it clear first
        if !max.isHittable { reveal(max, "Max field") }
        max.tap(); max.typeText("10")
        shot("phone-oral-add-form")
        // Max's keyboard can cover Add too (train 4 run 14: no waiting note, the tap missed): bring it clear first
        let add = el("oral-i-add")
        if !add.isHittable { reveal(add, "Add button") }
        add.tap()
        let waiting = el("oral-waiting")
        reveal(waiting, "waiting note")
        XCTAssertTrue(text("Waiting for the laptop").waitForExistence(timeout: 10), "the new recording isn't marked as waiting")
        shot("phone-oral-waiting")

        // the hearing check: every line read, then sent to the laptop
        let row = el("oral-test-row")
        reveal(row, "Hearing check row")
        row.tap()
        for id in ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "control"] {
            let rec = el("oral-t-rec-\(id)")
            reveal(rec, "Record for \(id)")
            clearOfFoot(rec)
            rec.tap()
            let s = el("oral-t-stop")
            // a row near the foot can sit under the tab bar: a missed tap is swiped up and tried once more
            if !s.waitForExistence(timeout: 5) && rec.exists {
                app.swipeUp(velocity: .slow)
                reveal(rec, "Record for \(id)")
                clearOfFoot(rec)
                rec.tap()
            }
            XCTAssertTrue(s.waitForExistence(timeout: 10), "line \(id) didn't start recording")
            if id == "t5" { shot("phone-oral-test-recording") }
            s.tap()
        }
        let send = el("oral-t-send")
        reveal(send, "Send to the laptop")
        XCTAssertTrue(send.isEnabled, "Send isn't on with every line read")
        send.tap()
        let take = el("oral-t-take")
        reveal(take, "the sent take")
        shot("phone-oral-test-sent")
    }

    /// A practice oral on the iPhone: a conversation (Parts 2 and 3), marked here.
    func testAPracticeOral() {
        openOral()
        let row = el("oral-practice-row")
        reveal(row, "Practice an oral")
        row.tap()
        let kind = el("oral-practice-kind")
        XCTAssertTrue(kind.waitForExistence(timeout: 15), "the practice oral didn't open")
        app.segmentedControls.buttons["Conversation"].firstMatch.tap()
        shot("phone-oral-practice-setup")
        el("oral-practice-start").tap()
        let done = el("oral-practice-done")
        XCTAssertTrue(el("oral-practice-question").waitForExistence(timeout: 30), "the examiner asked nothing")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "the answer isn't recording")
        shot("phone-oral-practice-part2")
        done.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 30), "no next question")
        el("oral-practice-next").tap()
        XCTAssertTrue(text("Part 3").waitForExistence(timeout: 30), "Part 3 didn't start")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Part 3's answer isn't recording")
        el("oral-practice-next").tap()
        XCTAssertTrue(el("oral-practice-marked").waitForExistence(timeout: 90), "the conversation wasn't marked")
        XCTAssertTrue(text("Marked: 16/24").exists, "the conversation's total isn't shown")
        shot("phone-oral-practice-marked")
    }

    /// The tutor's message box: a Spanish sentence typed there is underlined after a pause, as on a board (not sent).
    func testTutorBoxUnderlines() {
        openSpanish(["-debug.blockDump", "YES"])
        let chat = el("spanish-new-chat")
        reveal(chat, "New chat")
        chat.tap()
        let box = el("spanish-chat-input")
        XCTAssertTrue(box.waitForExistence(timeout: 15), "the chat has no message box")
        box.tap()
        box.typeText("Ayer yo voy a la playa con mi amigos y comi un helado.")
        let dump = el("esbox")
        var seen = ""
        for _ in 0..<20 {
            if dump.exists { seen = dump.label; if seen.range(of: "box:[1-9]", options: .regularExpression) != nil { break } }
            sleep(1)
        }
        print("UISTEP ESBOX \(seen)")
        shot("phone-tutor-box-underlined")
        XCTAssertTrue(seen.range(of: "box:[1-9]", options: .regularExpression) != nil, "the message box has no underlines: \(seen)")
    }
}
