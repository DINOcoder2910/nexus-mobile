// covers: Sources/Mail/{MailInviteCard,MailFakeInvites}.swift, NC/MailInvite.swift
import XCTest

/// An invitation in a mail, on the iPad (this class) and the iPhone (MailInvitePhoneTests), with the pretend mailbox's two
/// (-NexusTestMailInvite, Sources/Mail/MailFakeInvites.swift): what it clashes with, Yes, Maybe and its Undo, one that repeats, and
/// Add to my plan. Screenshots "mail-invite-…" and "phone-mail-invite-…".
class MailInviteTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func shot(_ base: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = phone ? "phone-" + base : base
        a.lifetime = .keepAlways
        add(a)
    }

    /// Mail on All, with the invitation opened
    private func open(_ thread: String, _ extra: [String] = []) {
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestMail", "-NexusTestMailInvite", "-NexusTestSlowToast", "-nexus-mail-tab-2", "all"] + extra
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        if phone {
            app.openPlace("mail", "go-p-mail")
        } else {
            tapSidebarRow("sidebar-mail", in: app)
        }
        let row = app.descendants(matching: .any).matching(identifier: "mail-row-" + thread).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the invitation isn't in the Inbox")
        row.tap()
    }

    private func chosen(_ id: String) -> Bool {
        let b = app.buttons[id].firstMatch
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND selected == true"), object: b)
        return XCTWaiter().wait(for: [on], timeout: 30) == .completed
    }

    private func answerIt(_ extra: [String], _ name: String) {
        open("inv1", extra)
        let clash = app.staticTexts["mail-invite-clash"].firstMatch
        XCTAssertTrue(clash.waitForExistence(timeout: 20), "the card doesn't say what it clashes with")
        XCTAssertTrue(clash.label.hasPrefix("Clashes with Physics past paper, timed, 4:30pm to 5:30pm"), clash.label)
        let yes = app.buttons["rsvp-accepted"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 20), "no Yes")
        XCTAssertFalse(yes.isSelected, "answered by itself")
        XCTAssertGreaterThanOrEqual(yes.frame.height, 43.5, "Yes is too small to press")
        yes.tap()
        XCTAssertTrue(chosen("rsvp-accepted"), "Yes isn't shown as chosen")
        XCTAssertFalse(app.buttons["mail-invite-undo"].exists, "a first answer has no Undo")
        shot(name)
        app.buttons["rsvp-tentative"].firstMatch.tap()
        XCTAssertTrue(chosen("rsvp-tentative"), "Maybe isn't shown as chosen")
        let undo = app.buttons["mail-invite-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "a changed answer has no Undo")
        undo.tap()
        XCTAssertTrue(chosen("rsvp-accepted"), "Undo didn't bring Yes back")
    }

    func testAnswerDark() { answerIt(["-NexusTestDark"], "mail-invite-dark") }

    func testAnswerLight() { answerIt([], "mail-invite-light") }

    func testARepeatingOneAndMyPlan() {
        open("inv2")
        let no = app.buttons["rsvp-declined"].firstMatch
        XCTAssertTrue(no.waitForExistence(timeout: 20), "no No")
        no.tap()
        XCTAssertTrue(app.buttons["rsvp-one"].firstMatch.waitForExistence(timeout: 10), "doesn't ask for This event")
        shot("mail-invite-repeats")
        app.buttons["rsvp-all"].firstMatch.tap()
        XCTAssertTrue(chosen("rsvp-declined"), "No isn't shown as chosen")
        app.buttons["mail-invite-add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["mail-invite-open"].firstMatch.waitForExistence(timeout: 15), "not on his plan")
        // the task it made is no clash of its own
        let clash = app.staticTexts["mail-invite-clash"].firstMatch
        XCTAssertFalse(clash.exists && clash.label.contains("Weekly check-in"), "it clashes with itself")
        let undo = app.buttons["toast-added-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "no Undo for the task")
        undo.tap()
        XCTAssertTrue(app.buttons["mail-invite-add"].firstMatch.waitForExistence(timeout: 30), "Undo didn't take it off his plan")
    }
}

final class MailInvitePhoneTests: MailInviteTests {
    override class var forPhone: Bool { true }
}
