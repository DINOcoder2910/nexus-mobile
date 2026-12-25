// covers: Sources/Mail/**, NC/{MailBox,MailPeople,MailTimes,MailNeeds}.swift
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
        } else {
            tapSidebarRow("sidebar-mail", in: app)
            return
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
        tapView("mail-view-flagged")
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
        XCTAssertTrue(chip("mail-to", "office@fenwick.example").exists, "To isn't the sender")
        XCTAssertTrue(chip("mail-cc", "robin@example.com").exists && !chip("mail-cc", "me@example.com").exists, "Cc isn't everyone but me")
        let body = app.webViews["mail-body"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10), "the compose box isn't the rich text box")
        type("We will be there at **5**.", into: body)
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
        tapView("mail-chip-unread")
        var waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "Unread still lists the read meeting mail")
        XCTAssertTrue(element("mail-row-t3").exists && element("mail-row-t2").exists, "Unread lost the unread mail")
        XCTAssertTrue(element("mail-on-unread").exists, "Unread doesn't show as on under the head")
        tapView("mail-chip-files")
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
        XCTAssertTrue(element("mail-unsave").waitForExistence(timeout: 10), "the search doesn't show as saved")
        // back to the Inbox, then the saved search again, from the lists' menu
        tapView("mail-view-inbox")
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the Inbox didn't come back")
        tapView("mail-saved")
        waits = 0
        while element("mail-row-t1").exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(element("mail-row-t1").exists, "the saved search didn't run")
        XCTAssertTrue(element("mail-row-t3").exists, "the saved search lost the class mail")
        sleep(1)
        shot("mail-7-saved-search")
        element("mail-unsave").tap()
        XCTAssertTrue(element("mail-save-search").waitForExistence(timeout: 10), "the search still shows as saved")
        app.buttons["mail-views"].firstMatch.tap()
        XCTAssertTrue(app.buttons["mail-view-inbox"].firstMatch.waitForExistence(timeout: 5), "the lists' menu didn't open")
        XCTAssertFalse(app.buttons["mail-saved"].firstMatch.exists, "the saved search is still in the menu after removing it")
        app.buttons["mail-view-inbox"].firstMatch.tap()
        // a filter is taken off by its chip under the head
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the Inbox didn't come back after the search")
        tapView("mail-chip-unread")
        let off = app.buttons["mail-on-unread"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 10), "Unread isn't on")
        off.tap()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "taking Unread off didn't bring the Inbox back")
    }

    /// One of the head's: a list or a saved search (the lists' menu), a tab (on the row or under More), a filter (Filter's menu).
    func tapView(_ id: String) {
        let item = app.buttons[id].firstMatch
        if !(item.exists && item.isHittable) {
            let holder = id.hasPrefix("mail-tab-") ? "mail-tabs-more" : id.hasPrefix("mail-chip-") ? "mail-filter" : "mail-views"
            let menu = app.buttons[holder].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 10), "no \(holder)")
            menu.tap()
            // (a tap is lost now and then on the slow Mac simulator)
            if !item.waitForExistence(timeout: 5) { menu.tap() }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(id)")
        item.tap()
    }

    /// Words typed on the compose box's first line (over the email it answers), once the keyboard is up: it comes a moment after the
    /// tap, and nothing takes the typing before. One tap is enough, also on the first box after Nexus opens, whose page still loads.
    func type(_ words: String, into body: XCUIElement) {
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "a tap on the compose box didn't bring the keyboard")
        app.typeText(words)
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
            let body = app.webViews["mail-body"].firstMatch
            XCTAssertTrue(body.waitForExistence(timeout: 10), "no compose box")
            type("See you at the lab.", into: body)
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
        to.tap(); to.typeText("fen")
        let hit = element("mail-addr-hit")
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "no suggestion for fen")
        shot("mail-12-to-suggest")
        hit.tap()
        XCTAssertTrue(chip("mail-to", "office@fenwick.example").waitForExistence(timeout: 5), "the pick isn't a chip on the To line")
        let subject = app.textFields["mail-subject-field"].firstMatch
        subject.tap(); subject.typeText("Shortlist question")
        let body = app.webViews["mail-body"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10), "no compose box")
        type("Is Friday still on?", into: body)
        XCTAssertTrue(element("mail-attach").exists, "no Attach")
        // a template from the laptop goes in at the top, with the first name
        element("mail-templates").tap()
        let tpl = button(startingWith: "Absent today")
        XCTAssertTrue(tpl.waitForExistence(timeout: 5), "no template in the menu")
        tpl.tap()
        let dear = body.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Dear Sonia,'")).firstMatch
        XCTAssertTrue(dear.waitForExistence(timeout: 5), "the template isn't in the box")
        let typed = body.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Is Friday still on?'")).firstMatch
        XCTAssertTrue(typed.exists, "the typed words went")
        XCTAssertLessThan(dear.frame.minY, typed.frame.minY, "the template isn't at the top")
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
        let office = chip("mail-to", "office@fenwick.example")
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
        app.buttons["mail-views"].firstMatch.tap()
        let waiting = app.buttons["mail-view-label-Label_3"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "no Waiting on them list")
        XCTAssertTrue(waiting.label.contains("Waiting on them") && !waiting.label.contains("Duet/"), "Duet's list's name: \(waiting.label)")
        waiting.tap()
        XCTAssertTrue(element("mail-row-t4").waitForExistence(timeout: 10), "Waiting on them doesn't list the sent notes")
        XCTAssertFalse(element("mail-row-t3").exists, "Waiting on them lists the class mail")
        sleep(1)
        shot("mail-9-duet-lists")
        tapView("mail-view-inbox")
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
        // no tab chosen yet: the tab of the test before, or of this one's first try, stays chosen in the app otherwise
        launch(["-NexusTestMailFirstTime"], tab: nil)
        openMail()
        let importantTab = element("mail-tab-important")
        XCTAssertTrue(importantTab.waitForExistence(timeout: 20), "no Important tab")
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the meeting mail isn't in Important")
        XCTAssertTrue(element("mail-row-t3").exists, "the class mail isn't in Important")
        XCTAssertFalse(element("mail-row-t6").exists, "the GitHub notice shows in Important")
        XCTAssertFalse(element("mail-row-t2").exists, "the newsletter shows in Important")
        XCTAssertFalse(element("mail-row-t7").exists, "the renewal shows in Important")
        XCTAssertLessThan(importantTab.frame.minX, element("mail-tab-all").frame.minX, "Important isn't before All")
        sleep(1)
        shot("mail-6-important")
        tapView("mail-tab-github")
        XCTAssertTrue(element("mail-row-t6").waitForExistence(timeout: 10), "GitHub doesn't list the CI notice")
        XCTAssertFalse(element("mail-row-t1").exists, "GitHub lists the meeting mail")
        sleep(1)
        shot("mail-7-github")
        // Subscriptions (Dec 22 2026): on the row where it fits, under More on the iPhone
        tapView("mail-tab-subscriptions")
        XCTAssertTrue(element("mail-row-t7").waitForExistence(timeout: 10), "Subscriptions doesn't list the renewal")
        XCTAssertFalse(element("mail-row-t6").exists, "Subscriptions lists the CI notice")
        sleep(1)
        shot("mail-8-subscriptions")
    }

    /// Dec 23 2026: Needs you, from the lists Mail keeps. On the iPad it is the reading side while nothing is open; on the iPhone one line
    /// over the Inbox opens it. The sentence, the line in time, Reply (the composer, no conversation opened), Make a task, a row opened.
    func needsYou(_ extra: [String], _ name: String) {
        launch(["-NexusTestMailBusy"] + extra)
        openMail()
        XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 20), "the meeting mail isn't in the Inbox")
        if phone {
            let line = app.buttons["mail-needs-open"].firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 15), "no Needs you line over the Inbox")
            XCTAssertTrue(line.label.contains("3 waiting"), "the line: \(line.label)")
            sleep(1)
            shot(name + "-1-line")
            line.tap()
        }
        let says = element("mail-needs-says")
        XCTAssertTrue(says.waitForExistence(timeout: 15), "Needs you isn't there")
        var waits = 0
        while !says.label.contains("the longest for 4 days") && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertTrue(says.label.hasPrefix("3 people are waiting for your reply, the longest for 4 days. 3 deadlines, the next on "), "it says: \(says.label)")
        XCTAssertTrue(element("mail-needs-line").exists, "no line in time")
        sleep(1)
        shot(name + "-2-page")
    }

    /// further down Needs you until it can be tapped
    func reach(_ e: XCUIElement) {
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 8 { element("mail-needs").swipeUp(velocity: .slow); swipes += 1 }
    }

    func testMailNeedsYou() {
        needsYou([], "mail-needs")
        app.buttons["mail-needs-reply-act"].firstMatch.tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 10), "Reply didn't open the composer")
        XCTAssertTrue((to.value as? String ?? "").contains("lopez@school.example"), "the reply isn't to who has waited longest: \(to.value as? String ?? "")")
        app.buttons["mail-cancel"].firstMatch.tap()
        let throwAway = button(startingWith: "Throw away")
        if throwAway.waitForExistence(timeout: 5) { throwAway.tap() }
        XCTAssertTrue(to.waitForNonExistence(timeout: 10), "the composer stays up")

        let task = app.buttons["mail-needs-due-act"].firstMatch
        reach(task)
        task.tap()
        let box = app.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5), "Make a task has no box")
        let line = box.value as? String ?? ""
        XCTAssertTrue(line.hasPrefix("Reply to ") && line.contains(" by "), "the task line: \(line)")
        app.alerts.firstMatch.buttons["Cancel"].firstMatch.tap()

        let draft = app.buttons["mail-needs-draft-act"].firstMatch
        reach(draft)
        shot("mail-needs-3-lower")
        XCTAssertTrue(draft.exists, "no draft to finish")

        // a row opens its mail; back (the iPhone) stands on Needs you again, and from there on the list
        let office = app.buttons["mail-needs-row-due-t13"].firstMatch
        var swipes = 0
        // clear of the bar over the page: a row half under it reads as hittable, and the tap lands on the page's title
        let bar = app.navigationBars.firstMatch
        while !(office.exists && office.isHittable && office.frame.minY > bar.frame.maxY) && swipes < 6 { element("mail-needs").swipeDown(velocity: .slow); swipes += 1 }
        office.tap()
        XCTAssertTrue(element("mail-subject").waitForExistence(timeout: 15), "the row didn't open the mail")
        if phone {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            let back = app.buttons["mail-needs-back"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 10), "back from the mail isn't on Needs you")
            swipes = 0
            while !back.isHittable && swipes < 6 { element("mail-needs").swipeDown(); swipes += 1 }
            back.tap()
            XCTAssertTrue(element("mail-row-t1").waitForExistence(timeout: 10), "the way back isn't the Inbox")
        } else {
            // the lists' menu brings Needs you back
            tapView("mail-view-needs")
            XCTAssertTrue(element("mail-needs-says").waitForExistence(timeout: 10), "the menu's Needs you didn't bring it back")
        }
    }

    func testMailNeedsYouDark() {
        needsYou(["-NexusTestDark"], "mail-needs-dark")
    }
}

final class MailPhoneTests: MailTests {
    override class var forPhone: Bool { true }
}
