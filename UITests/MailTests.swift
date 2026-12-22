// covers: Sources/Mail/**, NC/MailBox.swift, NC/MailPeople.swift, NC/MailTimes.swift
import XCTest
import UIKit

/// Mail on the iPad (this class) and the iPhone (MailPhoneTests), with the pretend mailbox (-NexusTestMail, Sources/Mail/MailService.swift
/// MailFake) standing in for the hub: the sidebar's Mail, the Inbox with who wrote and what is unread, Claude Duet's Needs reply and its
/// draft with Finish and send, a reply to all that leaves me out, and Send; Claude's line and suggestions (Add, Dismiss, Suggest), Duet's
/// other lists, and Home's Needs reply (mail and WhatsApp). "mail-…" / "phone-mail-…" screenshots are in ui-check's log.
class MailTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    /// `tab`: the Inbox tab Mail opens on (the older cases look at the whole Inbox: All; Mail's own default is Important)
    func launch(_ extra: [String] = [], tab: String? = "all") {
        // (a setting given as an argument is what the app reads whatever it writes: nil for a test that changes the tab)
        app.launchArguments = ["-NexusTestMail"] + (tab.map { ["-nexus-mail-tab-2", $0] } ?? []) + extra
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
    }

    /// someone on a To, Cc or Bcc line, by their address
    func chip(_ line: String, _ addr: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", line + "-chip", ", " + addr)).firstMatch
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The sidebar's Mail row (under More on the iPhone), opened.
    func openMail() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        var row = app.buttons["sidebar-mail"].firstMatch
        if !row.waitForExistence(timeout: 15) { row = app.buttons["Mail"].firstMatch }
        // the iPhone's More list is a table, the iPad's sidebar a collection view; swipe whichever is there
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Mail row in the sidebar")
        row.tap()
    }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testMail() {
        launch()
        openMail()
        let meeting = element("mail-row-t1")
        XCTAssertTrue(meeting.waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        XCTAssertTrue(element("mail-row-t3").exists, "the class mail isn't in the Inbox")
        XCTAssertFalse(element("mail-row-t4").exists, "sent mail shows in the Inbox")
        sleep(1)
        shot("mail-1-inbox")

        // Duet's list
        let duet = element("mail-view-flagged")
        XCTAssertTrue(duet.exists, "no Needs reply")
        duet.tap()
        XCTAssertTrue(meeting.waitForExistence(timeout: 10), "Needs reply doesn't list the meeting mail")
        XCTAssertFalse(element("mail-row-t3").exists, "Needs reply lists the class mail")

        // the conversation: Duet's label and its draft
        meeting.tap()
        XCTAssertTrue(element("mail-subject").waitForExistence(timeout: 15), "the conversation didn't open")
        XCTAssertTrue(element("mail-flagged").exists, "Duet's label doesn't show")
        // by its id, or by its words (a card's own id once hid the button's on the runner)
        let finish = element("mail-finish-draft").exists ? element("mail-finish-draft") : app.buttons["Finish and send"].firstMatch
        // swipe on the reader's own scroll view (Claude's card above the messages pushes the draft lower)
        let reader = element("mail-thread")
        var swipes = 0
        while !(finish.exists && finish.isHittable) && swipes < 6 { reader.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(element("mail-finish-draft").exists || app.buttons["Finish and send"].exists, "Duet's draft has no Finish and send")
        shot("mail-2-reading")

        // reply to all: everyone but me
        let all = element("mail-reply-all")
        swipes = 0
        while !(all.exists && all.isHittable) && swipes < 8 { reader.swipeDown(velocity: .slow); swipes += 1 }
        all.tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 10), "the composer didn't open")
        XCTAssertTrue(chip("mail-to", "office@doshi.example").exists, "To isn't the sender")
        XCTAssertTrue(chip("mail-cc", "umaima@example.com").exists && !chip("mail-cc", "me@example.com").exists, "Cc isn't everyone but me")
        let body = app.textViews["mail-body"].firstMatch
        body.tap()
        body.typeText("We will be there at 5.")
        shot("mail-3-reply-all")
        app.buttons["mail-send"].firstMatch.tap()
        var waits = 0
        while to.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(to.exists, "the composer is still open after Send")
        // answered: Duet's label came off
        XCTAssertTrue(element("mail-thread").waitForExistence(timeout: 10), "back on the conversation")
        waits = 0
        while element("mail-flagged").exists && waits < 40 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-flagged").exists, "Needs reply is still on after the reply")
        shot("mail-4-sent")

        // Make a task (the laptop's): the box starts as "Reply to <who>: <subject>", the email's deadline in it when it names one
        let more = element("mail-more")
        swipes = 0
        while !(more.exists && more.isHittable) && swipes < 8 { reader.swipeDown(velocity: .slow); swipes += 1 }
        more.tap()
        let makeTask = app.buttons["mail-task"].firstMatch
        XCTAssertTrue(makeTask.waitForExistence(timeout: 5), "the More menu has no Make a task")
        makeTask.tap()
        let box = app.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5), "Make a task has no box")
        let line = box.value as? String ?? ""
        XCTAssertTrue(line.hasPrefix("Reply to "), "the task line: \(line)")
        shot("mail-4b-make-task")
        app.alerts.firstMatch.buttons["Add the task"].firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5), "the box stays up after Add")
    }

    /// Search: the tap filters are Gmail's search words; a saved search lands in the data folder (mail/searches.yaml) and shows with the lists.
    func testMailSearch() {
        launch()
        openMail()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        let unread = element("mail-chip-unread")
        XCTAssertTrue(unread.waitForExistence(timeout: 10), "no Unread filter")
        unread.tap()
        var waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "Unread still lists the read meeting mail")
        XCTAssertTrue(element("mail-row-t3").exists && element("mail-row-t2").exists, "Unread lost the unread mail")
        element("mail-chip-files").tap()
        waits = 0
        while element("mail-row-t2").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t2").exists, "Attachments still lists the newsletter")
        XCTAssertTrue(element("mail-row-t3").exists, "Attachments lost the class mail")
        sleep(1)
        shot("mail-6-filters")

        // save it
        let save = element("mail-save-search")
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no Save search")
        save.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no name box")
        field.tap()
        field.typeText("Class files")
        app.alerts.buttons["Save"].firstMatch.tap()
        let saved = element("mail-saved")
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "the saved search doesn't show with the lists")
        XCTAssertTrue(element("mail-unsave").waitForExistence(timeout: 5), "the search doesn't show as saved")
        // back to the Inbox, then the saved search again
        element("mail-view-inbox").tap()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the Inbox didn't come back")
        saved.tap()
        waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "the saved search didn't run")
        XCTAssertTrue(element("mail-row-t3").exists, "the saved search lost the class mail")
        sleep(1)
        shot("mail-7-saved-search")
        element("mail-unsave").tap()
        waits = 0
        while saved.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(saved.exists, "the saved search is still there after removing it")
    }

    /// A list chip along the top (they scroll sideways): dragged into view, then tapped. The drag is by screen points across
    /// the chips that are on screen now, toward the wanted one by the chips' order (a chip mid-scroll can be "hittable" with an
    /// empty frame, so no element is swiped).
    func tapView(_ id: String, among: String = "mail-view-") {
        let chip = element(id)
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "no \(id)")
        var drags = 0
        while !chip.isHittable && drags < 10 {
            let chips: [XCUIElement] = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", among)).allElementsBoundByIndex
            var ids: [String] = []
            var lo: CGFloat = .greatestFiniteMagnitude
            var hi: CGFloat = 0
            var y: CGFloat = 0
            var seen = -1
            for (i, c) in chips.enumerated() {
                ids.append(c.identifier)
                let f: CGRect = c.frame
                if f.isEmpty || !c.isHittable { continue }
                if seen < 0 { seen = i }
                lo = min(lo, f.minX)
                hi = max(hi, f.maxX)
                y = f.midY
            }
            guard seen >= 0, let want = ids.firstIndex(of: id) else { break }
            let origin: XCUICoordinate = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            // well in from the screen's edges: a drag from the iPhone's left edge goes back a page
            let right: XCUICoordinate = origin.withOffset(CGVector(dx: min(hi - 10, app.frame.width - 50), dy: y))
            let left: XCUICoordinate = origin.withOffset(CGVector(dx: max(lo + 10, 50), dy: y))
            if want > seen { right.press(forDuration: 0.05, thenDragTo: left) } else { left.press(forDuration: 0.05, thenDragTo: right) }
            usleep(400_000)
            drags += 1
        }
        // a chip half under the iPad's sidebar counts as hittable, and a tap at its middle misses: back into sight
        let edge: CGFloat = phone ? 0 : app.collectionViews["Sidebar"].firstMatch.frame.maxX
        if chip.frame.minX < edge {
            let from = chip.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 30, dy: 0))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: edge - chip.frame.minX + 40, dy: 0)))
            sleep(1)
        }
        chip.tap()
    }

    /// A button whose words start so (a confirmation dialog's or a menu's).
    func button(startingWith words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    /// Round 3 through the G14: Snooze from a row (out of the Inbox, in Snoozed with its time, Unsnooze), Send later (Scheduled,
    /// Send now), Undo send (the words come back to the composer).
    func testMailSnoozeAndSendLater() {
        launch()
        openMail()
        let redox = element("mail-row-t3")
        XCTAssertTrue(redox.waitForExistence(timeout: 20), "the class mail isn't in the Inbox")
        redox.swipeLeft()
        let snooze = app.buttons["Snooze"].firstMatch
        XCTAssertTrue(snooze.waitForExistence(timeout: 5), "no Snooze on the row")
        snooze.tap()
        let tomorrow = button(startingWith: "Tomorrow")
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5), "no Tomorrow in Snooze's choices")
        shot("mail-8-snooze")
        tomorrow.tap()
        var waits = 0
        while redox.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(redox.exists, "the snoozed mail is still in the Inbox")
        tapView("mail-view-snoozed")
        XCTAssertTrue(redox.waitForExistence(timeout: 10), "Snoozed doesn't list it")
        XCTAssertTrue(redox.label.contains("Tomorrow") || element("mail-row-until").exists, "Snoozed doesn't say when it comes back: \(redox.label)")
        shot("mail-9-snoozed")
        redox.swipeLeft()
        let back = app.buttons["Unsnooze"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no Unsnooze")
        back.tap()
        waits = 0
        while redox.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(redox.exists, "still in Snoozed after Unsnooze")
        tapView("mail-view-inbox")
        XCTAssertTrue(redox.waitForExistence(timeout: 10), "Unsnooze didn't bring it back to the Inbox")

        // Send later: it waits in Scheduled; Send now sends it
        func write(_ subject: String) {
            element("mail-new").tap()
            let to = app.textFields["mail-to"].firstMatch
            XCTAssertTrue(to.waitForExistence(timeout: 10), "the composer didn't open")
            to.tap(); to.typeText("ana@example.com")
            let subjectField = app.textFields["mail-subject-field"].firstMatch
            subjectField.tap(); subjectField.typeText(subject)
            let body = app.textViews["mail-body"].firstMatch
            body.tap(); body.typeText("See you at the lab.")
        }
        write("Notes for Monday")
        app.buttons["mail-send-later"].firstMatch.tap()
        let morning = button(startingWith: "Tomorrow morning")
        XCTAssertTrue(morning.waitForExistence(timeout: 5), "no Tomorrow morning in Send later")
        morning.tap()
        XCTAssertTrue(element("mail-undo-send").waitForExistence(timeout: 10), "no Undo after Send later")
        tapView("mail-view-outbox")
        let waiting = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'mail-row-out'")).firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "Scheduled doesn't list it")
        shot("mail-10-scheduled")
        waiting.swipeLeft()
        let now = app.buttons["Send now"].firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 5), "no Send now")
        now.tap()
        waits = 0
        while waiting.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(waiting.exists, "still in Scheduled after Send now")

        // Undo send: the words come back
        tapView("mail-view-inbox")
        write("Lab on Friday")
        app.buttons["mail-send"].firstMatch.tap()
        let undo = element("mail-undo-send")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Send offers no Undo")
        // Undo at once (a screenshot first can outlast the wait on a slow Mac); the shot is of the words back in the composer
        undo.tap()
        let subjectAgain = app.textFields["mail-subject-field"].firstMatch
        XCTAssertTrue(subjectAgain.waitForExistence(timeout: 10), "Undo didn't open the composer again")
        shot("mail-11-undo-send")
        XCTAssertEqual(subjectAgain.value as? String, "Lab on Friday", "the composer lost the words")
        app.buttons["mail-cancel"].firstMatch.tap()
        let away = button(startingWith: "Throw away")
        if away.waitForExistence(timeout: 3) { away.tap() }
    }

    /// Rounds 6-8 and 13 through the G14: the To line suggests people from your mail, a template, Remind me if no reply (listed in Snoozed), the Attach row.
    /// Catch me up: Claude's few lines on where a conversation stands, and what it asks of you (the pretend mailbox answers a fixed reading)
    func testMailCatchUp() {
        launch()
        openMail()
        let meeting = element("mail-row-t1")
        XCTAssertTrue(meeting.waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        meeting.tap()
        let ask = element("mail-catchup-btn")
        XCTAssertTrue(ask.waitForExistence(timeout: 15), "no Catch me up on the conversation")
        ask.tap()
        XCTAssertTrue(element("mail-catchup-you").waitForExistence(timeout: 10), "Catch me up didn't say what it asks of you")
        shot("mail-15-catch-up")
        element("mail-catchup-close").tap()
        XCTAssertTrue(element("mail-catchup-btn").waitForExistence(timeout: 5), "closing the reading didn't bring Catch me up back")
    }

    func testMailPeopleAndRemind() {
        launch()
        openMail()
        element("mail-new").tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 10), "the composer didn't open")
        to.tap(); to.typeText("dos")
        let hit = element("mail-addr-hit")
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "no suggestion for dos")
        shot("mail-12-to-suggest")
        hit.tap()
        XCTAssertTrue(chip("mail-to", "office@doshi.example").waitForExistence(timeout: 5), "the pick isn't a chip on the To line")
        let subject = app.textFields["mail-subject-field"].firstMatch
        subject.tap(); subject.typeText("Shortlist question")
        let body = app.textViews["mail-body"].firstMatch
        body.tap(); body.typeText("Is Friday still on?")
        XCTAssertTrue(element("mail-attach").exists, "no Attach")
        // a template from the laptop goes in at the top, with the first name
        element("mail-templates").tap()
        let tpl = button(startingWith: "Absent today")
        XCTAssertTrue(tpl.waitForExistence(timeout: 5), "no template in the menu")
        tpl.tap()
        XCTAssertTrue((body.value as? String ?? "").hasPrefix("Dear Syanne,"), "the template isn't at the top: \(body.value as? String ?? "")")
        element("mail-remind").tap()
        let two = button(startingWith: "In 2 days")
        XCTAssertTrue(two.waitForExistence(timeout: 5), "no In 2 days in Remind me")
        two.tap()
        XCTAssertTrue(element("mail-remind-chip").waitForExistence(timeout: 5), "the reminder doesn't show")
        shot("mail-13-remind")
        app.buttons["mail-send"].firstMatch.tap()
        // Undo send's few seconds, then it goes and the reminder is kept with it
        sleep(10)
        tapView("mail-view-snoozed")
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'If no reply'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 15), "Snoozed doesn't list the reminder")
        shot("mail-14-remind-snoozed")
    }

    /// People: a chip's card and its role, a typed address, Backspace; Mail's People and a sender's face open the same card.
    func testMailPeople() {
        launch()
        openMail()
        element("mail-new").tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 10), "the composer didn't open")
        to.tap(); to.typeText("couns")
        let hit = element("mail-addr-hit")
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "a counsellor isn't found by their role")
        shot("mail-15-people-suggest")
        hit.tap()
        let office = chip("mail-to", "office@doshi.example")
        XCTAssertTrue(office.waitForExistence(timeout: 5), "the pick isn't a chip")
        to.typeText("new.person@else.example ")
        let new = chip("mail-to", "new.person@else.example")
        XCTAssertTrue(new.waitForExistence(timeout: 5), "a whole address isn't a chip at the space")
        shot("mail-16-people-chips")
        // Backspace in the empty box picks the last chip, then takes it off
        to.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(new.exists, "one Backspace took the chip off")
        to.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(new.waitForNonExistence(timeout: 5), "Backspace didn't take the chip off")
        office.tap()
        XCTAssertTrue(element("mail-person-name").waitForExistence(timeout: 10), "the chip didn't open their card")
        XCTAssertTrue(element("mail-person-mail").waitForExistence(timeout: 10), "the card has none of their mail")
        XCTAssertTrue(element("mail-person-line").label.contains("Counsellor"), "the card doesn't say their role: \(element("mail-person-line").label)")
        shot("mail-17-people-card")
        element("mail-person-done").tap()
        XCTAssertTrue(element("mail-person-name").waitForNonExistence(timeout: 5), "the card stayed")
        XCTAssertTrue(office.exists, "the mail being written went with the card")
        // Cc and Bcc open from To's own line, and Send stays in the bar (on the iPhone too)
        XCTAssertTrue(app.buttons["mail-send"].firstMatch.isHittable, "Send isn't in the bar")
        element("mail-show-cc").tap()
        XCTAssertTrue(app.textFields["mail-cc"].firstMatch.waitForExistence(timeout: 5) && app.textFields["mail-bcc"].firstMatch.exists, "no Cc and Bcc lines")
        app.buttons["mail-cancel"].firstMatch.tap()

        // Mail's People
        tapView("mail-view-people")
        let ben = app.buttons.matching(NSPredicate(format: "identifier == 'mail-people-row' AND label CONTAINS 'Ben'")).firstMatch
        XCTAssertTrue(ben.waitForExistence(timeout: 10), "someone he only wrote to isn't in People")
        shot("mail-18-people")
        ben.tap()
        XCTAssertTrue(element("mail-person-write").waitForExistence(timeout: 10), "no Write on the card")
        shot("mail-19-people-ben")
        element("mail-person-write").tap()
        XCTAssertTrue(chip("mail-to", "ben@example.com").waitForExistence(timeout: 10), "Write isn't to them")
    }

    /// Round 2: Claude's line in the row and the reader, the sender's class, the suggestions ticked and added, Dismiss, Suggest; Duet's lists.
    func testMailSuggestions() {
        launch()
        openMail()
        let redox = element("mail-row-t3")
        XCTAssertTrue(redox.waitForExistence(timeout: 20), "the class mail isn't in the Inbox")
        sleep(1)
        XCTAssertTrue(redox.label.contains("due Thursday") || app.staticTexts["Ms Rao sent the redox practice set, due Thursday."].exists,
                      "the row doesn't show Claude's line: \(redox.label)")

        // Duet's other list, "Duet/" off its name
        let waiting = element("mail-view-label-Label_3")
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "no Waiting on them list")
        if !waiting.isHittable { element("mail-view-inbox").swipeLeft() }
        XCTAssertTrue(waiting.label.contains("Waiting on them") && !waiting.label.contains("Duet/"), "Duet's list's name: \(waiting.label)")
        waiting.tap()
        XCTAssertTrue(element("mail-row-t4").waitForExistence(timeout: 10), "Waiting on them doesn't list the sent notes")
        XCTAssertFalse(element("mail-row-t3").exists, "Waiting on them lists the class mail")
        sleep(1)
        shot("mail-9-duet-lists")
        let inbox = element("mail-view-inbox")
        if !inbox.isHittable { waiting.swipeRight() }
        inbox.tap()
        XCTAssertTrue(redox.waitForExistence(timeout: 10), "the Inbox didn't come back")

        // the reader: the line, the class chip, two suggestions; untick one, Add the other
        redox.tap()
        XCTAssertTrue(element("mail-summary").waitForExistence(timeout: 15), "the reader doesn't show Claude's line")
        XCTAssertTrue(element("mail-subject-chip").exists, "no class chip for the sender")
        let first = element("mail-sug-s1")
        let second = element("mail-sug-s2")
        XCTAssertTrue(first.waitForExistence(timeout: 5) && second.exists, "the suggestions aren't shown")
        let addButton = element("mail-sug-add")
        XCTAssertTrue(addButton.label.contains("Add all 2"), "Add's words: \(addButton.label)")
        second.tap()
        var waits = 0
        while !addButton.label.contains("Add 1") && waits < 10 { usleep(300_000); waits += 1 }
        XCTAssertTrue(addButton.label.contains("Add 1"), "unticking didn't change Add: \(addButton.label)")
        shot("mail-10-suggestions")
        addButton.tap()
        waits = 0
        while first.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(first.exists, "the added suggestion is still there")
        XCTAssertTrue(second.exists, "the unticked one went too")
        element("mail-sug-dismiss").tap()
        waits = 0
        while second.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(second.exists, "Dismiss left the suggestion")
        XCTAssertTrue(element("mail-summary").exists, "Dismiss took Claude's line too")

        // Suggest on a mail Claude hasn't read
        if phone {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        let news = element("mail-row-t2")
        XCTAssertTrue(news.waitForExistence(timeout: 10), "the newsletter isn't in the Inbox")
        news.tap()
        // the newsletter's reader, not the class mail's still going
        waits = 0
        while element("mail-subject").label != "This week in revision" && waits < 30 { usleep(500_000); waits += 1 }
        XCTAssertEqual(element("mail-subject").label, "This week in revision", "the newsletter didn't open")
        let suggestButton = element("mail-suggest")
        XCTAssertTrue(suggestButton.waitForExistence(timeout: 15), "no Suggest")
        XCTAssertFalse(element("mail-summary").exists, "the newsletter already has a line")
        suggestButton.tap()
        XCTAssertTrue(element("mail-reading").waitForExistence(timeout: 5), "no Claude is reading it")
        XCTAssertTrue(element("mail-summary").waitForExistence(timeout: 20), "Claude's line didn't come")
        sleep(1)
        shot("mail-11-suggested")
    }

    /// Home's one Needs reply: Duet's mail and a followed WhatsApp chat, each with its chip; the mail opens in Mail.
    func testHomeNeedsReply() {
        launch()
        let mailLine = element("home-reply-mail-t1")
        if phone {
            _ = app.goStraight(to: "home", until: mailLine)
        } else {
            var home = app.buttons["Home"].firstMatch
            if !home.waitForExistence(timeout: 15) { home = app.staticTexts["Home"].firstMatch }
            XCTAssertTrue(home.exists, "no Home in the sidebar")
            home.tap()
        }
        let chatLine = element("home-reply-whatsapp-mr-rao-physics")
        XCTAssertTrue(mailLine.waitForExistence(timeout: 20), "Home has no Needs reply mail")
        var swipes = 0
        while !(mailLine.isHittable && chatLine.exists && chatLine.isHittable) && swipes < 5 { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(chatLine.exists, "Home's Needs reply has no WhatsApp chat")
        XCTAssertTrue(chatLine.label.contains("WhatsApp") && chatLine.label.contains("On the laptop"), "the chat's line: \(chatLine.label)")
        XCTAssertTrue(mailLine.label.contains("Mail"), "the mail's line has no Mail chip: \(mailLine.label)")
        sleep(1)
        shot("mail-8-home-needs-reply")
        mailLine.tap()
        XCTAssertTrue(element("mail-subject").waitForExistence(timeout: 20), "the mail didn't open in Mail")
        XCTAssertTrue(element("mail-flagged").waitForExistence(timeout: 5), "it isn't the meeting mail Duet labelled")
    }

    /// File as a sheet (FileAsSheet.swift): the class mail's PDF, long-pressed, goes to a class's Upload a sheet with the file in it
    /// Mail's rules (Dec 21 2026, nexus mailrules.rs): a row's menu makes "always move mail from …", the mail leaves the Inbox under
    /// the label at once, and Undo puts it back
    func testMailRule() {
        launch(["-NexusTestSlowToast"])
        openMail()
        let row = element("mail-row-t2")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the newsletter isn't in the Inbox")
        row.press(forDuration: 1.2)
        let rule = app.buttons["Always move mail from Study Weekly…"].firstMatch
        XCTAssertTrue(rule.waitForExistence(timeout: 5), "the row's menu has no Always move mail from")
        rule.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no label box")
        XCTAssertEqual(field.value as? String, "Study Weekly", "the label isn't named after the sender")
        sleep(1)
        shot("mail-rule-ask")
        app.alerts.buttons["Move them"].firstMatch.tap()
        // Undo is up only a few seconds: looked for and pressed before the slower looks at the list (train 19: gone by then)
        let undo = element("mail-rule-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 20), "no Undo")
        XCTAssertFalse(row.exists, "the newsletter is still in the Inbox")
        shot("mail-rule-moved")
        undo.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Undo didn't put it back")
        XCTAssertTrue(element("mail-row-t3").exists, "the class mail left too")
    }

    func testFileAsSheet() throws {
        try XCTSkipIf(phone, "the iPad's reader shows the attachment beside the list")
        launch()
        openMail()
        let row = element("mail-row-t3")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the class mail isn't in the Inbox")
        row.tap()
        let att = element("mail-attachment")
        XCTAssertTrue(att.waitForExistence(timeout: 15), "the class mail's PDF isn't shown")
        att.press(forDuration: 1.2)
        let file = app.buttons["File as a sheet…"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 5), "the attachment's menu has no File as a sheet")
        file.tap()
        XCTAssertTrue(element("sheetin-file").waitForExistence(timeout: 15), "File as a sheet didn't open with the PDF")
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'sheetin-class-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15), "no class to file it in")
        sleep(1)
        shot("mail-sheet-pick")
        first.tap()
        XCTAssertTrue(app.navigationBars["Upload a sheet"].waitForExistence(timeout: 15), "the class's Upload a sheet didn't open")
        // the sheet first asks what the file is (Sort it), the form with File it only after Claude sorted it (train 4 run 9)
        XCTAssertTrue(element("upload-sort").waitForExistence(timeout: 10), "Upload a sheet isn't waiting to sort the file")
        XCTAssertTrue(app.staticTexts["redox-set.pdf"].firstMatch.exists, "Upload a sheet has no file in it")
        sleep(1)
        shot("mail-sheet-upload")
    }

    func testMailDark() {
        launch(["-NexusTestDark"])
        openMail()
        let meeting = element("mail-row-t1")
        XCTAssertTrue(meeting.waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        if !phone {
            element("mail-row-t3").tap()
            XCTAssertTrue(element("mail-attachment").waitForExistence(timeout: 15), "the class mail's PDF isn't shown")
        }
        sleep(1)
        shot("mail-5-dark")
    }

    /// Dec 21 2026 (his "nothing is showing me important mails"): the Inbox opens on Important, the first tab; the GitHub CI notice and
    /// the newsletter sit in their own tabs, out of it
    func testMailImportantFirst() {
        launch(tab: nil)
        openMail()
        let importantTab = element("mail-tab-important")
        XCTAssertTrue(importantTab.waitForExistence(timeout: 20), "no Important tab")
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the meeting mail isn't in Important")
        XCTAssertTrue(element("mail-row-t3").exists, "the class mail isn't in Important")
        XCTAssertFalse(element("mail-row-t6").exists, "the GitHub notice shows in Important")
        XCTAssertFalse(element("mail-row-t2").exists, "the newsletter shows in Important")
        XCTAssertLessThan(importantTab.frame.minX, element("mail-tab-all").frame.minX, "Important isn't before All")
        sleep(1)
        shot("mail-6-important")
        let githubTab = element("mail-tab-github")
        tapView("mail-tab-github", among: "mail-tab-")
        // (a tap on a chip in the scrolling row is lost now and then on the slow Mac simulator: once more if the list didn't change)
        if !element("mail-row-t6").waitForExistence(timeout: 6) { githubTab.tap() }
        XCTAssertTrue(element("mail-row-t6").waitForExistence(timeout: 10), "GitHub doesn't list the CI notice")
        XCTAssertFalse(element("mail-row-t1").exists, "GitHub lists the meeting mail")
        sleep(1)
        shot("mail-7-github")
    }
}

final class MailPhoneTests: MailTests {
    override class var forPhone: Bool { true }
}
