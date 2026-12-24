// covers: Sources/Clients/**, Sources/Screens/YourDay.swift, NC/Clients.swift, NC/ClientsBuilds.swift, NC/ClientsCourse.swift, NC/ClientsOverview.swift, NC/ClientsSample.swift
import XCTest
import UIKit

/// Clients (Dec 23 2026, the laptop's Clients) with an invented client in the folder (-NexusTestClients): the list, a client's overview, a person's talk, several
/// drafts (opened, edited, reverted, put away and put back), a new reply, what two co-developers built (looked at, a change's code, who is starting), a request opened in place and its chat, the updates. Nothing here can go to a client: the page
/// has no Send. Screenshots are "clients-…" (iPad) and "phone-clients-…" (iPhone), in light and dark.
class ClientsTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }
    private var mode = "light"

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    private func launch(dark: Bool) {
        mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestClients"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    private func shot(_ name: String) {
        let full = (phone ? "phone-clients-" : "clients-") + name + "-" + mode
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    private func button(_ id: String) -> XCUIElement { app.buttons.matching(identifier: id).firstMatch }

    private func press(_ id: String, _ why: String) {
        let b = button(id)
        XCTAssertTrue(b.waitForExistence(timeout: 12), why)
        b.tap()
    }

    /// A place by the iPad's sidebar, or by the iPhone's Go and its Find.
    private func place(_ name: String, sidebar: String) {
        guard phone else { return tapSidebarRow(sidebar, in: app) }
        let tab = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "no Go tab")
        tab.tap()
        press("launch-search", "no Find on Go")
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(name)
        press("go-p-\(name)", "the box doesn't list \(name)")
    }

    private func openClients() {
        place("clients", sidebar: "sidebar-clients")
        XCTAssertTrue(button("client-person-asha").waitForExistence(timeout: 15), "Clients didn't open")
    }

    /// back to the list on the iPhone; the iPad has it beside the page
    private func back() {
        guard phone else { return }
        let b = app.navigationBars.buttons["Clients"].firstMatch
        if b.waitForExistence(timeout: 4) { b.tap() } else { app.navigationBars.buttons["Back"].firstMatch.tap() }
        XCTAssertTrue(button("client-person-asha").waitForExistence(timeout: 8), "didn't go back to the list")
    }

    private func openAsha() {
        press("client-person-asha", "Asha isn't in the list")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "her talk didn't open")
    }

    private var lines: XCUIElementQuery { app.buttons.matching(identifier: "client-draft-line") }

    private func waitLines(_ n: Int, _ why: String) {
        let e = expectation(for: NSPredicate { [lines] _, _ in lines.count == n }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [e], timeout: 12), .completed, why)
    }

    private func words(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Claude's second draft, which he has changed: a line until it is pressed.
    private func openSecond() {
        let second = lines.matching(NSPredicate(format: "label CONTAINS %@", "The total on Orders")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 8), "no line for the second draft")
        second.tap()
        XCTAssertTrue(app.staticTexts["client-draft-edited"].firstMatch.waitForExistence(timeout: 8), "the second draft didn't open, or doesn't say Edited")
        XCTAssertTrue(button("client-draft-revert").exists, "no Revert on a changed draft")
    }

    /// Three drafts wait: one is open, the others are a line each.
    func testTheDrafts() {
        launch(dark: false)
        openClients()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'client-person-asha' AND label CONTAINS '3 drafts'")).firstMatch.waitForExistence(timeout: 5), "the list doesn't count her drafts")
        shot("1-list")
        openAsha()
        XCTAssertTrue(app.staticTexts["Claude's draft"].firstMatch.waitForExistence(timeout: 8), "no draft of Claude's")
        waitLines(2, "the other two drafts aren't a line each")
        XCTAssertFalse(app.buttons["Send"].exists, "nothing is sent from here")
        XCTAssertFalse(button("client-draft-revert").exists, "Revert on a draft he hasn't changed")
        shot("2-person")

        press("client-draft-edit", "no Edit on the draft")
        let box = app.descendants(matching: .any).matching(identifier: "client-draft-box").firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "the words didn't become a box")
        box.tap()
        box.typeText(" By Friday.")
        XCTAssertTrue(button("client-draft-revert").waitForExistence(timeout: 5), "no Revert once the words differ")
        shot("3-editing")
        press("client-draft-save", "no Save")
        XCTAssertTrue(app.staticTexts["client-draft-edited"].firstMatch.waitForExistence(timeout: 10), "a changed draft doesn't say Edited")
        XCTAssertTrue(words("By Friday.").waitForExistence(timeout: 5), "the edit wasn't saved")
        XCTAssertTrue(app.staticTexts["Claude's draft"].firstMatch.exists, "it is still Claude's")
        let writeReply = app.descendants(matching: .any).matching(identifier: "client-reply").firstMatch
        let inSight = expectation(for: NSPredicate { [app] _, _ in
            let revert = app.buttons["client-draft-revert"].firstMatch
            return revert.exists && writeReply.exists && revert.frame.maxY <= writeReply.frame.minY
        }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [inSight], timeout: 8), .completed, "the saved draft's buttons are under the reply box")
        shot("4-edited")

        press("client-draft-revert", "no Revert to original")
        XCTAssertTrue(app.staticTexts[Self.first].firstMatch.waitForExistence(timeout: 10), "Claude's words didn't come back")
        XCTAssertTrue(app.staticTexts["client-draft-edited"].firstMatch.waitForNonExistence(timeout: 5), "it still says Edited")
        press("client-revert-undo", "no Undo after Revert")
        XCTAssertTrue(words("By Friday.").waitForExistence(timeout: 10), "Undo didn't bring the edit back")

        openSecond()
        XCTAssertEqual(lines.count, 2, "more than one draft is open")
        shot("8-edited-draft")
        press("client-draft-not-now", "no Not now on the draft")
        waitLines(1, "Not now didn't take away just the one")
        press("client-draft-undo", "no Undo after Not now")
        waitLines(2, "Undo didn't bring the draft back")
    }

    private static let first = "Thank you, I can see it. I'm fixing the total now. And yes to Excel: which columns do you want in it?"

    /// A reply of his own beside Claude's drafts.
    func testANewReply() {
        launch(dark: false)
        openClients()
        openAsha()
        let reply = app.descendants(matching: .any).matching(identifier: "client-reply").firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 8), "no Write a reply while drafts wait")
        reply.tap()
        reply.typeText("I'll ring you at four.")
        shot("9-new-reply")
        press("client-reply-keep", "no Keep draft")
        XCTAssertTrue(app.staticTexts["I'll ring you at four."].firstMatch.waitForExistence(timeout: 10), "the reply isn't a draft")
        XCTAssertTrue(app.staticTexts["Your draft"].firstMatch.exists, "it isn't his")
        waitLines(3, "the other drafts are gone")
        shot("10-your-draft")
    }

    /// Its name opens the overview: people, requests, updates, each opening its page.
    func testTheOverview() {
        launch(dark: false)
        openClients()
        overview()
        press("client-overview-person-asha", "Asha isn't in the overview")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "her talk didn't open")
        guard phone else { return }
        // Back is the overview again, then the list
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 8), "Back didn't bring the overview")
        reach("client-overview-updates")
        press("client-overview-updates", "no Updates in the overview")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "client-version").firstMatch.waitForExistence(timeout: 10), "the updates didn't open")
    }

    private func overview() {
        press("client-name-northgate", "the client's name isn't a button")
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 10), "the overview didn't open")
        XCTAssertTrue(button("client-overview-person-ravi").exists, "Ravi isn't in the overview")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'client-overview-person-sam' AND label CONTAINS 'Co-developer'")).firstMatch.exists, "the overview doesn't mark Sam")
        shot("11-overview")
        reach("client-overview-requests")
        reach("client-overview-builds")
        reach("client-overview-updates")
        let asha = button("client-overview-person-asha")
        // clear of the bar at the top too, where the tap would land on Back
        let bar: CGFloat = app.frame.height * 0.25
        for _ in 0..<4 where !(asha.exists && asha.isHittable && asha.frame.midY > bar) { page(up: false) }
    }

    /// Drags the open page, which on the iPad is the right part of the window: a swipe on the window would take the list beside it.
    private func page(up: Bool) {
        let x: CGFloat = phone ? 0.5 : 0.75
        let (low, high) = (app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.75)), app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)))
        if up { low.press(forDuration: 0.05, thenDragTo: high) } else { high.press(forDuration: 0.05, thenDragTo: low) }
    }

    /// A row further down the page: a list's rows out of sight aren't there yet.
    private func reach(_ id: String) {
        let b = button(id)
        for _ in 0..<4 where !(b.exists && b.isHittable) { page(up: true) }
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(id) on the page")
    }

    // MARK: what the co-developers built

    /// Home's Needs you names what co-developers sent, and opens Builds.
    func testBuildsFromHome() {
        launch(dark: false)
        place("home", sidebar: "sidebar-Home")
        let row = button("needs-you-clients-builds-northgate")
        _ = row.waitForExistence(timeout: 15)
        for _ in 0..<6 where !row.exists || !row.isHittable { page(up: true) }
        XCTAssertTrue(row.exists, "Home doesn't name the new builds")
        XCTAssertTrue(row.label.contains("builds to look at") && row.label.contains("Sam"), row.label)
        shot("builds-0-home")
        row.tap()
        XCTAssertTrue(button("client-feature-habits").waitForExistence(timeout: 15), "the row didn't open Builds")
    }

    func testBuilds() {
        launch(dark: false)
        openClients()
        builds()
    }

    func testBuildsDark() {
        launch(dark: true)
        openClients()
        builds()
    }

    private func labelled(_ id: String, _ part: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, part)).firstMatch
    }

    /// one page back: the bar's button on the iPhone, the page's own on the iPad
    private func up() {
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() } else { press("client-builds-back", "no way back on the page") }
    }

    /// The open feature scrolled until this is in sight.
    private func bring(_ e: XCUIElement, _ why: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 8), why)
        let page = app.scrollViews["client-feature"].firstMatch
        // well above the foot, where a tap can miss
        let foot = app.frame.height * 0.8
        for _ in 0..<8 where !e.isHittable || e.frame.midY > foot { page.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.isHittable, why + " in sight")
    }

    private func builds() {
        // Sam's two new builds count at his row and at Builds
        XCTAssertTrue(labelled("client-person-sam", "Co-developer").waitForExistence(timeout: 8), "the list doesn't mark Sam")
        XCTAssertTrue(labelled("client-person-sam", "2 new builds").exists, "Sam's new builds aren't counted")
        XCTAssertFalse(labelled("client-person-asha", "Co-developer").exists, "Asha isn't one")
        XCTAssertTrue(labelled("client-builds-northgate", "2 new").exists, "Builds has no count")
        shot("builds-1-list")

        press("client-builds-northgate", "no Builds row")
        let starting = app.staticTexts["client-starting"].firstMatch
        XCTAssertTrue(starting.waitForExistence(timeout: 12), "nothing says Sam is starting")
        XCTAssertTrue(starting.label.contains("Sam is starting"), starting.label)
        XCTAssertTrue(button("client-feature-my-tide-times").waitForExistence(timeout: 5), "Mina's new feature isn't listed")
        shot("builds-2-features")
        press("client-starting-ok", "no OK")
        XCTAssertTrue(starting.waitForNonExistence(timeout: 8), "OK didn't take the notice away")

        press("client-feature-habits", "Habits isn't listed")
        XCTAssertTrue(button("client-build-person-sam").waitForExistence(timeout: 10), "Sam's build isn't there")
        XCTAssertTrue(button("client-build-person-mina").exists, "Mina's build isn't beside it")
        XCTAssertTrue(app.staticTexts["client-build-new"].firstMatch.waitForExistence(timeout: 5), "Sam's build doesn't say New")
        shot("builds-3-feature")
        press("client-build-rounds", "no rounds")
        XCTAssertTrue(words("The first one is a bit rough.").waitForExistence(timeout: 5), "the first round's note doesn't show")
        shot("builds-4-rounds")
        press("client-build-rounds", "the rounds don't close")

        let code = labelled("client-change-code", "The longest streak")
        bring(code, "no code for the streak")
        code.tap()
        XCTAssertTrue(app.staticTexts["client-code-file"].firstMatch.waitForExistence(timeout: 10), "the code didn't open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added: ' AND label CONTAINS 'habit-best'")).firstMatch.exists, "the added line isn't there")
        XCTAssertTrue(app.staticTexts["client-code-standins"].firstMatch.exists, "it doesn't say what the names are")
        shot("builds-5-code")
        up()

        let said = app.staticTexts["client-change-said"].firstMatch
        bring(said, "what he asked Mina")
        for mark in ["In Nexus since", "Left ", "You asked for a change"] {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == 'client-change-mark' AND label BEGINSWITH %@", mark)).firstMatch.exists, "no mark: \(mark)")
        }
        XCTAssertTrue(app.staticTexts["client-change-also"].firstMatch.exists, "it doesn't say who else changed the same lines")
        shot("builds-6-answers")

        // looked at: the counts are gone
        if phone { up(); up() }
        XCTAssertTrue(button("client-builds-northgate").waitForExistence(timeout: 8), "didn't go back to the list")
        let none = expectation(for: NSPredicate { [app] _, _ in
            app.buttons.matching(NSPredicate(format: "identifier IN {'client-builds-northgate', 'client-person-sam'} AND label CONTAINS ' new'")).count == 0
        }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [none], timeout: 12), .completed, "the new builds still count after he looked")

        // from his chat: the line opens what he is starting
        press("client-person-sam", "Sam isn't in the list")
        XCTAssertTrue(app.staticTexts["client-codev-level"].firstMatch.waitForExistence(timeout: 12), "his page doesn't say what he builds with")
        XCTAssertTrue(app.staticTexts["client-codev-level"].firstMatch.label.contains("Building kit"), "Sam has the kit")
        XCTAssertTrue(button("client-person-builds").exists, "no Builds on his page")
        let line = labelled("client-build-line", "is starting Mood log")
        XCTAssertTrue(line.waitForExistence(timeout: 8), "the talk doesn't say what he starts")
        shot("builds-7-sam")
        line.tap()
        XCTAssertTrue(app.staticTexts["Nothing sent yet."].firstMatch.waitForExistence(timeout: 12), "the line didn't open the build")
        shot("builds-8-starting")
        guard phone else { return }
        up()
        press("client-person-builds", "Back didn't bring his chat")
        XCTAssertTrue(button("client-feature-habits").waitForExistence(timeout: 10), "his builds didn't open")
        XCTAssertFalse(button("client-feature-my-tide-times").exists, "Mina's build is with his")
    }

    func testRequestsAndUpdates() {
        launch(dark: false)
        openClients()
        walk()
    }

    func testDark() {
        launch(dark: true)
        openClients()
        shot("1-list")
        overview()
        back()
        openAsha()
        shot("2-person")
        openSecond()
        shot("8-edited-draft")
        back()
        walk()
    }

    /// A request in Look at these, its chat, the person's computers, the updates.
    private func walk() {
        press("client-requests-northgate", "no Requests row")
        press("client-request-ready", "no fix to look at")
        XCTAssertTrue(app.staticTexts["What Claude changed"].firstMatch.waitForExistence(timeout: 8), "the request didn't open in place")
        XCTAssertTrue(app.staticTexts["client-request-laptop"].firstMatch.waitForExistence(timeout: 5), "it doesn't say where to ship it")
        XCTAssertFalse(app.buttons["Ship it"].exists, "nothing ships from here")
        shot("5-request")
        let chat = button("client-open-chat")
        for _ in 0..<4 where !(chat.exists && chat.isHittable) { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp() }
        press("client-open-chat", "no Open the chat")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "the chat didn't open")
        // a wide window has the computers beside the talk
        let computers = button("client-computers")
        if computers.waitForExistence(timeout: 4) {
            computers.tap()
            let done = button("client-computers-done")
            XCTAssertTrue(done.waitForExistence(timeout: 8), "the computers didn't open")
            XCTAssertTrue(app.staticTexts["client-course-topics"].firstMatch.waitForExistence(timeout: 5), "her course doesn't show")
            shot("6-computers")
            press("client-course-each", "no Each lesson")
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "client-course-lesson").firstMatch.waitForExistence(timeout: 5), "the lessons didn't open")
            shot("12-lessons")
            done.tap()
        }
        back()
        press("client-updates-northgate", "no Updates row")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "client-version").firstMatch.waitForExistence(timeout: 10), "no version listed")
        shot("7-updates")
    }
}

/// The same on the iPhone, where each page is pushed.
final class ClientsPhoneTests: ClientsTests {
    override class var forPhone: Bool { true }
}
