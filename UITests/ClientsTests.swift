// covers: Sources/Clients/**, NC/Clients.swift, NC/ClientsAccess.swift, NC/ClientsPress.swift, NC/ClientsCourse.swift, NC/ClientsActivity.swift, NC/ClientsOverview.swift, NC/ClientsSample.swift, NC/ClientsBoard.swift, NC/ClientsTryout.swift, NC/ClientsMap.swift, NC/ClientsBuilds.swift, NC/ClientsReady.swift, NC/ClientsProject.swift, NC/ClientsColours.swift, Sources/Screens/YourDay.swift
import XCTest
import UIKit

// covers: NC/ClientsActivityWords.swift, NC/ClientsSittings.swift, NC/ClientsLessons.swift, NC/ClientsKnown.swift, NC/ClientsPersonSide.swift, NC/ClientsVersions.swift

/// Clients (Dec 23 2026, the laptop's Clients) with an invented client in the folder (-NexusTestClients): the list, a client's overview, a person's talk, several
/// drafts (opened, edited, reverted, put away and put back), a new reply, what two co-developers built (looked at, a change's code, who is starting), a request opened in place and its chat, the updates. Unpaired, nothing here can go to a client: the page
/// has no Send. Paired (the simulator's stand-in laptop), he sends, ships and posts, and reads why one was refused. Screenshots are "clients-…" (iPad) and "phone-clients-…" (iPhone), in light and dark.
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

    private func launch(dark: Bool, _ more: [String] = []) {
        mode = dark ? "dark" : "light"
        app.launchArguments = ["-NexusTestClients"] + more + (dark ? ["-NexusTestDark"] : [])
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

    /// The place, from the sidebar (iPad) or its tile on Go (iPhone).
    private func openClients(_ person: String = "asha") {
        if phone {
            let tab = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 20), "no Go tab")
            tab.tap()
            press("launch-search", "no Find on Go")
            let field = app.textFields["go-field"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
            field.tap()
            field.typeText("clients")
            press("go-p-clients", "the box doesn't list Clients")
        } else {
            tapSidebarRow("sidebar-clients", in: app)
        }
        XCTAssertTrue(button("client-person-\(person)").waitForExistence(timeout: 15), "Clients didn't open")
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
        XCTAssertTrue(button("client-overview-person-ravi").waitForExistence(timeout: 8), "Back didn't bring the overview")
        reachInSide(button("client-overview-updates"))
        press("client-overview-updates", "no Updates in the overview")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "client-version").firstMatch.waitForExistence(timeout: 10), "the updates didn't open")
    }

    private func overview() {
        press("client-name-northgate", "the client's name isn't a button")
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 10), "the overview didn't open")
        XCTAssertTrue(button("client-overview-person-ravi").exists, "Ravi isn't in the overview")
        shot("11-overview")
        // beside the page or behind its button on the iPad, under the people on the iPhone
        for (row, what) in [("requests", "Requests"), ("updates", "Updates"), ("access", "Invitations")] {
            let r = button("client-overview-" + row)
            if row != "requests" { reachInSide(r) }
            XCTAssertTrue(r.waitForExistence(timeout: 5), "no \(what) in the overview")
        }
        if phone { shot("11-overview-lower") }
        let close = button("page-side-close")
        if close.exists { close.tap() }
        let asha = button("client-overview-person-asha")
        for _ in 0..<6 where !(asha.exists && asha.isHittable) { page(up: false) }
    }

    /// A row of what stands beside an app's page: a wide iPad has it at the right, a narrower one behind "Updates and more", the iPhone under
    /// the page.
    private func reachInSide(_ e: XCUIElement) {
        let more = button("page-side-open"), side = piece("page-side")
        if !phone, more.exists, !side.exists { more.tap(); _ = side.waitForExistence(timeout: 5) }
        let w = app.windows.firstMatch
        let x: CGFloat = phone || !side.exists ? 0.5 : side.frame.midX / w.frame.width
        reachClear(e, x: x)
    }

    /// Its own project beside its page: a task ticked there, and the project's own page.
    func testItsProject() {
        launch(dark: false)
        openClients()
        press("client-name-northgate", "the client's name isn't a button")
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 10), "the overview didn't open")
        let task = app.staticTexts["Ask which columns the Excel file needs"].firstMatch
        reachInSide(task)
        XCTAssertTrue(task.exists, "the project's task isn't beside its page")
        XCTAssertFalse(button("client-project-start").exists, "it offers to start a project it has")
        shot("20-its-project")
        let close = button("page-side-close")
        if close.exists { close.tap() }
        let opens = button("client-project-page")
        for _ in 0..<8 where !opens.exists { page(up: false) }
        reachClear(opens)
        opens.tap()
        XCTAssertTrue(piece("project-standing").waitForExistence(timeout: 12), "the project's page didn't open")
        shot("23-project-page")
    }

    /// A client without a project: one quiet row starts it.
    func testStartingItsProject() {
        launch(dark: true, ["-NexusTestClientsNoProject"])
        openClients()
        press("client-name-northgate", "the client's name isn't a button")
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 10), "the overview didn't open")
        XCTAssertFalse(button("client-project-page").exists, "it has a project already")
        let start = button("client-project-start")
        reachInSide(start)
        XCTAssertTrue(start.exists, "no row to start its project")
        shot("25-no-project")
        start.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 12), "the project didn't start")
        let close = button("page-side-close")
        if close.exists { close.tap() }
        let opens = button("client-project-page")
        for _ in 0..<8 where !opens.exists { page(up: false) }
        XCTAssertTrue(opens.waitForExistence(timeout: 8), "its page doesn't lead to the project")
        shot("26-started")
    }

    /// The map of the app: a card for each screen, a piece opened, the shared parts, and a screen's open request.
    func testTheMap() {
        launch(dark: false, ["-NexusTestClientsTry", "-NexusTestClientsBoard"])
        map()
        // its request, from the card
        for _ in 0..<8 where !clear(button("client-map-request")) { drag(up: false) }
        press("client-map-request", "no open request on a screen")
        XCTAssertTrue(words("What Claude changed").waitForExistence(timeout: 10), "the request didn't open")
    }

    func testTheMapDark() {
        launch(dark: true, ["-NexusTestClientsTry", "-NexusTestClientsBoard"])
        map()
    }

    private func map() {
        // Nexus Community comes first in the list, so Northgate is below the screen (on the iPad in the list's own column)
        openClients("mila")
        reachClear(button("client-name-northgate"), x: phone ? 0.6 : 0.38)
        press("client-name-northgate", "the client's name isn't a button")
        XCTAssertTrue(button("client-overview-person-asha").waitForExistence(timeout: 10), "the overview didn't open")
        let row = button("client-overview-map")
        shot("40-overview-map")
        reachInSide(row)
        XCTAssertTrue(row.label.contains("6 screens, 2 shared parts"), "the row doesn't say what the map has: \(row.label)")
        row.tap()
        XCTAssertTrue(piece("client-map-screen-orders").waitForExistence(timeout: 10), "the map didn't open")
        XCTAssertTrue(words("Asha asked for it").exists, "it doesn't say who asked for Orders")
        shot("41-map")
        press("client-map-piece-table", "no Table on Orders")
        XCTAssertTrue(app.staticTexts["Screens that have it"].firstMatch.waitForExistence(timeout: 8), "the piece didn't open")
        XCTAssertTrue(app.staticTexts["A list to sort, filter and search"].firstMatch.exists, "it doesn't say what the piece is for")
        shot("42-map-piece")
        press("client-piece-done", "no Done")
        XCTAssertTrue(button("client-piece-done").waitForNonExistence(timeout: 8), "the piece didn't close")
        let table = piece("client-map-shared-table")
        // on the iPad the map is the column at the right: a drag in the middle would scroll the list of clients
        let foot = app.windows.firstMatch.frame.maxY - (phone ? 90 : 60)
        for _ in 0..<14 where !(table.exists && table.frame.maxY < foot) { drag(up: true, x: phone ? 0.5 : 0.75) }
        XCTAssertTrue(table.exists && table.frame.maxY < foot, "the shared parts didn't scroll into view")
        XCTAssertTrue(words("version 1, behind").exists, "it doesn't say Northgate is behind")
        XCTAssertTrue(words("New in version 2").exists, "it doesn't say what is new")
        shot("43-map-shared")
    }

    private func clear(_ e: XCUIElement) -> Bool {
        let h = app.windows.firstMatch.frame.height
        return e.exists && e.frame.midY > h * 0.2 && e.frame.midY < h * 0.8
    }

    /// Changes out to try: the talk's quiet lines, then a request in each state.
    func testTheTryouts() {
        launch(dark: false, ["-NexusTestClientsTry"])
        tryouts()
    }

    func testTheTryoutsDark() {
        launch(dark: true, ["-NexusTestClientsTry"])
        tryouts()
    }

    private func tryouts() {
        openClients()
        press("client-person-asha", "Asha isn't in the list")
        let line = app.descendants(matching: .any).matching(identifier: "client-talk-tryout")
        XCTAssertTrue(line.firstMatch.waitForExistence(timeout: 12), "no quiet line for what went out to try")
        let wrong = line.matching(NSPredicate(format: "label CONTAINS %@", "Asha tried it: not right")).firstMatch
        // the drafts under the talk are long
        for _ in 0..<10 where !clear(wrong) { drag(up: false) }
        XCTAssertTrue(wrong.label.contains("It still prints the page of all branches first."), "her words aren't in the line: \(wrong.label)")
        shot("44-tryout-talk")
        wrong.tap()
        XCTAssertTrue(piece("client-tryout-sent").waitForExistence(timeout: 12), "the line didn't open its request")
        XCTAssertTrue(app.staticTexts["Asha: not right"].firstMatch.exists, "it doesn't say it isn't right")
        shot("45-tryout-wrong")
        for (title, state, says, name) in [
            ("Dates the short way", "making", "Getting it ready for Asha to try", "46-tryout-making"),
            ("Wider names in the list", "sent", "Asha: looks good", "47-tryout-good"),
            ("Phone numbers to press", "failed", "The pages couldn't be made from this change.", "48-tryout-failed"),
            ("Low stock in red", "sent", "Nobody has opened it in 4 days", "49-tryout-untried"),
            ("Totals with two decimals", "ended", "The try-out has ended", "50-tryout-ended"),
        ] {
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'client-request-' AND label CONTAINS %@", title)).firstMatch
            // the list goes back to its top first: the one before may stand above or below
            let list = app.collectionViews.element(boundBy: app.collectionViews.count - 1)
            for _ in 0..<5 where !row.exists { list.swipeDown() }
            reachClear(row)
            XCTAssertTrue(row.exists, "no request \(title)")
            row.tap()
            let said = app.staticTexts[says].firstMatch
            // the one above it closed, so it may have moved up
            if !said.waitForExistence(timeout: 3) { list.swipeDown() }
            reachClear(said)
            XCTAssertTrue(said.exists, "\(title) doesn't say: \(says)")
            XCTAssertTrue(piece("client-tryout-" + state).exists, "\(title) isn't \(state)")
            shot(name)
        }
    }

    /// The Community's board: the asks by votes, the news with Claude's draft changed here, a request that is on it, and who has beta updates.
    func testTheBoard() {
        launch(dark: false, ["-NexusTestClientsBoard"])
        openClients("mila")
        press("client-name-community", "Nexus Community isn't in the list")
        XCTAssertTrue(piece("client-overview").waitForExistence(timeout: 10), "its page didn't open")
        reachInSide(button("client-overview-board"))
        XCTAssertTrue(button("client-overview-board").waitForExistence(timeout: 10), "no Board in the overview")
        shot("20-community")
        button("client-overview-board").tap()
        // a draft waits, so the news is what opens
        XCTAssertTrue(app.staticTexts["client-news-by"].firstMatch.waitForExistence(timeout: 10), "Claude's draft isn't there")
        XCTAssertTrue(words("when you press Send on your laptop").waitForExistence(timeout: 5), "it doesn't say when it goes out")
        XCTAssertFalse(app.buttons["Send to everyone"].exists, "nothing is sent from here")
        shot("21-news")
        press("client-news-edit", "no Edit on the draft")
        let title = app.textFields["client-news-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "the news didn't open")
        title.tap()
        title.typeText("!")
        shot("22-write")
        press("client-news-save", "no Save draft")
        XCTAssertTrue(app.staticTexts["Your draft"].firstMatch.waitForExistence(timeout: 12), "the draft isn't his once he changed it")
        press("client-news-discard", "no Discard")
        XCTAssertTrue(button("client-news-write").waitForExistence(timeout: 10), "no Write news once there is no draft")
        press("client-news-undo", "no Undo")
        XCTAssertTrue(app.staticTexts["Your draft"].firstMatch.waitForExistence(timeout: 10), "Undo didn't bring the draft back")

        let asks = app.segmentedControls.buttons["Asks"].firstMatch
        XCTAssertTrue(asks.waitForExistence(timeout: 5), "no Asks")
        asks.tap()
        let calendar = button("client-board-ask-a-calendar")
        XCTAssertTrue(calendar.waitForExistence(timeout: 8), "the asks didn't open")
        shot("23-asks")
        calendar.tap()
        XCTAssertTrue(words("@mila, @tomas show their name").waitForExistence(timeout: 5), "the ask didn't open in place")
        shot("24-ask")
        press("client-board-work", "no See the request")
        XCTAssertTrue(button("client-request-board").waitForExistence(timeout: 10), "its request doesn't say it is on the board")
        let chat = button("client-open-chat").frame
        XCTAssertTrue(chat.width > 90 && chat.height < 60, "Open the chat isn't one line: \(chat)")
        shot("25-request")

        // a fresh start for the person: each page is pushed on the iPhone
        app.terminate()
        launch(dark: true, ["-NexusTestClientsBoard"])
        openClients("mila")
        press("client-person-ines", "Ines isn't in the list")
        XCTAssertTrue(app.staticTexts["Nothing said yet"].firstMatch.waitForExistence(timeout: 10), "her page didn't open")
        openTheirSide()
        XCTAssertTrue(app.staticTexts["client-person-beta"].firstMatch.waitForExistence(timeout: 8), "it doesn't say she has beta updates")
        XCTAssertTrue(piece("client-person-vote").exists, "what she voted for isn't there")
        shot("26-person")
    }

    /// When someone uses Nexus and how much: the G14 away at first, all of Nexus with its newest day open, earlier days and what they use, then the
    /// course: its card, a lesson opened, and its days.
    func testActivity() {
        launch(dark: false, ["-NexusTestClientsBoard", "-NexusTestHubAway"])
        activity(away: true)
    }

    func testActivityDark() {
        launch(dark: true, ["-NexusTestClientsBoard"])
        activity(away: false)
    }

    /// Someone whose app is from before it told what was open when: their days, and one quiet line on what is missing.
    func testActivityNotKnownYet() {
        launch(dark: false, ["-NexusTestClientsBoard"])
        openActivity("tomas")
        let known = piece("client-activity-known")
        XCTAssertTrue(known.waitForExistence(timeout: 10), "it doesn't say what isn't known")
        XCTAssertTrue(known.label.contains("What was open at each time shows here once"), known.label)
        XCTAssertFalse(piece("client-activity-empty").exists)
        shot("37-activity-known")
        openCourse()
        XCTAssertTrue(known.waitForExistence(timeout: 5), "the course doesn't say what isn't known")
        XCTAssertTrue(known.label.contains("When each lesson was done shows here once"), known.label)
        shot("38-activity-known-course")
    }

    /// What stands beside a chat: a sheet on the iPhone, behind its button on a narrower iPad.
    private func openTheirSide() {
        if phone { return press("client-computers", "no Computers button on the chat") }
        let more = button("page-side-open")
        if !piece("page-side").waitForExistence(timeout: 4), more.exists { more.tap() }
        XCTAssertTrue(piece("page-side").waitForExistence(timeout: 8), "nothing stands beside the chat")
    }

    private func openActivity(_ person: String) {
        openClients(person)
        press("client-person-\(person)", "\(person) isn't in the list")
        openTheirSide()
        XCTAssertTrue(piece("client-person-used").waitForExistence(timeout: 10), "what they use isn't beside their chat")
        press("client-person-use", "no way to when they use it")
        XCTAssertTrue(piece("client-activity").waitForExistence(timeout: 10), "no Activity on their page")
    }

    /// the course: beside All of Nexus, or in its menu where the column is narrow
    private func openCourse() {
        let name = "10-hour intro to physics"
        let choice = piece("client-activity-choice")
        // (what lies under the see-through bar at the top counts as hittable, and the tap goes to the bar)
        for _ in 0..<14 where !(choice.exists && choice.isHittable && choice.frame.minY >= barEnd(over: choice)) { drag(up: false) }
        let segment = app.segmentedControls.buttons[name].firstMatch
        if segment.exists { segment.tap() } else {
            choice.tap()
            let row = app.buttons[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "the course isn't in the menu")
            row.tap()
        }
        XCTAssertTrue(app.staticTexts["client-course-topics"].firstMatch.waitForExistence(timeout: 8), "the course's card isn't there")
    }

    private func activity(away: Bool) {
        openActivity("mila")
        if away {
            XCTAssertTrue(piece("client-activity-problem").waitForExistence(timeout: 10), "it doesn't say the G14 is away")
            shot("30-activity-away")
            press("client-activity-again", "no Try again")
        }
        // (with the G14 away her course's days are there already, under another time)
        let last = app.staticTexts.matching(identifier: "client-activity-last")
        XCTAssertTrue(last.matching(NSPredicate(format: "label BEGINSWITH %@", "Last here yesterday, 4:38 to 5:21 PM")).firstMatch.waitForExistence(timeout: 10), "it doesn't say when she was here last")
        XCTAssertTrue(activityPart("client-activity-fact", "Usually on").exists, "it doesn't say when she is usually on")
        XCTAssertFalse(piece("client-activity-known").exists, "nothing is missing")
        shot("31-activity")
        // the newest day is open
        let lesson = activityPart("client-activity-line", "Constant acceleration")
        XCTAssertTrue(lesson.waitForExistence(timeout: 5), "the day doesn't say which lesson she worked on")
        scroll(to: lesson)
        XCTAssertTrue(activityPart("client-activity-line", "Planner").label.contains("4 tasks ticked"), "nor what she did where")
        shot("32-activity-day")
        let earlier = button("client-activity-earlier")
        scroll(to: earlier)
        let days = app.buttons.matching(identifier: "client-activity-day"), before = days.count
        earlier.tap()
        XCTAssertTrue(gone(earlier), "there are more days still")
        XCTAssertGreaterThan(days.count, before, "no earlier day came")
        scroll(to: piece("client-activity-action"))
        XCTAssertTrue(activityPart("client-activity-place", "10-hour intro to physics").exists, "the course isn't among what she uses")
        shot("33-activity-uses")

        openCourse()
        XCTAssertTrue(activityPart("client-activity-fact", "Last worked on").exists, "it doesn't say when she worked on it last")
        shot("34-activity-course")
        let graphs = activityPart("client-course-lesson", "Motion as graphs")
        scroll(to: graphs)
        XCTAssertTrue(graphs.label.contains("8:27 PM"), graphs.label)
        graphs.tap()
        XCTAssertTrue(piece("client-course-sat").waitForExistence(timeout: 5), "the lesson doesn't open on each time")
        shot("35-activity-lesson")
        let own = activityPart("client-activity-line", "Constant acceleration")
        scroll(to: own)
        XCTAssertTrue(last.firstMatch.label.hasPrefix("Last here yesterday, 5:00 to 5:21 PM"), last.firstMatch.label)
        shot("36-activity-course-day")
    }

    /// where the bars over it end
    private func barEnd(over e: XCUIElement) -> CGFloat {
        let x = e.frame.midX
        return app.navigationBars.allElementsBoundByIndex.map { $0.frame }.filter { $0.minX <= x && x <= $0.maxX }.map { $0.maxY }.max() ?? 0
    }

    private func activityPart(_ id: String, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func gone(_ e: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: e)], timeout: 5) == .completed
    }

    private func scroll(to e: XCUIElement) {
        let w = app.windows.firstMatch
        for _ in 0..<14 where !(e.exists && e.isHittable && e.frame.maxY < w.frame.maxY - 80) { drag(up: true) }
        XCTAssertTrue(e.exists && e.isHittable, "can't scroll to \(e)")
    }

    /// Scrolls what Activity is in: the sheet, or the column at the right of a wide window.
    private func drag(up: Bool, x at: CGFloat = 0.5) {
        let w = app.windows.firstMatch
        let x = piece("client-activity").exists ? (piece("client-activity").frame.midX - w.frame.minX) / w.frame.width : at
        w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.75 : 0.5))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.5 : 0.75)))
    }

    /// Who asks to come in, the codes and where each stands, who came in and what each has. Nothing changes from here.
    func testInvitations() {
        launch(dark: false)
        openClients()
        invitations()
        back()
        openAsha()
        press("client-access-open", "no What they get on her page")
        XCTAssertTrue(app.staticTexts["client-access-has"].firstMatch.waitForExistence(timeout: 8), "what Asha has didn't open")
        XCTAssertTrue(app.staticTexts["Office"].firstMatch.exists, "she isn't on Office")
        press("client-access-done", "no Done")
    }

    func testInvitationsDark() {
        launch(dark: true)
        openClients()
        invitations()
    }

    // MARK: asking the laptop (the simulator's stand-in key and laptop: Sources/Clients/PressStandIn.swift)

    private func pair() {
        press("client-access-northgate", "no Invitations row")
        press("client-press-pair", "no Pair this device")
        XCTAssertTrue(button("client-press-scan-test").waitForExistence(timeout: 8), "no scanner")
        shot("20-pair")
        button("client-press-scan-test").tap()
        XCTAssertTrue(app.staticTexts["Waiting for your laptop"].firstMatch.waitForExistence(timeout: 8), "it doesn't wait for the laptop")
        XCTAssertTrue(words("is paired").waitForExistence(timeout: 12), "the laptop's yes didn't come through")
        shot("21-paired")
        press("client-access-done", "no Done on pairing")
    }

    /// The laptop is off: a new code shows at once and says it waits, and what was asked for waits in its row.
    private func whileTheLaptopIsOff() {
        pair()
        press("client-access-make", "no Invite someone")
        let name = app.textFields["client-give-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8), "the sheet didn't open")
        XCTAssertFalse(button("client-give-go").isEnabled, "it can be made for nobody")
        name.tap()
        name.typeText("Harbour shop\n")
        press("client-give-version-office", "no Office to start from")
        shot("22-invite")
        press("client-give-go", "no Make the invitation")
        let code = app.staticTexts["client-give-code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 10), "the new code doesn't show")
        XCTAssertNotNil(code.label.range(of: "^[0-9A-Z]{4}-[0-9A-Z]{4}$", options: .regularExpression), code.label)
        XCTAssertEqual(piece("client-give-stands").label, "Waiting for your laptop")
        shot("23-new-code")
        press("client-access-done", "no Done on the code")
        XCTAssertTrue(piece("client-press-waits").waitForExistence(timeout: 8), "the new one isn't in the list")
        press("client-access-no", "no Not now for Meera")
        XCTAssertTrue(app.descendants(matching: .any)["Not now, waiting for your laptop"].firstMatch.waitForExistence(timeout: 8), "Not now doesn't wait")
        shot("24-waiting")
    }

    func testPressWhileTheLaptopIsOff() {
        launch(dark: false, ["-NexusTestPressAway"])
        openClients()
        whileTheLaptopIsOff()
    }

    func testPressDark() {
        launch(dark: true, ["-NexusTestPressAway"])
        openClients()
        whileTheLaptopIsOff()
    }

    /// The laptop is on: letting someone in, ending someone's access, and one it says no to.
    func testPress() {
        launch(dark: false)
        openClients()
        pair()
        press("client-access-let", "no Let in for Meera")
        press("client-give-version-everyday", "no Everyday to start from")
        shot("25-let-in")
        press("client-give-go", "no Let Meera in")
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: piece("client-access-ask"))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 20), .completed, "Meera still waits to come in")
        let meera = button("client-access-person-p-7d03")
        reach(meera)
        XCTAssertTrue(meera.exists, "Meera isn't among who came in")
        let tomas = button("client-access-person-p-7d01")
        reach(tomas)
        tomas.tap()
        XCTAssertTrue(button("client-access-end").waitForExistence(timeout: 8), "no End access")
        shot("26-person")
        button("client-access-end").tap()
        // the question's own button: the row that asked has the same words, and either can come first in the tree
        let sure = app.buttons.matching(NSPredicate(format: "label == 'End access' AND identifier != 'client-access-end'")).firstMatch
        XCTAssertTrue(words("At their next check-in").waitForExistence(timeout: 6), "it doesn't say what ending does")
        sure.tap()
        XCTAssertTrue(app.staticTexts["Tomas's access has ended"].firstMatch.waitForExistence(timeout: 15), "his access didn't end")
        press("client-access-done", "no Done on Tomas")
        let lena = button("client-access-person-p-7d02")
        reach(lena)
        lena.tap()
        press("client-access-back", "no Let Lena back in")
        XCTAssertTrue(words("Changed on the laptop since").waitForExistence(timeout: 15), "the laptop's no doesn't show")
        shot("27-refused")
        press("client-press-read", "no OK")
        XCTAssertFalse(words("Changed on the laptop since").waitForExistence(timeout: 2), "it stays after OK")
    }

    // MARK: sending and shipping from here

    /// Paired, and back at the list.
    private func paired(_ row: String = "client-requests-northgate") {
        openClients()
        pair()
        if !button(row).waitForExistence(timeout: 3) || !button(row).isHittable { back() }
    }

    /// A menu's choice: its row is found by its words.
    private func choose(_ words: String, in menu: String) {
        reachClear(button(menu))
        press(menu, "no \(menu)")
        let row = app.buttons[words].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(words) in the menu")
        row.tap()
    }

    /// A reply goes, waits for the laptop, and is in the talk once; a draft goes too. Ravi's is refused, and his words are back to edit.
    func testSendAReply() {
        launch(dark: false)
        paired("client-person-asha")
        openAsha()
        let box = piece("client-reply")
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no reply box")
        XCTAssertTrue(button("client-draft-send").waitForExistence(timeout: 5), "no Send on the draft")
        box.tap()
        app.typeText("It is on its way")
        shot("30-reply")
        press("client-reply-send", "no Send on the reply")
        XCTAssertTrue(piece("client-press-waits").waitForExistence(timeout: 5), "it doesn't wait for the laptop")
        shot("31-sending")
        XCTAssertTrue(piece("client-press-waits").waitForNonExistence(timeout: 15), "the laptop's answer didn't come through")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "It is on its way")).count, 1, "the message shows once")
        shot("32-sent")
        reachClear(button("client-draft-send"))
        press("client-draft-send", "no Send on the draft")
        XCTAssertTrue(piece("client-press-waits").waitForExistence(timeout: 5), "the draft doesn't wait for the laptop")
        XCTAssertTrue(piece("client-press-waits").waitForNonExistence(timeout: 15), "the draft wasn't sent")
        back()
        press("client-person-ravi", "Ravi isn't in the list")
        XCTAssertTrue(box.waitForExistence(timeout: 10), "no reply box for Ravi")
        box.tap()
        app.typeText("Bigger text comes next week")
        press("client-reply-send", "no Send on the reply to Ravi")
        XCTAssertTrue(words("can't take messages yet").waitForExistence(timeout: 15), "it doesn't say why it was refused")
        shot("33-refused")
        press("client-press-again-words", "no Edit again")
        XCTAssertTrue(box.waitForExistence(timeout: 5), "no reply box after Edit again")
        XCTAssertEqual(box.value as? String, "Bigger text comes next week", "his words aren't back")
        shot("34-back-to-edit")
    }

    /// A fix ships after a line that says what it does; one that is stuck starts again.
    func testShipAFix() {
        launch(dark: false)
        paired()
        press("client-requests-northgate", "no Requests row")
        press("client-request-ready", "no fix to look at")
        XCTAssertTrue(piece("client-request-next").waitForExistence(timeout: 8), "it doesn't say what Ship it does")
        reachClear(button("client-do-ship"))
        XCTAssertGreaterThanOrEqual(button("client-do-ship").frame.height, 44)
        shot("35-ship")
        choose("Ask for a change", in: "client-request-more")
        XCTAssertTrue(wordsBox("client-change-text", app).waitForExistence(timeout: 8), "nowhere to say what should change")
        shot("36-change")
        press("client-change-cancel", "no Cancel")
        reachClear(button("client-do-ship"))
        press("client-do-ship", "no Ship it")
        XCTAssertTrue(piece("client-press-waits").waitForExistence(timeout: 5), "it doesn't wait for the laptop")
        shot("37-shipping")
        XCTAssertTrue(button("client-request-shipping").waitForExistence(timeout: 15), "it isn't shipping")
        shot("38-shipped")
    }

    /// A ready version goes to everyone, with the title he changed; then he stops one that went.
    func testSendAnUpdate() {
        launch(dark: true, ["-NexusTestClientsReady"])
        paired("client-updates-northgate")
        press("client-updates-northgate", "no Updates row")
        XCTAssertTrue(piece("client-ready").waitForExistence(timeout: 10), "nothing ready to send")
        shot("39-ready")
        press("client-ready-send", "no Send on the ready version")
        let title = app.textFields["client-send-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8), "the sheet didn't open")
        XCTAssertEqual(piece("client-send-summary").label, "1.4 for Mac and Windows goes to everyone with Northgate Orders.")
        shot("40-send-update")
        press("client-to-everyone", "no Everyone")
        XCTAssertFalse(button("client-send-go").isEnabled, "it can go to nobody")
        press("client-to-asha", "Asha can't be picked")
        XCTAssertTrue(piece("client-send-summary").label.contains("goes to Asha"), piece("client-send-summary").label)
        press("client-send-go", "no Send the update")
        XCTAssertTrue(piece("client-press-waits").waitForExistence(timeout: 8), "it doesn't wait for the laptop")
        shot("41-update-waits")
        XCTAssertTrue(piece("client-ready").waitForNonExistence(timeout: 15), "it is still there to send")
        shot("42-update-sent")
        choose("Stop offering", in: "client-version-more-macos")
        XCTAssertTrue(words("Taken back").waitForExistence(timeout: 15), "the offer didn't stop")
    }

    private func piece(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// brings a row of the open page into sight
    private func reach(_ e: XCUIElement) {
        for _ in 0..<6 where !(e.exists && e.isHittable) { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp() }
    }

    /// The same in a sheet: on the iPad the lists behind it are in the tree too, and the last of them can be one of those, so this
    /// drags the middle of the window, which the sheet covers on both devices.
    private func reachInSheet(_ e: XCUIElement) {
        let w = app.windows.firstMatch
        for _ in 0..<8 where !(e.exists && e.isHittable) {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
        }
    }

    /// A row to press: dragged slowly until it stands clear of the bars at the top and the foot. A swipe goes on by itself and can stop
    /// with the row half under the navigation bar, where it reads as hittable and the tap lands on the bar.
    private func reachClear(_ e: XCUIElement, x: CGFloat = 0.6) {
        let w = app.windows.firstMatch
        let middle = w.frame.minY + w.frame.height * 0.2 ... w.frame.minY + w.frame.height * 0.8
        for _ in 0..<10 where !(e.exists && middle.contains(e.frame.midY)) {
            let down = e.exists && e.frame.midY < middle.lowerBound
            let from = w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: down ? 0.4 : 0.65))
            let to = w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: down ? 0.6 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    private func invitations() {
        press("client-access-northgate", "no Invitations row")
        XCTAssertTrue(piece("client-access-ask").waitForExistence(timeout: 10), "Meera, who asks to come in, isn't there")
        XCTAssertTrue(piece("client-access-invite").exists, "no codes")
        for word in ["Let in", "Not now", "Copy code", "Turn off", "End access"] { XCTAssertFalse(app.buttons[word].exists, "\(word) can't work from here") }
        shot("13-invitations")
        let tomas = button("client-access-person-p-7d01")
        reach(tomas)
        shot("14-came-in")
        tomas.tap()
        XCTAssertTrue(app.staticTexts["client-access-has"].firstMatch.waitForExistence(timeout: 8), "what Tomas has didn't open")
        shot("15-what-he-gets")
        let own = piece("client-access-feature-stock")
        reachInSheet(own)
        XCTAssertTrue(words("Just for Tomas").waitForExistence(timeout: 5) || own.exists, "his own change isn't marked")
        if phone { shot("15-what-he-gets-lower") }
        press("client-access-done", "no Done")
        let office = button("client-access-version-office")
        reach(office)
        office.tap()
        XCTAssertTrue(piece("client-access-feature-charts").waitForExistence(timeout: 8), "the version doesn't list its features")
        shot("16-version")
        press("client-access-done", "no Done on the version")
        let lena = button("client-access-person-p-7d02")
        reach(lena)
        lena.tap()
        XCTAssertTrue(app.staticTexts["Lena's access has ended"].firstMatch.waitForExistence(timeout: 8), "it doesn't say her access ended")
        shot("17-ended")
        press("client-access-done", "no Done on Lena")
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

    /// A row of the people's list: with six people the client's own rows start under its foot.
    private func inList(_ id: String) {
        let person = button("client-person-asha")
        // (the window's own coordinates: the app's are not turned with the iPad, and the drag landed on the sidebar)
        let w = app.windows.firstMatch
        let x = phone || !person.exists ? 0.5 : person.frame.midX / w.frame.width
        let low = w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.75)), high = w.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.55))
        let b = button(id)
        for _ in 0..<6 where !(b.exists && b.isHittable) { low.press(forDuration: 0.05, thenDragTo: high) }
    }

    // MARK: what the co-developers built

    /// Home's Needs you names what co-developers sent, and opens Builds.
    func testBuildsFromHome() {
        launch(dark: false, ["-NexusTestClientsBuilds"])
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
        launch(dark: false, ["-NexusTestClientsBuilds"])
        openClients()
        builds()
    }

    func testBuildsDark() {
        launch(dark: true, ["-NexusTestClientsBuilds"])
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
        inList("client-builds-northgate")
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
        XCTAssertTrue(piece("client-colours").waitForExistence(timeout: 8), "the colours she tried don't show")
        shot("5-request")
        let chat = button("client-open-chat")
        reachClear(chat)
        press("client-open-chat", "no Open the chat")
        XCTAssertTrue(app.staticTexts["Could the orders also go out to Excel?"].firstMatch.waitForExistence(timeout: 12), "the chat didn't open")
        openTheirSide()
        XCTAssertTrue(piece("client-computer").waitForExistence(timeout: 8), "her computers didn't open")
        shot("6-computers")
        press("client-person-use", "no way to her course")
        XCTAssertTrue(app.staticTexts["client-course-topics"].firstMatch.waitForExistence(timeout: 8), "her course doesn't show")
        reachInSheet(piece("client-course-lesson"))
        XCTAssertTrue(piece("client-course-lesson").waitForExistence(timeout: 5), "her lessons don't show")
        shot("12-lessons")
        press("client-activity-done", "no Done on her course")
        if phone { press("client-computers-done", "no Done on her computers") }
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
