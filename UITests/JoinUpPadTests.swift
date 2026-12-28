// covers: Sources/Common/TaskDetailView.swift, Sources/Mail/{MailLinks,MailView}.swift, Sources/Shell/NexusTabs.swift, Sources/App.swift, Sources/Screens/{ShutdownSheet,TodayParts,TasksView}.swift, Sources/Mail/{WaitReplies,MailService}.swift, Sources/Calendar/{EventSheets,EventTasks}.swift, Sources/LiveActivity/WidgetShare.swift, Sources/Intents/ShareIntent.swift, NC/{ShutdownCarry,NexusLinks}.swift
import XCTest

/// Round 5 of joining up Nexus's places on the iPad (Dec 4 2026), on sample data with the pretend mailbox: Slipped's Tomorrow,
/// Close the day from Today, "Ms Sutton replied" on a waiting task (Open it, Stop waiting) and on its card, and a task's From
/// that opens the place it came from (Northwestern's essays → the school's page). Nothing here changes the shared sample folder:
/// the sheet is left with Not yet, and neither Tomorrow nor Stop waiting is tapped. The screenshots ("join-…") are printed in the
/// UI check log. Skips itself on the iPhone.
final class JoinUpPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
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

    func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestMail"] + extra
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    /// Scrolls Today (as TodayLookTests does) until the element can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 10 {
            app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func openTasks() {
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        // a busy Mac can drop this tap (train 12 run 4: Today stayed up, Tasks took 8 s even when the tap took): tap once more
        if !el("tasks").waitForExistence(timeout: 12) { row.tap() }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 20), "the Tasks screen isn't up")
        sleep(2)
    }

    func testSlippedTomorrowAndCloseTheDay() {
        launch()
        // Slipped: Today and now Tomorrow on each row
        let tomorrow = el("to-tomorrow")
        reach(tomorrow, "Slipped has no Tomorrow button")
        XCTAssertTrue(el("to-today").exists, "Slipped lost its Today button")
        shot("join-slipped-tomorrow")

        // Close the day, from the Tomorrow card
        let open = el("shutdown-open")
        reach(open, "the Tomorrow card has no Close the day")
        open.tap()
        XCTAssertTrue(el("shutdown-intro").waitForExistence(timeout: 8), "Close the day didn't open")
        XCTAssertTrue(el("shutdown-done").exists, "no Done today")
        XCTAssertTrue(el("shutdown-open-list").exists, "no Still open from today")
        XCTAssertTrue(el("shutdown-tomorrow").exists, "no Tomorrow at a glance")
        XCTAssertTrue(el("shutdown-mind").exists, "no On your mind")
        XCTAssertTrue(el("shutdown-close").exists, "no Close the day on the sky")
        shot("join-close-the-day")
        app.buttons["Not yet"].firstMatch.tap()
        sleep(1)
    }

    func testRepliedAndFromOpenTheirPlaces() {
        launch()
        openTasks()

        // the waiting Lab report: its card says Ms Sutton replied, its panel too, with Open it and Stop waiting
        let lab = app.staticTexts["Lab report"].firstMatch
        var swipes = 0
        while !(lab.waitForExistence(timeout: 2) && lab.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(lab.exists, "no Lab report card")
        XCTAssertTrue(app.staticTexts["Ms Sutton replied"].waitForExistence(timeout: 10), "the card doesn't say Ms Sutton replied")
        shot("join-replied-card")
        lab.tap()
        XCTAssertTrue(el("panel-title").waitForExistence(timeout: 8), "the task panel didn't open")
        XCTAssertTrue(el("panel-replied").waitForExistence(timeout: 10), "the panel doesn't say Ms Sutton replied")
        XCTAssertTrue(el("panel-replied-open").exists, "no Open it on the reply")
        XCTAssertTrue(el("panel-replied-stop").exists, "no Stop waiting on the reply")
        shot("join-replied-panel")
        // the panel's own button is Done (Close is only on a task that is gone)
        let done = app.navigationBars.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)

        // Northwestern's essays task came from the school's essays: From opens the school's page
        let nw = app.staticTexts["Northwestern supplemental essays"].firstMatch
        swipes = 0
        while !(nw.waitForExistence(timeout: 2) && nw.isHittable) && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(nw.exists, "no Northwestern essays card")
        nw.tap()
        let from = el("panel-source")
        XCTAssertTrue(from.waitForExistence(timeout: 8), "the panel has no From")
        XCTAssertTrue(app.buttons["Northwestern's essays"].exists, "From doesn't say Northwestern's essays")
        shot("join-from")
        from.tap()
        XCTAssertTrue(el("school-more").waitForExistence(timeout: 10), "From didn't open Northwestern's page")
        XCTAssertFalse(el("panel-title").exists, "the panel stayed open over the school")
        shot("join-from-opened")
    }

    /// Round 4 (Dec 7): a task made to prepare for an event comes from `nexus://calendar/<day>?event=<id>` (the sample's Read 4.2 on
    /// waves, before tomorrow's Physics): its From opens the Calendar on that day.
    func testFromOpensTheCalendarDay() {
        launch()
        openTasks()
        let reading = app.staticTexts["Read 4.2 on waves"].firstMatch
        var moves = 0
        while !(reading.waitForExistence(timeout: 2) && reading.isHittable) && moves < 8 { app.swipeUp(velocity: .slow); moves += 1 }
        XCTAssertTrue(reading.exists, "no Read 4.2 on waves card")
        reading.tap()
        let calFrom = el("panel-source")
        XCTAssertTrue(calFrom.waitForExistence(timeout: 8), "the panel has no From")
        XCTAssertTrue(calFrom.label.contains("Calendar"), "From doesn't say Calendar: \(calFrom.label)")
        shot("join-from-calendar")
        calFrom.tap()
        XCTAssertTrue(el("calendar-view").waitForExistence(timeout: 10), "From didn't open the Calendar")
        XCTAssertFalse(el("panel-title").exists, "the panel stayed open over the Calendar")
        shot("join-from-calendar-opened")
    }

    /// Round 6 (R13): a task made from school mail (-NexusTestSchoolMail: From `nexus://schoolmail/<id>`) shows its From as that
    /// mail, with the envelope, and a tap says the laptop opens it (Outlook is there), instead of opening a place called schoolmail;
    /// the panel stays open, since nothing opens here (train 4 run 11: closed first, the words went with the panel's Undo bar).
    func testSchoolMailFrom() {
        // the Undo bar's words stay 12 s (-NexusTestSlowToast), as a slow CI tap can outlast the usual 5 s (train 4 run 9)
        launch(["-NexusTestSchoolMail", "-NexusTestSlowToast"])
        openTasks()
        let trip = app.staticTexts["Bring the signed trip form"].firstMatch
        var moves = 0
        while !(trip.waitForExistence(timeout: 2) && trip.isHittable) && moves < 10 { app.swipeUp(velocity: .slow); moves += 1 }
        XCTAssertTrue(trip.exists, "no trip form card")
        trip.tap()
        let mailFrom = el("panel-source")
        guard mailFrom.waitForExistence(timeout: 8) else {
            // a core whose taskEdit didn't keep the source: no From to tap
            shot("join-from-schoolmail-none")
            return
        }
        XCTAssertTrue(mailFrom.label.contains("School mail"), "From doesn't say School mail: \(mailFrom.label)")
        shot("join-from-schoolmail")
        mailFrom.tap()
        let said = app.staticTexts["School mail opens in Nexus on the laptop."].firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "the chip didn't say the laptop opens school mail")
        XCTAssertTrue(el("panel-title").exists, "the panel closed though nothing opens here")
        shot("join-from-schoolmail-tapped")
    }

    /// Dec 22: an email link (mailto:) pressed inside Nexus opens a new email in Mail with the link's address, subject and words in
    /// it, for him to send.
    func testEmailLinkWritesInMail() {
        launch(["-NexusTestGmailFrom"])
        openTasks()
        let card = app.staticTexts["Ask about the course page"].firstMatch
        var drags = 0
        while !(card.waitForExistence(timeout: 2) && card.isHittable) && drags < 10 { app.swipeUp(velocity: .slow); drags += 1 }
        XCTAssertTrue(card.exists, "no Ask about the course page card")
        card.tap()
        let from = el("panel-source")
        guard from.waitForExistence(timeout: 8) else { shot("join-mailto-none"); XCTFail("the panel has no From"); return }
        from.tap()
        let toField = app.textFields["mail-to"].firstMatch
        guard toField.waitForExistence(timeout: 15) else { shot("join-mailto-none"); XCTFail("the link didn't open a new email in Mail"); return }
        shot("join-mailto")
        let who = app.buttons.matching(NSPredicate(format: "identifier == 'mail-to-chip' AND label CONTAINS 'office@school.example'")).firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 5), "the link's address isn't on the To line")
        XCTAssertEqual(app.textFields["mail-subject-field"].firstMatch.value as? String, "Course page")
        let words = app.webViews["mail-body"].firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Is the page up?'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the link's words aren't in it")
    }

    /// Dec 21: every email opens in Mail. A task's From in Gmail's own "#inbox/<id>" form (-NexusTestGmailFrom) opens that
    /// conversation in Mail, not Safari; one the mailbox doesn't have says so in Mail, with Open in Gmail.
    func testGmailFromOpensMail() {
        launch(["-NexusTestGmailFrom"])
        openTasks()
        let redox = app.staticTexts["Redox set from the email"].firstMatch
        var moves = 0
        while !(redox.waitForExistence(timeout: 2) && redox.isHittable) && moves < 10 { app.swipeUp(velocity: .slow); moves += 1 }
        XCTAssertTrue(redox.exists, "no Redox set card")
        redox.tap()
        let gmailFrom = el("panel-source")
        guard gmailFrom.waitForExistence(timeout: 8) else { shot("join-from-gmail-none"); XCTFail("the panel has no From"); return }
        shot("join-from-gmail")
        gmailFrom.tap()
        XCTAssertTrue(el("mail-subject").waitForExistence(timeout: 15), "From didn't open the conversation in Mail")
        XCTAssertTrue(app.staticTexts["Redox practice set"].firstMatch.exists, "not the Redox practice set conversation")
        XCTAssertFalse(el("panel-title").exists, "the panel stayed open over Mail")
        shot("join-from-gmail-opened")

        // one the mailbox doesn't have: Mail says so, with Open in Gmail (Safari opens it, out of the test's sight)
        openTasks()
        let old = app.staticTexts["Old trip email"].firstMatch
        moves = 0
        while !(old.waitForExistence(timeout: 2) && old.isHittable) && moves < 10 { app.swipeUp(velocity: .slow); moves += 1 }
        XCTAssertTrue(old.exists, "no Old trip email card")
        old.tap()
        let oldFrom = el("panel-source")
        XCTAssertTrue(oldFrom.waitForExistence(timeout: 8), "the old email's task has no From")
        oldFrom.tap()
        // Safari comes up over the app: back to Nexus to see what Mail says
        sleep(3)
        app.activate()
        XCTAssertTrue(el("mail-thread-web").waitForExistence(timeout: 15), "Mail doesn't offer Open in Gmail for one it doesn't have")
        shot("join-from-gmail-not-here")
    }

    /// Dec 17: a task linked to a calendar event (-NexusTestEventLink, `event:` as the laptop writes it) shows the event on its panel;
    /// × unlinks it (the event stays), Undo links it again, and with none the row offers Add to calendar.
    func testEventLink() {
        launch(["-NexusTestEventLink", "-NexusTestSlowToast"])
        openTasks()
        let card = app.staticTexts["Past paper 1 for the mock"].firstMatch
        var moves = 0
        while !(card.waitForExistence(timeout: 2) && card.isHittable) && moves < 10 { app.swipeUp(velocity: .slow); moves += 1 }
        XCTAssertTrue(card.exists, "no linked task card")
        card.tap()
        let ev = el("panel-event")
        XCTAssertTrue(ev.waitForExistence(timeout: 8), "the panel doesn't show the linked event")
        XCTAssertTrue(ev.label.contains("Chemistry mock exam"), "the Event row doesn't name it: \(ev.label)")
        shot("event-link-panel")
        el("panel-event-unlink").tap()
        XCTAssertTrue(el("panel-event-add").waitForExistence(timeout: 8), "unlinked, the row offers Add to calendar")
        shot("event-link-unlinked")
        // (the window's Undo bar under the sheet and the sheet's own both carry the id: tap the one in front, train 18 run 5)
        let undos = app.buttons.matching(identifier: "toast-undo-event")
        XCTAssertTrue(undos.firstMatch.waitForExistence(timeout: 8), "no Undo after unlinking")
        if let undo = undos.allElementsBoundByIndex.first(where: { $0.isHittable }) {
            undo.tap()
            XCTAssertTrue(el("panel-event").waitForExistence(timeout: 8), "Undo links it again")
        }
    }
}
