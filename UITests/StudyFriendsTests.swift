// covers: Sources/Messages/{StudyFriends,StudyRoomView,MsgRelayFake,MsgStudyFake}.swift, Sources/Time/TimerCheckIn.swift, NC/{StudyFold,StudyRoom}.swift
import XCTest
import UIKit

/// Study with friends (Messages › the timer button) with the pretend relay's Kyra (-NexusTestMessages, MsgRelayFake): a study
/// group with her, her time today on the leaderboard, her studying now, a 50 minute session she joins, the group's chat; and the
/// timer's "Still studying?" (-NexusTestTime -NexusTestCheckIn: it asks every 5 seconds). The room with four and eight made-up people
/// and a session to join comes from MsgStudyFake (-NexusTestFriendsFour, …Eight, …Session). "friends-…" / "phone-friends-…" shots.
class StudyFriendsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(_ args: [String]) {
        app.launchArguments = args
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

    /// joins the pretend relay and opens Study with friends
    func openFriends(_ args: [String]) {
        launch(["-NexusTestMessages", "-NexusTestDark"] + args)
        openMessages()
        let name = element("msg-setup-name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "Messages asks to join")
        name.tap()
        name.typeText("Murtaza")
        let invite = element("msg-setup-invite")
        invite.tap()
        invite.typeText("https://g14.example.ts.net:8443#nx-test")
        element("msg-setup-go").tap()
        let study = element("msg-study-btn")
        XCTAssertTrue(study.waitForExistence(timeout: 10), "joined: Study with friends at the top of the chats")
        // the iPad's sidebar can float over the row's left part (ci-lessons): tap its right end
        study.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    func text(_ id: String, _ words: String) -> XCUIElement {
        app.staticTexts.matching(identifier: id).matching(NSPredicate(format: "label == %@", words)).firstMatch
    }

    /// swipes the page up until the element can be tapped (the iPhone's session and leaderboard are under the room)
    func reach(_ e: XCUIElement) {
        var n = 0
        while !(e.exists && e.isHittable) && n < 6 { app.scrollViews.firstMatch.swipeUp(velocity: .slow); n += 1 }
    }

    func testAStudyGroupWithKyra() {
        openFriends([])
        XCTAssertTrue(app.staticTexts["No study groups yet"].waitForExistence(timeout: 8), "Study with friends opens")
        shot("friends-1-none")
        // where there is room the form stands beside it already
        let title = element("friends-new-name")
        if !title.waitForExistence(timeout: 2) { element("friends-new-btn").tap() }
        XCTAssertTrue(title.waitForExistence(timeout: 8), "the new group's form")
        title.tap()
        title.typeText("IB grind")
        let kyra = app.buttons.matching(identifier: "friends-new-person").matching(NSPredicate(format: "label CONTAINS 'Kyra'")).firstMatch
        XCTAssertTrue(kyra.waitForExistence(timeout: 8), "Kyra to pick")
        kyra.tap()
        shot("friends-2-new")
        element("friends-new-make").tap()
        // her lamp, lit, with what she's on
        XCTAssertTrue(text("friends-member", "Kyra").waitForExistence(timeout: 12), "Kyra has a lamp")
        XCTAssertTrue(text("friends-sum", "1 studying now").waitForExistence(timeout: 12), "Kyra is studying")
        XCTAssertTrue(text("friends-member-what", "Chemistry · Redox").exists, "what she's on")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'friends-member-clock' AND label CONTAINS '1h 35m today'")).firstMatch.exists, "her time today")
        shot("friends-3-room")
        // a 50 minute session: my timer starts with it, no subject; she joins
        let fifty = element("friends-session-50")
        reach(fifty)
        fifty.tap()
        let none = element("msg-session-subject-none")
        if none.waitForExistence(timeout: 4) { none.tap() } // (a timer already running isn't asked)
        XCTAssertTrue(element("friends-session").waitForExistence(timeout: 8), "the session's countdown")
        XCTAssertTrue(element("friends-session-in").waitForExistence(timeout: 5), "I'm in the one I started")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'friends-session-who' AND label BEGINSWITH 'You started 50 minutes, 2 are in'")).firstMatch.waitForExistence(timeout: 10), "Kyra joined")
        XCTAssertTrue(text("friends-sum", "2 studying now").waitForExistence(timeout: 12), "my own lamp is lit: my timer runs")
        shot("friends-4-group")
        // the leaderboard: her week, then her day
        reach(text("friends-board-row", "Kyra"))
        XCTAssertTrue(text("friends-board-row", "Kyra").exists, "she's on the leaderboard")
        XCTAssertTrue(text("friends-board-time", "4h").waitForExistence(timeout: 5), "her week")
        element("friends-range").buttons["Today"].tap()
        XCTAssertTrue(text("friends-board-time", "1h 35m").waitForExistence(timeout: 5), "her time today on the leaderboard")
        // the group's chat: beside it where there is room, else behind its button
        let box = element("msg-box")
        if !box.exists { element("friends-open-chat").tap() }
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the group's chat")
        shot("friends-5-chat")
    }

    func testFourPeople() {
        openFriends(["-NexusTestFriendsFour"])
        XCTAssertTrue(text("friends-sum", "2 studying now").waitForExistence(timeout: 15), "Kyra and Dev study")
        XCTAssertTrue(text("friends-member", "Noor").exists && text("friends-member", "You").exists, "a lamp a person")
        XCTAssertTrue(text("friends-member-what", "Done for today").exists, "Noor reached the goal")
        shot("friends-four-dark")
        let days = text("friends-days", "9 days in a row")
        reach(days)
        XCTAssertTrue(days.exists, "Noor's days in a row")
        shot("friends-four-board-dark")
    }

    func testEightPeople() {
        openFriends(["-NexusTestFriendsEight"])
        XCTAssertTrue(text("friends-sum", "3 studying now").waitForExistence(timeout: 15), "three study")
        XCTAssertTrue(text("friends-member", "Zoya").exists, "all eight have a lamp")
        shot("friends-eight-dark")
    }

    func testASessionToJoin() {
        openFriends(["-NexusTestFriendsSession"])
        let join = element("friends-session-join")
        XCTAssertTrue(join.waitForExistence(timeout: 15), "Kyra's session to join")
        reach(join)
        shot("friends-session-dark")
        join.tap()
        let none = element("msg-session-subject-none")
        if none.waitForExistence(timeout: 4) { none.tap() }
        XCTAssertTrue(element("friends-session-in").waitForExistence(timeout: 8), "I'm in")
    }

    func testStillStudying() {
        launch(["-NexusTestTime", "-NexusTestCheckIn"])
        let ask = app.alerts["Still studying?"].firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 30), "the timer asks")
        XCTAssertTrue(ask.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop it at'")).firstMatch.waitForExistence(timeout: 10), "unanswered for 25 minutes: stop it when it asked")
        shot("friends-6-still-studying")
        ask.buttons["Yes, keep going"].firstMatch.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5), "yes closes it")
        XCTAssertTrue(ask.waitForExistence(timeout: 20), "it asks again after the next stretch")
        ask.buttons["Stop now"].firstMatch.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5), "stopped")
        sleep(8)
        XCTAssertFalse(ask.exists, "a stopped timer doesn't ask")
    }
}

final class StudyFriendsPhoneTests: StudyFriendsTests {
    override class var forPhone: Bool { true }
}
