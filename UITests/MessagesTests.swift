// covers: Sources/Messages/**, NC/MsgCrypto.swift, NC/MsgModel.swift, NC/MsgRich.swift
import XCTest
import UIKit

/// Messages on the iPad (this class) and the iPhone (MessagesPhoneTests), with the pretend relay (-NexusTestMessages,
/// Sources/Messages/MsgRelayFake.swift) and Kyra on it, whose side seals and opens with her own key: joining with an invite (a wrong
/// one says so), a new chat with her, a message she opens, her answer as a reply with a 👍 and read ticks, People's safety number.
/// "messages-…" / "phone-messages-…" screenshots are in ui-check's log.
class MessagesTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch() {
        app.launchArguments = ["-NexusTestMessages"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The sidebar's Messages row (under More on the iPhone), opened.
    func openMessages() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        var row = app.buttons["sidebar-messages"].firstMatch
        if !row.waitForExistence(timeout: 15) { row = app.buttons["Messages"].firstMatch }
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Messages row in the sidebar")
        row.tap()
    }

    func bubble(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "msg-bubble").matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func testMessages() {
        launch()
        // a timer an earlier test left running (train 19: LiveActivityTests): Join then asks for no subject, since one is counting
        let running = app.buttons["Stop the timer"].firstMatch
        if running.waitForExistence(timeout: 3) { running.tap(); sleep(1) }
        openMessages()
        let name = element("msg-setup-name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "not set up: Messages asks to join")
        shot("messages-setup")
        name.tap()
        name.typeText("Murtaza")
        let invite = element("msg-setup-invite")
        invite.tap()
        invite.typeText("nx-wrong")
        element("msg-setup-go").tap()
        XCTAssertTrue(element("msg-setup-err").waitForExistence(timeout: 8), "a wrong invite says so")
        invite.tap()
        invite.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        invite.typeText("https://g14.example.ts.net:8443#nx-test")
        element("msg-setup-go").tap()
        let new = element("msg-new-btn")
        XCTAssertTrue(new.waitForExistence(timeout: 10), "joined: the chats")
        // a chat with Kyra
        new.tap()
        let kyra = app.buttons.matching(identifier: "msg-new-person").matching(NSPredicate(format: "label CONTAINS 'Kyra'")).firstMatch
        XCTAssertTrue(kyra.waitForExistence(timeout: 8), "Kyra is on the server")
        kyra.tap()
        element("msg-new-go").tap()
        let box = element("msg-box")
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the chat opens")
        box.tap()
        box.typeText("Are you studying chemistry tonight?")
        element("msg-send").tap()
        XCTAssertTrue(bubble("studying chemistry").waitForExistence(timeout: 5), "my message shows")
        // she opened it with her own key and answers as a reply, with a 👍 on mine; my ticks go green
        XCTAssertTrue(bubble("Unit 8 tonight").waitForExistence(timeout: 12), "her reply arrives")
        XCTAssertTrue(element("msg-react").waitForExistence(timeout: 5), "her 👍 on mine")
        let tick = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '✓✓'")).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5), "read ticks")
        shot("messages-chat")
        // she rings: the call page shows her ring card over the app; Not now, and she answers in words
        box.tap()
        box.typeText("Can you call me?")
        element("msg-send").tap()
        let ring = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kyra is calling'")).firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 15), "her ring card")
        sleep(2)  // it slides in: a picture taken at once shows no card
        shot("messages-ring")
        let decline = app.webViews.buttons["Decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 5), "Decline on the card")
        decline.tap()
        XCTAssertTrue(bubble("call me later").waitForExistence(timeout: 12), "she heard you said not now")
        // pin her plan for both of us (long press › Pin for everyone); mute the chat on this device
        // her reply can sit under the top bar once the keyboard is up (CI: "Not hittable"): put the keyboard away,
        // bring it down into view, and press its lower half (her words, not the quote above them)
        let hers = bubble("Unit 8 tonight")
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.exists && hide.isHittable { hide.tap() }
        let log = app.scrollViews["msg-log"]
        if !hers.isHittable && log.exists { log.swipeDown(velocity: .slow) }
        // on a busy Mac the press can come to nothing, or the menu stands there with no place for its rows ({inf, inf}, so no tap
        // can land: PR 183 run 4): close it and press again
        let pin = app.buttons["Pin for everyone"]
        for _ in 0..<3 {
            hers.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 1.0)
            guard pin.waitForExistence(timeout: 5) else { continue }
            if pin.frame.minX.isFinite && pin.frame.height > 0 { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
            _ = pin.waitForNonExistence(timeout: 5)
        }
        XCTAssertTrue(pin.exists, "Pin in the menu")
        pin.tap()
        XCTAssertTrue(element("msg-pinned").waitForExistence(timeout: 8), "the pin on top")
        element("msg-mute").tap()
        shot("messages-pinned")
        element("msg-mute").tap()
        // she starts a study session: its card counts down; Join starts my timer to its end and puts me in
        box.tap()
        box.typeText("Up for a study session?")
        element("msg-send").tap()
        XCTAssertTrue(element("msg-session").waitForExistence(timeout: 12), "her session card")
        XCTAssertTrue(element("msg-session-left").waitForExistence(timeout: 3), "its countdown")
        if hide.exists && hide.isHittable { hide.tap() }
        let join = element("msg-session-join")
        XCTAssertTrue(join.waitForExistence(timeout: 5), "Join on her card")
        if !join.isHittable && log.exists { log.swipeUp(velocity: .slow) }
        // at its place on the screen: on the iPhone it is in plain sight and XCTest still calls it "not hittable" (Dec 22 2026)
        join.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // no timer runs, so Join asks which subject it counts toward first (No subject last)
        let chem = element("msg-session-subject-chemistry-hl")
        XCTAssertTrue(chem.waitForExistence(timeout: 5), "Counts toward… offers Chemistry HL")
        XCTAssertTrue(element("msg-session-subject-none").exists, "and No subject")
        if !chem.isHittable && log.exists { log.swipeUp(velocity: .slow) }
        shot("messages-session-subject")
        // at its middle: the card's controls never read hittable (train 4 run 8: Join's hit point was {-1, -1} and the chip,
        // in view and uncovered in the screenshot, failed "not hittable")
        chem.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(element("msg-session-in").waitForExistence(timeout: 8), "I'm in once I joined")
        XCTAssertFalse(element("msg-session-subject-none").exists, "the subjects close once one is picked")
        shot("messages-session")
        // People: her safety number (on the iPhone the button is over the list of chats, one step back from her chat)
        let people = element("msg-people-btn")
        if phone && !people.exists { app.navigationBars.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(people.waitForExistence(timeout: 5), "People over the chats")
        people.tap()
        let safety = element("msg-safety")
        XCTAssertTrue(safety.waitForExistence(timeout: 5), "People shows a safety number")
        XCTAssertNotNil(safety.label.range(of: #"^(\d{5} ){11}\d{5}$"#, options: .regularExpression), "60 digits: \(safety.label)")
        element("msg-invite-btn").tap()
        XCTAssertTrue(element("msg-invite").waitForExistence(timeout: 5), "an invite to send a friend")
        shot("messages-people")
    }
}

final class MessagesPhoneTests: MessagesTests {
    override class var forPhone: Bool { true }
}
