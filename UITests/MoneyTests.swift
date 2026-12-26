// covers: Sources/Money/*.swift, Sources/Common/TestHooks+Money.swift, NC/MoneyMap.swift, NC/MoneyTried.swift, Sources/Screens/ProjectPart.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Money (Dec 23 2026, the laptop's redesign: one step to do now, every stream in a picture, one table), on sample data: Set up reads
/// the Money ideas brief into streams, the link thrown into capture waits to be weighed, a next step typed in a stream's row goes to
/// What to do now, and Done takes it off; with fourteen streams (`-NexusTestMoney`), a mark in the picture goes to its row. Screenshots are "money-…" (iPad) and "phone-money-…" (iPhone).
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
    }

    func testWhatToDoNow() {
        openMoney()
        // testBrandPage runs first on the same simulator and may have set the streams up already (the sample folder is shared)
        let setUp = el("money-setup-go")
        if setUp.waitForExistence(timeout: 10) {
            shot("1-setup")
            setUp.tap()
        }
        // the first row is one without a next step, whichever it is: testBrandPage's note may have moved the brief's first idea down
        let next = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'money-next-'")).firstMatch
        XCTAssertTrue(down(to: next), "no stream's next step to type")
        let id = String(next.identifier.dropFirst("money-next-".count))
        XCTAssertTrue(el("money-stream-\(id)").exists, "the next step isn't in its stream's row")
        next.tap()
        app.typeText("List 10 shops you know\n")
        let now = el("money-now-\(id)")
        // What to do now is at the top, and the typing left the page further down (a list's rows go as they leave)
        XCTAssertTrue(up(to: now), "the next step isn't in What to do now")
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
        let amount = app.textFields["income-amount"].firstMatch
        XCTAssertTrue(down(to: amount), "no place to log what came in")
        // well inside the screen: at its very edge the tap missed the box
        if amount.frame.maxY > app.windows.firstMatch.frame.height * 0.7 {
            // a quarter of the screen, held at the end: a swipe carried it up under the switch
            page().coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.05, thenDragTo: page().coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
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

    /// fourteen streams on their verdicts: what to do now, a mark that opens its row, the table narrowed to Claude's, and dark.
    /// Last by name: its streams stay in the sample folder the other tests share.
    func testWithStreams() {
        openMoney()
        XCTAssertTrue(el("money-now-websites-for-shops-you-know").waitForExistence(timeout: 10), "the step worth most doesn't lead")
        shot("streams-1-top")
        let mark = el("money-mark-packs")
        XCTAssertTrue(down(to: mark), "Study packs isn't in the picture")
        shot("streams-2-picture")
        mark.tap()
        let notes = el("money-notes-packs")
        XCTAssertTrue(notes.waitForExistence(timeout: 8), "the mark didn't open its row")
        shot("streams-3-row")
        let claudes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Claude ' AND label MATCHES 'Claude [0-9]+'")).firstMatch
        XCTAssertTrue(up(to: claudes), "no Claude in the table's switch")
        claudes.tap()
        XCTAssertTrue(el("money-stream-guides").waitForExistence(timeout: 5), "Claude's streams aren't in its list")
        XCTAssertFalse(el("money-stream-market-app").exists, "his own stream is in Claude's list")
        shot("streams-4-claudes")
        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        XCTAssertTrue(el("money-now").waitForExistence(timeout: 10), "Money isn't up in dark")
        shot("streams-5-dark")
    }

    /// What is being tried, on made-up companies: Experiments (the next steps, the test, what it shows), a stream's own page, Messages
    /// narrowed to who wrote back, a conversation word for word, one not sent yet, and dark. After testWithStreams by name.
    func testWithTried() {
        openMoney()
        part("Experiments")
        XCTAssertTrue(el("money-totals").waitForExistence(timeout: 10), "Experiments doesn't say how many were sent")
        XCTAssertTrue(app.staticTexts["Late"].firstMatch.waitForExistence(timeout: 5), "the late step isn't called late")
        shot("tried-1-experiments")
        let row = el("money-trying-3d-product-pages-for-machine")
        XCTAssertTrue(down(to: row), "the stream isn't under What we're trying")
        XCTAssertTrue(row.label.contains("5 sent, 1 good reply"), row.label)
        shot("tried-2-trying")
        row.tap()
        XCTAssertTrue(el("money-think").waitForExistence(timeout: 10), "the stream's page doesn't say what Claude thinks")
        shot("tried-3-stream")
        XCTAssertTrue(down(to: el("money-happened")), "nothing under what happened")
        shot("tried-4-stream-foot")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(down(to: el("money-company-ridgeline")), "the test doesn't name its companies")
        shot("tried-5-test")
        XCTAssertTrue(down(to: app.staticTexts["To try next"].firstMatch), "no ideas to try next")
        shot("tried-6-foot")

        part("Messages")
        XCTAssertTrue(el("money-message-orbit").waitForExistence(timeout: 10), "Messages doesn't list the emails")
        shot("tried-7-messages")
        pick("Wrote back")
        XCTAssertTrue(el("money-message-orbit").waitForNonExistence(timeout: 6), "one with no answer is under Wrote back")
        let northvice = el("money-message-northvice")
        XCTAssertTrue(northvice.waitForExistence(timeout: 5), "who wrote back isn't there")
        northvice.tap()
        XCTAssertTrue(el("money-state").waitForExistence(timeout: 10), "the conversation didn't open")
        shot("tried-8-conversation")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() }
        pick("Not sent")
        let summit = el("money-message-summit")
        XCTAssertTrue(summit.waitForExistence(timeout: 8), "the one not sent isn't there")
        summit.tap()
        XCTAssertTrue(app.staticTexts["Not sent yet"].firstMatch.waitForExistence(timeout: 8), "its words aren't shown as not sent")
        shot("tried-9-unsent")

        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        part("Experiments")
        XCTAssertTrue(el("money-totals").waitForExistence(timeout: 10), "Experiments isn't up in dark")
        shot("tried-a-dark")
    }

    /// Money's own switch (the sidebar has a "Messages" of its own)
    func part(_ name: String) {
        let b = app.segmentedControls["money-part"].buttons[name]
        XCTAssertTrue(b.waitForExistence(timeout: 10), "no \(name) on Money")
        b.tap()
        // a tap while the page is still laying out is lost
        if !b.isSelected { sleep(1); b.tap() }
    }

    /// one of Messages' own switch, or of the menu it is where its words don't fit
    func pick(_ name: String) {
        let which = el("money-which")
        XCTAssertTrue(which.waitForExistence(timeout: 5), "no way to narrow Messages")
        let b = which.buttons[name].firstMatch
        if b.exists { b.tap(); return }
        which.buttons.firstMatch.tap()
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(name)")
        item.tap()
    }

    /// slow swipes until it is on the page (a list has only the rows near the screen)
    /// under the switch that stays at the top (Streams, Experiments, Messages): XCTest calls it hittable, but the tap goes to the switch
    func behindSwitch(_ e: XCUIElement) -> Bool {
        let bar = el("money-part")
        return bar.exists && e.identifier != "money-part" && e.frame.minY < bar.frame.maxY && e.frame.maxY > bar.frame.minY - 60
    }

    func down(to e: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if e.waitForExistence(timeout: 2) && e.isHittable {
                if !behindSwitch(e) { return true }
                page().swipeDown(velocity: .slow)
            } else { page().swipeUp(velocity: .slow) }
        }
        return e.exists
    }

    func up(to e: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if e.waitForExistence(timeout: 2) && e.isHittable && !behindSwitch(e) { return true }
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
