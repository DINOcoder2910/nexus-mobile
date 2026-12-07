// covers: Sources/Messages/StudyFriends.swift, Sources/Messages/MsgRelayFake.swift, Sources/Time/TimerCheckIn.swift, NC/StudyFold.swift
import XCTest
import UIKit

/// Study with friends (Messages › the timer button) with the pretend relay's Kyra (-NexusTestMessages, MsgRelayFake): a study
/// group with her, her time today on the leaderboard, her studying now, a 50 minute session she joins, the group's chat; and the
/// timer's "Still studying?" (-NexusTestTime -NexusTestCheckIn: it asks every 5 seconds). "friends-…" / "phone-friends-…" shots.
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
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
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
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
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

    func testAStudyGroupWithKyra() {
        launch(["-NexusTestMessages"])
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
        XCTAssertTrue(study.waitForExistence(timeout: 10), "joined: Study with friends in the toolbar")
        // to the right of its middle: on the iPad the list's row starts under the floating sidebar, so it never reads
        // hittable (train 4 run 8)
        study.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).tap()
        let new = element("friends-new-btn")
        XCTAssertTrue(new.waitForExistence(timeout: 8), "Study with friends opens")
        shot("friends-1-none")
        new.tap()
        let kyra = app.buttons.matching(identifier: "friends-new-person").matching(NSPredicate(format: "label CONTAINS 'Kyra'")).firstMatch
        XCTAssertTrue(kyra.waitForExistence(timeout: 8), "Kyra to pick")
        kyra.tap()
        let title = element("friends-new-name")
        title.tap()
        title.typeText("IB grind")
        shot("friends-2-new")
        element("friends-new-make").tap()
        let group = app.staticTexts.matching(identifier: "friends-group-row").matching(NSPredicate(format: "label == 'IB grind'")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 10), "the study group is listed")
        XCTAssertTrue(app.staticTexts["2 people · 1 studying"].waitForExistence(timeout: 12), "Kyra is studying")
        shot("friends-3-groups")
        group.tap()
        // her studying now, and her 1h 35m today on the leaderboard
        let her = app.staticTexts.matching(identifier: "friends-member").matching(NSPredicate(format: "label == 'Kyra'")).firstMatch
        XCTAssertTrue(her.waitForExistence(timeout: 8), "Kyra under Studying now")
        XCTAssertTrue(app.staticTexts["Chemistry · Redox"].exists, "what she's on")
        XCTAssertTrue(app.staticTexts["1h 35m"].waitForExistence(timeout: 5), "her time today on the leaderboard")
        XCTAssertTrue(app.staticTexts.matching(identifier: "friends-board-row").matching(NSPredicate(format: "label == 'Kyra'")).firstMatch.exists, "she's on the leaderboard")
        // a 50 minute session: she joins
        element("friends-session-50").tap()
        XCTAssertTrue(element("friends-session").waitForExistence(timeout: 8), "the session's countdown")
        XCTAssertTrue(element("friends-session-in").exists, "I'm in the one I started")
        XCTAssertTrue(app.staticTexts["50 min · 2 in"].waitForExistence(timeout: 10), "Kyra joined")
        shot("friends-4-group")
        // the week
        element("friends-range").buttons["This week"].tap()
        XCTAssertTrue(app.staticTexts["4h"].waitForExistence(timeout: 5), "her week")
        element("friends-open-chat").tap()
        XCTAssertTrue(element("msg-box").waitForExistence(timeout: 8), "the group's chat")
        shot("friends-5-chat")
    }

    func testStillStudying() {
        launch(["-NexusTestTime", "-NexusTestCheckIn"])
        let ask = app.alerts["Still studying?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 30), "the timer asks")
        XCTAssertTrue(ask.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop it at'")).firstMatch.exists, "unanswered for 25 minutes: stop it when it asked")
        shot("friends-6-still-studying")
        // firstMatch: the alert can list each button twice, one inside the other (train 4 run 8, the second ask)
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
