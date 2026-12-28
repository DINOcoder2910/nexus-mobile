// covers: Sources/Queries/**, NC/{Queries,QueryTable}.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift
import XCTest
import UIKit

/// A project's queries on the iPad (this class) and the iPhone (QueriesPhoneTests): the sample's Nexus project with a pretend mailbox
/// and four invented people (-NexusTestQueries, Sources/Queries/QueriesFake.swift). The page opens by the link a notice has
/// (nexus://project/nexus); a person's words, contacts and drafts; Messages and WhatsApp with the words filled in (nothing really
/// opens); "I sent it" with Undo; the email sent from their page with Undo, the composer with them in To; dark, and no connection. "queries-…" / "phone-queries-…" screenshots.
class QueriesTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func launch(_ extra: [String] = []) {
        app.launchArguments = ["-NexusTestProject", "-NexusTestQueries"] + extra
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        // as a notice opens it
        app.open(URL(string: "nexus://project/nexus")!)
        XCTAssertTrue(el("project-standing").waitForExistence(timeout: 30), "nexus://project/nexus didn't open the project's page")
        let tab = app.buttons["Queries"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "no Queries tab on a project with a mailbox")
        tab.tap()
        XCTAssertTrue(el("project-queries").waitForExistence(timeout: 8), "Queries didn't open")
    }

    /// Drags the page (the scroll view that holds `marker`) up by its right margin, clear of the boxes to write in, until `e` can be
    /// pressed.
    func reveal(_ e: XCUIElement, in marker: String) {
        let page = app.scrollViews.containing(NSPredicate(format: "identifier == %@", marker)).firstMatch
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 8 && page.exists {
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.6))
            let to = page.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
            tries += 1
        }
    }

    func openPerson(_ id: String) {
        let row = el("query-row-" + id)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no row for \(id)")
        reveal(row, in: "project-queries")
        row.tap()
        XCTAssertTrue(el("query-status").waitForExistence(timeout: 10), "\(id) didn't open")
    }

    /// a button inside the person's sheet
    func press(_ id: String) {
        let b = el(id)
        reveal(b, in: "query-status")
        XCTAssertTrue(b.exists, "no \(id)")
        b.tap()
    }

    func note() -> XCUIElement { el("query-note") }
    func link() -> String { (note().value as? String) ?? "" }

    func waitNote(_ words: String) {
        let n = app.staticTexts.matching(NSPredicate(format: "identifier == 'query-note' AND label CONTAINS %@", words)).firstMatch
        XCTAssertTrue(n.waitForExistence(timeout: 10), "the bar doesn't say \(words): it says '\(note().exists ? note().label : "nothing")', keyboard up \(app.keyboards.firstMatch.exists), call form open \(el("query-call-save").exists)")
    }

    /// everyone on their own page, in the one table: its views, the table on the iPad, a person opened from it
    func testEveryone() {
        launch()
        let door = el("queries-all")
        XCTAssertTrue(door.waitForExistence(timeout: 15), "no way to everyone who wrote")
        reveal(door, in: "project-queries")
        door.tap()
        let closed = app.buttons["table-view-closed"].firstMatch
        XCTAssertTrue(closed.waitForExistence(timeout: 10), "everyone's page has no views")
        XCTAssertTrue(el("query-row-q0000000000a1").waitForExistence(timeout: 5), "Asha isn't among the open ones")
        shot("queries-everyone")
        closed.tap()
        XCTAssertTrue(el("query-row-q0000000000a4").waitForExistence(timeout: 5), "Closed doesn't have Lee")
        XCTAssertFalse(el("query-row-q0000000000a1").exists, "Closed has an open one")
        app.buttons["table-view-open"].firstMatch.tap()
        if !phone {
            app.tableLook("Table")
            XCTAssertTrue(app.el("table-head-heard").waitForExistence(timeout: 8), "the table has no Last wrote column")
            shot("queries-everyone-table")
            app.tableLook("List")
        }
        let asha = el("query-row-q0000000000a1")
        XCTAssertTrue(asha.waitForExistence(timeout: 8), "back in the list, no Asha")
        asha.tap()
        XCTAssertTrue(el("query-status").waitForExistence(timeout: 10), "a person didn't open from everyone's page")
    }

    func testQueries() {
        launch()
        let asha = el("query-row-q0000000000a1")
        XCTAssertTrue(asha.waitForExistence(timeout: 15), "no Queries on the project's page")
        XCTAssertTrue(asha.label.contains("Asha Sample") && asha.label.contains("New"), "her row: \(asha.label)")
        XCTAssertEqual(el("queries-waiting").label, "2 need you")
        XCTAssertLessThan(asha.frame.minY, el("query-row-q0000000000a3").frame.minY, "those who need him come first")
        XCTAssertFalse(el("query-row-q0000000000a4").exists, "the closed one is folded away")
        reveal(el("query-row-q0000000000a3"), in: "project-queries")
        shot("queries-list")

        openPerson("q0000000000a1")
        XCTAssertTrue(el("query-message").label.contains("My father lost his sight"), "her words")
        XCTAssertEqual(el("query-prefers").label, "Prefers WhatsApp")
        shot("queries-person")

        // WhatsApp first, as she asked: the link has her number and the words, "&" and all
        press("query-whatsapp")
        waitNote("Press Send there")
        XCTAssertTrue(link().hasPrefix("https://wa.me/12025550142?text=Hi%20Asha"), "the chat's link: \(link())")
        XCTAssertTrue(link().contains("glasses%20%26%20your"), "the words are encoded: \(link())")
        shot("queries-whatsapp")
        el("query-note-close").tap()

        // SMS: a changed draft is saved and goes in the message
        let sms = app.buttons["SMS"].firstMatch
        reveal(sms, in: "query-status")
        sms.tap()
        let words = app.textViews["query-words"].firstMatch
        reveal(words, in: "query-status")
        words.tap()
        words.typeText("Zed ")
        press("query-sms")
        waitNote("Messages opens")
        XCTAssertTrue(link().hasPrefix("sms:+12025550142&body="), "the message's link: \(link())")
        XCTAssertTrue(link().contains("Zed"), "with what he changed: \(link())")
        shot("queries-sms")

        // he says he sent it, and takes it back
        el("query-note-sent").tap()
        waitNote("Followed up by SMS")
        XCTAssertTrue(el("query-undo").exists, "no Undo")
        XCTAssertTrue(el("query-status").label.contains("Followed up"), "her status: \(el("query-status").label)")
        reveal(el("query-replied"), in: "query-status")
        XCTAssertTrue(el("query-replied").exists, "They replied is offered")
        shot("queries-followed")
        el("query-undo").tap()
        waitNote("Undone")

        // a call he made goes in the log, with what came of it; Undo takes it out
        XCTAssertTrue(el("query-last").label.contains("You haven't answered yet"), "the last contact: \(el("query-last").label)")
        press("query-log-call")
        let minutes = app.textFields["query-call-minutes"].firstMatch
        reveal(minutes, in: "query-status")
        minutes.tap()
        // (Return puts the number pad away: it covers Add to the log on the iPad, and the sheet is already at its end)
        minutes.typeText("12\n")
        // (the iPhone's number pad has no Return: drag down past it, which puts it away)
        let pad = app.keyboards.firstMatch
        if pad.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.98)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(pad.waitForNonExistence(timeout: 5), "the number pad stayed up")
        // (the page can come to rest short of its end after the pad goes: the button was 51 points higher than it settles at and the
        // tap did nothing. A drag takes it to its end; then wait for the button to hold still)
        let page = app.scrollViews.containing(NSPredicate(format: "identifier == %@", "query-status")).firstMatch
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3)), withVelocity: .slow, thenHoldForDuration: 0.3)
        var last = CGRect.null, looks = 0
        while el("query-call-save").frame != last && looks < 10 {
            last = el("query-call-save").frame
            Thread.sleep(forTimeInterval: 0.5)
            looks += 1
        }
        press("query-call-save")
        waitNote("Logged a call")
        XCTAssertTrue(el("query-status").label.contains("Called today"), "her status: \(el("query-status").label)")
        XCTAssertTrue(el("query-last").label.contains("You last spoke today, on a call, 12 min"), "the last contact: \(el("query-last").label)")
        shot("queries-call")
        el("query-undo").tap()
        waitNote("Undone")

        press("query-close")
        waitNote("Closed")
        el("query-undo").tap()
        waitNote("Undone")
        el("query-done").tap()
        XCTAssertTrue(asha.waitForExistence(timeout: 10))
        XCTAssertTrue(asha.label.contains("New"), "back as she was: \(asha.label)")

        // the saved change is there when she is opened again
        openPerson("q0000000000a1")
        let again = app.buttons["SMS"].firstMatch
        reveal(again, in: "query-status")
        again.tap()
        reveal(app.textViews["query-words"].firstMatch, in: "query-status")
        XCTAssertTrue(((app.textViews["query-words"].firstMatch.value as? String) ?? "").contains("Zed"), "the draft wasn't kept")
        el("query-done").tap()

        // a number without its country: asked once, then used
        openPerson("q0000000000a2")
        let chat = app.buttons["WhatsApp"].firstMatch
        reveal(chat, in: "query-status")
        chat.tap()
        press("query-whatsapp")
        let ask = app.alerts.firstMatch
        if ask.waitForExistence(timeout: 5) {
            shot("queries-country")
            let field = ask.textFields.firstMatch
            field.tap()
            field.typeText("1")
            ask.buttons["Use it"].tap()
        }
        waitNote("Their chat opens")
        XCTAssertTrue(link().hasPrefix("https://wa.me/12025550117?text="), "with the country before it: \(link())")
    }

    /// The email on their page: who it goes to, Send right there, Undo into the composer with them in To; and Open in Mail
    func testQueryEmail() {
        launch()
        openPerson("q0000000000a1")
        let email = app.buttons["Email"].firstMatch
        reveal(email, in: "query-status")
        email.tap()
        let send = el("query-send")
        reveal(send, in: "query-status")
        XCTAssertTrue(el("query-to").label.contains("asha@example.com"), "who it goes to isn't shown: \(el("query-to").label)")
        shot("queries-email")
        send.tap()
        let undo = el("mail-undo-send")
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo after Send")
        shot("queries-email-sending")
        undo.tap()
        let to = app.textFields["mail-to"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 15), "Undo didn't bring the words back in the composer")
        // (whoever is in To is a chip on the line)
        let chip = app.buttons.matching(NSPredicate(format: "identifier == 'mail-to-chip' AND label CONTAINS 'asha@example.com'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5) || ((to.value as? String) ?? "").contains("asha@example.com"), "with them in To")
        XCTAssertFalse(el("mail-cc").exists, "nobody in Cc")
        XCTAssertEqual(el("mail-from").label, "From hello@project.example")
        // (the body is the text editor, a web view: its words are texts inside it)
        let words = app.webViews["mail-body"].firstMatch.staticTexts
        XCTAssertTrue(words.matching(NSPredicate(format: "label CONTAINS 'Hi Asha' OR value CONTAINS 'Hi Asha'")).firstMatch.waitForExistence(timeout: 10), "the words are there")
        XCTAssertFalse(words.matching(NSPredicate(format: "label CONTAINS 'Move this to the To field' OR value CONTAINS 'Move this to the To field'")).firstMatch.exists, "only the words")
        sleep(1)
        shot("queries-composer")
        // from the composer it goes the same way
        el("mail-send").tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo send in the person's page")
    }

    func testQueriesDarkAndOffline() {
        launch(["-NexusTestDark"])
        XCTAssertTrue(el("query-row-q0000000000a1").waitForExistence(timeout: 15), "no Queries")
        shot("queries-list-dark")
        openPerson("q0000000000a1")
        shot("queries-person-dark")
        app.terminate()
        // it has a mailbox (seen just now) and nothing answers: a plain line
        launch(["-NexusTestQueriesOffline"])
        let line = el("queries-offline")
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no line that says they can't be reached")
        XCTAssertFalse(el("query-row-q0000000000a1").exists, "nobody's details are kept on the device")
        shot("queries-offline")
    }
}

final class QueriesPhoneTests: QueriesTests {
    override class var forPhone: Bool { true }
}
