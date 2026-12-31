// covers: Sources/Money/*.swift, Sources/Common/TestHooks+Money.swift, NC/{MoneyMap,MoneyIdeas,MoneyTried,MoneyWhatWorks,MoneyTable,MoneyTalkTable}.swift, Sources/Kit/Panes.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Money in its new layout (Dec 28 2026: ideas, samples, messages, in and out), on sample data: Set up reads the Money ideas brief,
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
        app.launchArguments = name.contains("testWithStreams") || name.contains("testWithTried") ? ["-NexusTestMoney"] : []
        if name.contains("testWithTried") {
            app.launchEnvironment["NEXUS_TEST_MONEY_EMAILS"] = Bundle(for: MoneyPadTests.self).url(forResource: "money-emails", withExtension: "json")?.path ?? ""
        }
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
        // (the look he left is kept on the device: every test starts from the pictures)
        let now = el("money-look")
        if row == "go-p-money", now.waitForExistence(timeout: 5), (now.value as? String) != "Pictures" { look("Pictures") }
    }

    func testWhatToDoNow() {
        openMoney()
        // testBrandPage runs first on the same simulator and may have set the streams up already (the sample folder is shared)
        let setUp = el("money-setup-go")
        if setUp.waitForExistence(timeout: 10) {
            shot("1-setup")
            setUp.tap()
        }
        // (one under Go: the ideas come in another order each day, and a bet not begun isn't asked for under Needs you)
        let idea = app.buttons["money-idea-websites-for-shops-you-know"].firstMatch
        let see = el("money-see")
        XCTAssertTrue(down(to: see), "no ideas worth a look")
        clear(see)
        see.tap()
        XCTAssertTrue(down(to: idea), "no idea worth a look")
        clear(idea)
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
        // (the first has its buttons, the others show theirs once pressed)
        if !done.exists { el("money-need-\(id)").tap() }
        XCTAssertTrue(done.waitForExistence(timeout: 4), "no Done")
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
        app.tapBesidePad(what)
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
        // (four wait on him: at the iPad's side three show, in the band the first; the rest behind the line)
        let more = el("money-more-steps")
        XCTAssertTrue(more.waitForExistence(timeout: 6), "no way to the other steps")
        XCTAssertFalse(el("money-now-channel").exists, "the last step shows before it is asked for")
        more.tap()
        XCTAssertTrue(el("money-now-channel").waitForExistence(timeout: 5), "the rest of the steps didn't open in place")
        shot("streams-1-steps")
        more.tap()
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
        shot("idea-2-sent")
        el("detail-close").tap()
        reveal("money-file-emails.md")
        shot("idea-3-files")
        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark", "-NexusTestLayoutCompact"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        XCTAssertTrue(down(to: el("money-card-\(shops)")), "Money isn't up in dark")
        shot("streams-5-dark-compact")
        look("Stages")
        XCTAssertTrue(down(to: el("money-stage-making")), "no stages in dark")
        shot("streams-6-dark-compact-stages")
    }

    /// The same ideas by how far each has got, found by a word, set aside with its way back, and beside the open one on the iPad.
    func testWithStreamsViews() {
        openMoney()
        look("Stages")
        XCTAssertTrue(down(to: el("money-stage-making")), "no Being made")
        shot("views-1-stages")
        XCTAssertTrue(down(to: el("money-others")), "no Not started yet")
        find("channel")
        XCTAssertTrue(el("money-idea-channel").waitForExistence(timeout: 6), "Find doesn't find an idea by its name")
        XCTAssertFalse(el("money-idea-diagrams").exists, "Find lists one without the word")
        shot("views-2-find")
        el("money-idea-channel").tap()
        XCTAssertTrue(el("money-idea-more").waitForExistence(timeout: 8), "its page didn't open")
        el("money-idea-more").tap()
        let put = app.buttons["Set aside"].firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 5), "an idea can't be set aside from its page")
        put.tap()
        goBack()
        let back = el("money-back-channel")
        XCTAssertTrue(back.waitForExistence(timeout: 12), "no Bring back")
        shot("views-3-aside")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 12), "Bring back left it aside")
        stopFinding()
        look("List")
        let item = el("money-item-ad-remakes")
        XCTAssertTrue(down(to: item), "no list of ideas")
        clear(item)
        item.tap()
        XCTAssertTrue(phone ? el("money-idea-title").waitForExistence(timeout: 10) : el("money-list-open").waitForExistence(timeout: 10), "a line doesn't open its idea")
        reveal("money-row-e1").tap()
        XCTAssertTrue(el("detail-title").waitForExistence(timeout: 8), "the email doesn't open over its idea")
        shot("views-4-list")
        el("detail-close").tap()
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
        // (its parts are on the page wherever the list stands; the facts at the list's foot are made only once it is scrolled there)
        XCTAssertTrue(el("money-through-sum").waitForNonExistence(timeout: 10) && el("money-part").waitForExistence(timeout: 10), "Money didn't come back")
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
        XCTAssertTrue(up(to: el("money-row-e1")), "the sent email went")
        el("money-row-e1").tap()
        XCTAssertTrue(el("detail-title").waitForExistence(timeout: 8), "the email doesn't open")
        XCTAssertTrue(el("money-email-copy").exists, "its words can't be copied")
        shot("messages-1-open")
        if phone { goBack() } else { el("detail-close").tap() }
        el("money-works").tap()
        let what = app.buttons["What works"].firstMatch
        XCTAssertTrue(what.waitForExistence(timeout: 5), "no What works")
        what.tap()
        XCTAssertTrue(down(to: app.staticTexts["Short first lines get read"].firstMatch), "what was learned isn't under What works")
        shot("messages-2-works")
    }

    /// What works on seven made-up emails: how many went, the next steps by day, the idea's page with its test, a company's conversation
    /// with what was agreed, and in dark; then one not sent yet.
    func testWithTried() {
        openMoney()
        works()
        XCTAssertTrue(el("money-totals").waitForExistence(timeout: 10), "What works doesn't say how many were sent")
        XCTAssertTrue(el("money-totals").label.contains("5 sent"), el("money-totals").label)
        XCTAssertTrue(app.staticTexts["Late"].firstMatch.waitForExistence(timeout: 5), "the late step isn't called late")
        shot("tried-1-works")
        // (in the next steps first; the test names it again further down)
        let good = el("money-company-northvice")
        XCTAssertTrue(down(to: good), "a next step doesn't name its company")
        clear(good)
        good.tap()
        XCTAssertTrue(el("money-agreed").waitForExistence(timeout: 10), "the conversation doesn't say what was agreed")
        XCTAssertTrue(el("money-email-gmail").exists, "no Open in Gmail")
        shot("tried-2-conversation")
        if phone { goBack() } else { el("detail-close").tap() }
        let idea = el("money-tried-3d-product-pages-for-machine")
        XCTAssertTrue(down(to: idea), "the idea isn't under What we're trying")
        XCTAssertTrue(idea.label.contains("5 sent, 1 good reply"), idea.label)
        shot("tried-3-trying")
        clear(idea)
        idea.tap()
        XCTAssertTrue(el("money-idea-title").waitForExistence(timeout: 10), "the idea's page didn't open")
        reveal("money-company-ridgeline")
        shot("tried-4-idea-test")
        goBack()
        let no = el("money-company-ridgeline")
        XCTAssertTrue(down(to: no), "the test doesn't name its companies")
        shot("tried-5-test")
        XCTAssertTrue(down(to: app.staticTexts["Make the sample from the company’s own public photos before writing."].firstMatch), "nothing to try next")
        shot("tried-6-foot")

        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        works()
        XCTAssertTrue(el("money-totals").waitForExistence(timeout: 10), "What works isn't up in dark")
        shot("tried-7-dark-works")
        XCTAssertTrue(down(to: no), "no test in dark")
        shot("tried-8-dark-test")
        clear(no)
        no.tap()
        XCTAssertTrue(el("money-talk-state").waitForExistence(timeout: 10), "the conversation didn't open")
        XCTAssertTrue(el("money-talk-state").label.contains("Said no"), el("money-talk-state").label)
        shot("tried-9-dark-conversation")
        if phone { goBack() } else { el("detail-close").tap() }
        el("money-works").tap()
        app.buttons["All messages"].firstMatch.tap()
        let unsent = el("money-row-summit")
        XCTAssertTrue(down(to: unsent), "the one not sent isn't listed")
        clear(unsent)
        unsent.tap()
        XCTAssertTrue(app.staticTexts["The email, not sent yet"].firstMatch.waitForExistence(timeout: 8), "its words aren't shown as not sent")
        shot("tried-a-dark-unsent")
    }

    /// Messages › What works
    private func works() {
        part("Messages")
        let menu = el("money-works")
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "no way to What works")
        menu.tap()
        let what = app.buttons["What works"].firstMatch
        XCTAssertTrue(what.waitForExistence(timeout: 5), "no What works")
        what.tap()
    }

    /// up from the screen's foot, where the app's own bar takes the tap
    func clear(_ e: XCUIElement) {
        if e.frame.maxY > app.windows.firstMatch.frame.height * 0.75 {
            // (a swipe took a tall card off the top of the iPhone, and the tap after it found nothing)
            let list = page()
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    /// the parts are a switch where there is room, else a menu under the open one's name
    private func part(_ name: String) {
        let whole = el("money-part")
        XCTAssertTrue(whole.waitForExistence(timeout: 10), "no parts in the bar")
        // (the sidebar has a Messages too: only the switch's own, or the menu's)
        let own = whole.buttons[name].firstMatch
        if own.exists { own.tap(); return }
        whole.tap()
        let row = app.collectionViews.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(name) in the menu")
        row.tap()
    }

    private func look(_ name: String) {
        let menu = el("money-look")
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "no way to the other looks")
        menu.tap()
        let b = app.buttons[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(name) among the looks")
        b.tap()
    }

    private func find(_ words: String) {
        let box = app.searchFields["Find an idea"].firstMatch
        XCTAssertTrue(up(to: box), "no Find")
        box.tap()
        box.typeText(words + "\n")
    }

    private func stopFinding() {
        let box = app.searchFields["Find an idea"].firstMatch
        if box.buttons["Clear text"].firstMatch.exists { box.buttons["Clear text"].firstMatch.tap() }
        for name in ["Cancel", "Close"] where app.buttons[name].firstMatch.exists && app.buttons[name].firstMatch.isHittable { app.buttons[name].firstMatch.tap(); break }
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

    /// The fourth look, the one table: its views are behind View in the bar. (A `-NexusTest…` launch starts on the first view.)
    func testWithStreamsTable() {
        openMoney()
        look("Table")
        let view = el("table-open")
        XCTAssertTrue(view.waitForExistence(timeout: 10), "no View beside the table")
        let first = phone ? el("money-stream-market-app") : app.buttons["table-row-row-market-app"].firstMatch
        XCTAssertTrue(down(to: first), "the ideas aren't in the table")
        shot("table-1-current")
        view.tap()
        let gone = app.buttons["table-view-gone"].firstMatch
        XCTAssertTrue(gone.waitForExistence(timeout: 6), "no Done and cut among the table's views")
        gone.tap()
        if phone { el("table-sheet-done").tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap() }
        XCTAssertTrue(first.waitForNonExistence(timeout: 6), "an open idea is under Done and cut")
        let cut = phone ? el("money-stream-resale") : app.buttons["table-row-row-resale"].firstMatch
        XCTAssertTrue(cut.waitForExistence(timeout: 6), "the cut idea isn't under Done and cut")
        shot("table-2-gone")
        cut.tap()
        XCTAssertTrue(el("money-idea-title").waitForExistence(timeout: 8), "a row of the table doesn't open its idea")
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
        let fold = el("money-brands")
        XCTAssertTrue(down(to: fold), "no Brands on Money")
        clear(fold)
        fold.tap()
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
