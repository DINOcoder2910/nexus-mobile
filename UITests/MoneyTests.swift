// covers: Sources/Money/*.swift, Sources/Common/TestHooks+Money.swift, NC/{MoneyMap,MoneyIdeas,MoneyTried,MoneyTable}.swift, Sources/Screens/ProjectPart.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Money (Dec 27 2026, the laptop's redesign: ideas, samples, messages, in and out), on sample data: Set up reads the Money ideas brief,
/// a next step typed on an idea's page goes to Needs you and Done takes it off; with fifteen ideas (`-NexusTestMoney`) the pictures, the
/// stages, an idea's page with its bid and files, Go through them, and what is set aside. It needs a core with `selling`, `stages` and
/// `aside` (nexus claude/project-thread-9tydmn). Screenshots are "money-…" (iPad) and "phone-money-…" (iPhone).
class MoneyPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = name.contains("testWithStreams") ? ["-NexusTestMoney"] : []
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-money-" : "money-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Go anywhere (the iPhone's row on Subjects, the iPad's button over the sidebar), "money" typed, its row picked.
    func openMoney(_ words: String = "money", row: String = "go-p-money") {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[row].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list \(row)")
        b.tap()
        sleep(1)
    }

    func testWhatToDoNow() {
        openMoney()
        // testBrandPage runs first on the same simulator and may have set the streams up already (the sample folder is shared)
        let setUp = el("money-setup-go")
        if setUp.waitForExistence(timeout: 10) {
            shot("1-setup")
            setUp.tap()
        }
        let idea = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'money-idea-'")).firstMatch
        XCTAssertTrue(down(to: idea), "no idea worth a look")
        let id = String(idea.identifier.dropFirst("money-idea-".count))
        idea.tap()
        let next = el("money-next-\(id)")
        XCTAssertTrue(next.waitForExistence(timeout: 10), "its page has no next step to type")
        next.tap()
        next.typeText("List 10 shops you know\n")
        XCTAssertTrue(el("money-idea-did").waitForExistence(timeout: 10), "the step isn't kept")
        shot("2-page")
        goBack()
        let now = el("money-now-\(id)")
        XCTAssertTrue(up(to: now), "the next step isn't in Needs you")
        shot("2-now")
        let done = el("money-did-\(id)")
        XCTAssertTrue(done.exists, "no Done")
        done.tap()
        XCTAssertTrue(now.waitForNonExistence(timeout: 10), "Done didn't take it off")
        shot("3-done")
        let weigh = el("money-weigh-open")
        XCTAssertTrue(down(to: weigh), "the captured link doesn't wait to be weighed")
        weigh.tap()
        // a press that only stops the list's slide opens nothing
        if !el("money-weigh-row").waitForExistence(timeout: 4) && weigh.exists { weigh.tap() }
        XCTAssertTrue(down(to: el("money-weigh-row")), "the captured link isn't under To weigh")
    }

    /// Money in: a sale logged by hand is counted at the top, taken back with Undo, and an entry's x takes it off
    func testWithStreamsMoneyIn() {
        openMoney()
        part("In and out")
        let amount = app.textFields["income-amount"].firstMatch
        XCTAssertTrue(down(to: amount), "no place to log what came in")
        // well inside the screen: at its very edge the tap missed the box
        if amount.frame.maxY > app.windows.firstMatch.frame.height * 0.7 { page().swipeUp(velocity: .slow) }
        amount.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 4) { amount.tap() }
        amount.typeText("24.50")
        let what = app.textFields["income-what"].firstMatch
        what.tap()
        what.typeText("Second pack sale")
        shot("in-1-typed")
        let entries = app.descendants(matching: .any).matching(identifier: "income-entry")
        what.typeText("\n")
        let new = app.staticTexts["$24.50"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 12), "the sale isn't in the list")
        XCTAssertEqual(entries.count, 3)
        shot("in-2-logged")
        let undo = app.buttons["income-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 4), "no Undo")
        undo.tap()
        XCTAssertTrue(new.waitForNonExistence(timeout: 12), "Undo left the sale")
        app.buttons.matching(identifier: "income-remove").firstMatch.tap()
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: entries)
        waitForExpectations(timeout: 12)
        XCTAssertTrue(up(to: el("money-earned")), "what came in isn't at the top")
        XCTAssertEqual(el("money-earned").label.contains("$12"), true, "the sum doesn't say what is left: \(el("money-earned").label)")
    }

    /// fifteen ideas: what needs him, the pictures, an idea's page with its samples, a bid sent and put back, and its files; then dark.
    /// The testWithStreams ones are last by name: their streams stay in the sample folder the other tests share.
    func testWithStreams() {
        openMoney()
        let shops = "websites-for-shops-you-know"
        XCTAssertTrue(el("money-now-\(shops)").waitForExistence(timeout: 10), "the step due first doesn't lead")
        shot("streams-1-top")
        // (four wait on him: three show, one behind the line)
        let more = el("money-more-steps")
        XCTAssertTrue(down(to: more), "no smaller things")
        XCTAssertFalse(el("money-now-channel").exists, "the last step shows before it is asked for")
        more.tap()
        XCTAssertTrue(el("money-now-channel").waitForExistence(timeout: 5), "the rest of the steps didn't open in place")
        let card = el("money-card-\(shops)")
        XCTAssertTrue(down(to: card), "no picture card for the idea with bids")
        XCTAssertTrue(card.label.contains("1 email and 2 bids ready"), "the card says: \(card.label)")
        shot("streams-2-pictures")
        clear(card)
        card.tap()
        XCTAssertTrue(el("money-idea-title").waitForExistence(timeout: 10), "its page didn't open")
        XCTAssertTrue(el("money-sample-copy").waitForExistence(timeout: 10), "the sample's link can't be copied")
        shot("idea-1-top")
        el("money-thumb-s2").tap()
        XCTAssertTrue(el("money-sample-copy").waitForNonExistence(timeout: 5), "the second sample has no link to copy")
        reveal("money-row-bid-b1").tap()
        XCTAssertTrue(el("money-bid-copy").waitForExistence(timeout: 8), "the bid didn't open")
        XCTAssertTrue(el("money-bid-open").exists, "no Open the job")
        shot("idea-2-bid")
        el("money-bid-sent").tap()
        XCTAssertTrue(el("money-bid-talking").waitForExistence(timeout: 12), "I sent it isn't kept")
        XCTAssertTrue(el("money-talk-state").label.contains("Bid sent"), "the bid doesn't say it was sent")
        el("money-talk-close").tap()
        reveal("money-file-emails.md")
        shot("idea-3-files")
        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        XCTAssertTrue(down(to: el("money-card-\(shops)")), "Money isn't up in dark")
        shot("streams-5-dark")
    }

    /// The same ideas by how far each has got, found by a word, set aside with its way back, and beside the open one on the iPad.
    func testWithStreamsViews() {
        openMoney()
        XCTAssertTrue(el("money-count").waitForExistence(timeout: 10) || down(to: el("money-count")), "no ideas counted")
        look("Stages")
        XCTAssertTrue(down(to: el("money-stage-making")), "no Being made")
        shot("views-1-stages")
        XCTAssertTrue(down(to: el("money-stage-rest")), "no Not started yet")
        XCTAssertTrue(up(to: el("money-find")), "no Find")
        el("money-find").tap()
        app.typeText("telescope\n")
        XCTAssertTrue(el("money-idea-telescope").waitForExistence(timeout: 6), "Find doesn't find an idea with only a title")
        XCTAssertFalse(el("money-idea-diagrams").exists, "Find lists one without the word")
        shot("views-2-find")
        el("money-idea-telescope").tap()
        XCTAssertTrue(el("money-idea-more").waitForExistence(timeout: 8), "its page didn't open")
        el("money-idea-more").tap()
        let put = app.buttons["Set aside"].firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 5), "an idea can't be set aside from its page")
        put.tap()
        goBack()
        let back = el("money-back-telescope")
        XCTAssertTrue(back.waitForExistence(timeout: 12), "no Bring back")
        shot("views-3-aside")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 12), "Bring back left it aside")
        guard !phone else { return }
        app.buttons["Clear"].firstMatch.tap()
        look("List")
        let item = el("money-item-ad-remakes")
        XCTAssertTrue(item.waitForExistence(timeout: 8), "no list beside")
        item.tap()
        XCTAssertTrue(el("money-row-e1").waitForExistence(timeout: 10), "the open one doesn't show who it went to")
        shot("views-4-list")
        look("Pictures")
    }

    /// One idea at a time: a swipe each way, Start it, Undo, and Close keeps what was done.
    func testWithStreamsThrough() {
        openMoney()
        let go = el("money-go-through")
        XCTAssertTrue(down(to: go), "no way to go through them")
        clear(go)
        go.tap()
        let card = el("money-through-card"), at = el("money-through-at")
        XCTAssertTrue(card.waitForExistence(timeout: 8), "no idea to look at")
        shot("through-1-first")
        card.swipeRight()
        XCTAssertTrue(says(at, "2 of"), "a swipe right doesn't keep it: \(at.label)")
        card.swipeLeft()
        XCTAssertTrue(says(at, "3 of"), "a swipe left doesn't set it aside: \(at.label)")
        el("money-through-undo").tap()
        XCTAssertTrue(says(at, "2 of"), "Undo doesn't go back: \(at.label)")
        for _ in 0..<40 where el("money-through-keep").exists { el("money-through-keep").tap() }
        XCTAssertTrue(el("money-through-sum").waitForExistence(timeout: 8), "no end")
        XCTAssertTrue(el("money-through-sum").label.contains("0 set aside"), "the end says: \(el("money-through-sum").label)")
        shot("through-2-end")
        el("money-through-done").tap()
        XCTAssertTrue(el("money-facts").waitForExistence(timeout: 10) || up(to: el("money-facts")), "Money didn't come back")
    }

    /// every sample with its idea, and every email and bid as one list with What works beside it
    func testWithStreamsMessages() {
        openMoney()
        part("Samples")
        XCTAssertTrue(el("money-sample-s1").waitForExistence(timeout: 10), "no samples")
        shot("samples")
        part("Messages")
        XCTAssertTrue(el("money-row-e1").waitForExistence(timeout: 10), "the sent email isn't listed")
        XCTAssertTrue(down(to: el("money-row-bid-b2")), "a bid isn't listed with the emails")
        shot("messages-1-all")
        XCTAssertTrue(up(to: app.buttons["What works"].firstMatch), "no What works")
        app.buttons["What works"].firstMatch.tap()
        XCTAssertTrue(down(to: app.staticTexts["Short first lines get read"].firstMatch), "what was learned isn't under What works")
        shot("messages-2-works")
    }

    /// up from the screen's foot, where the app's own bar takes the tap
    func clear(_ e: XCUIElement) {
        if e.frame.maxY > app.windows.firstMatch.frame.height * 0.75 { page().swipeUp(velocity: .slow) }
    }

    private func part(_ name: String) {
        // (the sidebar has a Messages too: only the switch's own)
        let b = el("money-part").buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), "no \(name) in the switch")
        b.tap()
    }

    private func look(_ name: String) {
        let b = el("money-look").buttons[name].firstMatch
        XCTAssertTrue(down(to: b), "no \(name) among the views")
        clear(b)
        b.tap()
    }

    private func says(_ e: XCUIElement, _ words: String) -> Bool {
        let there = expectation(for: NSPredicate(format: "label BEGINSWITH %@", words), evaluatedWith: e)
        return XCTWaiter().wait(for: [there], timeout: 6) == .completed
    }

    private func goBack() { app.navigationBars.buttons["Money"].firstMatch.exists ? app.navigationBars.buttons["Money"].firstMatch.tap() : app.navigationBars.buttons.element(boundBy: 0).tap() }

    /// an idea's page is no list: drags it a part at a time until the element is well inside the screen
    @discardableResult private func reveal(_ id: String) -> XCUIElement {
        let e = el(id)
        for _ in 0..<16 {
            if e.exists && e.isHittable && e.frame.midY < app.frame.height * 0.8 { return e }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)))
            usleep(500_000)
        }
        XCTAssertTrue(e.exists && e.isHittable, "\(id) isn't on the page")
        return e
    }

    /// opens the stream with its notes. (A `-NexusTest…` launch starts on the first view, as the list, and keeps neither.)
    func testWithStreamsTable() {
        openMoney()
        let asTable = app.buttons["money-table"].firstMatch
        XCTAssertTrue(asTable.waitForExistence(timeout: 10), "no way to every stream in a table")
        asTable.tap()
        let gone = app.buttons["table-view-gone"].firstMatch
        XCTAssertTrue(down(to: app.buttons["table-view-open"].firstMatch), "the streams have no views")
        // (the last of five: on the iPhone it waits past the strip's end)
        for _ in 0..<3 where !(gone.exists && gone.isHittable) { el("table-views").swipeLeft() }
        XCTAssertTrue(gone.exists, "no Done and cut among the table's views")
        gone.tap()
        XCTAssertTrue(el("money-stream-resale").waitForExistence(timeout: 6), "the cut stream isn't under Done and cut")
        XCTAssertFalse(el("money-stream-market-app").exists, "an open stream is under Done and cut")
        shot("table-1-gone")
        app.buttons["table-view-open"].firstMatch.tap()
        XCTAssertTrue(el("money-stream-resale").waitForNonExistence(timeout: 6), "a cut stream is under Current")
        app.addTableCondition("tier", "table-option-watch", phone: phone)
        XCTAssertTrue(el("money-stream-diagrams").waitForExistence(timeout: 6), "the Watch streams aren't listed")
        XCTAssertFalse(el("money-stream-market-app").exists, "a Check first stream is listed under Watch")
        shot("table-2-watch")
        guard !phone else { return }
        app.tableLook("Table")
        XCTAssertTrue(el("table-head-worth").waitForExistence(timeout: 8), "no Could bring column")
        let row = app.buttons["table-row-row-diagrams"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the filter didn't come along to the table")
        XCTAssertFalse(el("table-tick-row-diagrams").exists, "a stream has a task's ring")
        shot("table-3-look")
        row.tap()
        XCTAssertTrue(el("money-idea-title").waitForExistence(timeout: 8), "a row of the table doesn't open its idea")
        shot("table-4-stream")
        goBack()
        app.tableLook("List")
        XCTAssertTrue(down(to: el("money-stream-diagrams")), "the list didn't come back")
    }

    /// slow swipes until it is on the page (a list has only the rows near the screen)
    func down(to e: XCUIElement) -> Bool {
        for _ in 0..<10 {
            if e.waitForExistence(timeout: 2) && e.isHittable { return true }
            page().swipeUp(velocity: .slow)
        }
        return e.exists
    }

    func up(to e: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if e.waitForExistence(timeout: 2) && e.isHittable { return true }
            page().swipeDown(velocity: .slow)
        }
        return e.exists
    }

    /// Money's own list (the iPad's sidebar is a list too, and the first one)
    func page() -> XCUIElement {
        let lists = app.collectionViews.allElementsBoundByIndex
        return lists.max { $0.frame.width < $1.frame.width } ?? app
    }

    /// Money › Brands: the sample brand's row on Money, its page (how to reach them, the research with what the last refresh
    /// found marked New), its linked stream under Work, and a line of what they said kept under Messages
    func testBrandPage() {
        openMoney()
        let setUp = el("money-setup-go")
        if setUp.waitForExistence(timeout: 10) { setUp.tap() }
        let row = el("brand-row-ember-roasters")
        XCTAssertTrue(down(to: row), "no row for the sample brand on Money")
        shot("brand-1-list")
        row.tap()
        XCTAssertTrue(el("brand-reach").waitForExistence(timeout: 10), "the brand page doesn't say how to reach them")
        // a row is one button, so its New chip is part of the button's label, not a text of its own
        let newRow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'brand-item' AND label CONTAINS 'New'")).firstMatch
        XCTAssertTrue(newRow.waitForExistence(timeout: 5), "what the last refresh found isn't marked New")
        shot("brand-2-page")
        brandTab("Work").tap()
        XCTAssertTrue(el("brand-stream-websites-for-shops-you-know").waitForExistence(timeout: 8), "its linked money stream isn't under Work")
        shot("brand-3-work")
        let messagesTab = brandTab("Messages")
        messagesTab.tap()
        // a tap that lands while the list is still settling can be lost: once more if the tab didn't switch
        if !el("brand-note").waitForExistence(timeout: 4) && !messagesTab.isSelected { messagesTab.tap() }
        let noteField = el("brand-note")
        XCTAssertTrue(noteField.waitForExistence(timeout: 8), "no box for what they said")
        writeWords("Asked for a price for the site\n", in: "brand-note", app)
        XCTAssertTrue(app.staticTexts["Asked for a price for the site"].firstMatch.waitForExistence(timeout: 10), "what they said isn't kept")
        shot("brand-4-messages")
    }

    /// the Money ideas project's own page shows What to do now (Dec 11: he opened the project and saw only its log), and Open goes to Money
    func testProjectCard() {
        openMoney("money ideas", row: "go-s-money-ideas")
        let open = el("money-glance-open")
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the project page doesn't show What to do now")
        shot("project-card")
        open.tap()
        let money = app.navigationBars["Money"].firstMatch
        let reached = money.waitForExistence(timeout: 10) || el("money-setup-go").exists || el("money-reviewed").exists
        XCTAssertTrue(reached, "Open doesn't go to Money")
    }

    /// a segment of the brand page's Research | Work | Messages | Updates switch (the sidebar also has a "Messages" button)
    func brandTab(_ name: String) -> XCUIElement {
        let seg = app.segmentedControls["brand-tabs"]
        return seg.waitForExistence(timeout: 5) ? seg.buttons[name] : app.buttons[name].firstMatch
    }
}

class MoneyPhoneTests: MoneyPadTests {
    override class var forPhone: Bool { true }
}
