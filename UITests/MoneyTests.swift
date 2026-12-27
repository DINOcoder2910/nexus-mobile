// covers: Sources/Money/*.swift, Sources/Common/TestHooks+Money.swift, NC/{MoneyMap,MoneyTable}.swift, Sources/Screens/ProjectPart.swift, NC/SampleFolder.swift
import XCTest
import UIKit

/// Money (Dec 23 2026, the laptop's redesign: one step to do now; Dec 27: the streams by where each stands), on sample data: Set up reads
/// the Money ideas brief into streams, the link thrown into capture waits to be weighed, a next step typed in a stream's row goes to
/// What to do now, and Done takes it off; with fifteen streams (`-NexusTestMoney`), a line opens to its rows, and an idea is started. Screenshots are "money-…" (iPad) and "phone-money-…" (iPhone).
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

    /// fifteen streams: what to do now with the rest of its steps in place, Claude's line, and dark.
    /// The testWithStreams ones are last by name: their streams stay in the sample folder the other tests share.
    func testWithStreams() {
        openMoney()
        XCTAssertTrue(el("money-now-websites-for-shops-you-know").waitForExistence(timeout: 10), "the step worth most doesn't lead")
        shot("streams-1-top")
        XCTAssertTrue(app.staticTexts["6 moving"].firstMatch.exists, "the head doesn't say how many move")
        XCTAssertTrue(app.staticTexts["8 for later"].firstMatch.exists, "the head doesn't say how many are for later")
        // (four wait on him: one to do now, two under Then, one more)
        let more = el("money-more-steps")
        XCTAssertTrue(down(to: more), "no more steps under Then")
        XCTAssertFalse(el("money-now-channel").exists, "the last step shows before it is asked for")
        more.tap()
        XCTAssertTrue(el("money-now-channel").waitForExistence(timeout: 5), "the rest of the steps didn't open in place")
        shot("streams-2-steps")
        let claudes = el("money-stand-claude")
        XCTAssertTrue(down(to: claudes), "no line for what Claude is on")
        clear(claudes)
        claudes.tap()
        XCTAssertTrue(el("money-stream-guides").waitForExistence(timeout: 5), "Claude's streams aren't under its line")
        XCTAssertFalse(el("money-stream-market-app").exists, "his own stream is under Claude's line")
        shot("streams-4-claudes")
        app.terminate()
        app.launchArguments = ["-NexusTestMoney", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up again")
        openMoney()
        XCTAssertTrue(el("money-now").waitForExistence(timeout: 10), "Money isn't up in dark")
        shot("streams-5-dark")
    }

    /// Where each idea stands: four lines, each with its count and its first step; For later opens to why each one waits, where an idea
    /// with only a title has its place too, and starting it moves it to Your move.
    func testWithStreamsStands() {
        openMoney()
        XCTAssertTrue(el("money-now").waitForExistence(timeout: 10), "Money isn't up")
        let telescope = el("money-stream-telescope")
        line("you", says: ["Your move", "4", "1 without a next step", "List 10 shops near home with no website"])
        shot("stands-1-closed")
        line("claude", says: ["Claude is on it", "2", "Draft the first guide"])
        line("other", says: ["Waiting on someone", "You are not waiting for anybody."])
        XCTAssertFalse(app.buttons["money-stand-other"].exists, "a line with nothing in it opens")
        let later = line("later", says: ["For later", "8", "1 went quiet, 6 ideas to pick up, 1 paused"])
        XCTAssertFalse(telescope.exists, "a closed line shows its rows")
        clear(later)
        later.tap()
        XCTAssertTrue(down(to: el("money-later-quiet")), "no Went quiet")
        XCTAssertTrue(down(to: el("money-stream-portal")), "the quiet one isn't under For later")
        shot("stands-2-later")
        let ideas = el("money-later-ideas")
        XCTAssertTrue(down(to: ideas), "no Ideas to pick up")
        XCTAssertTrue(down(to: telescope), "an idea with only a title has no place")
        if ideas.exists { XCTAssertLessThan(ideas.frame.minY, telescope.frame.minY, "the idea isn't under Ideas to pick up") }
        let paused = el("money-later-paused")
        if paused.exists { XCTAssertLessThan(telescope.frame.minY, paused.frame.minY, "the idea is under Paused") }
        let menu = app.buttons["money-menu-telescope"].firstMatch
        XCTAssertTrue(down(to: menu), "the row has no menu")
        clear(menu)
        menu.tap()
        let start = app.buttons["Start it"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "an idea can't be started from its menu")
        shot("stands-3-menu")
        start.tap()
        XCTAssertTrue(telescope.waitForNonExistence(timeout: 15), "a started idea is still for later")
        XCTAssertTrue(down(to: paused), "no Paused")
        let gone = el("money-gone")
        XCTAssertTrue(down(to: gone), "no line for done and dropped ones")
        clear(gone)
        gone.tap()
        XCTAssertTrue(down(to: el("money-stream-resale")), "the cut stream isn't under it")
        let yours = el("money-stand-you")
        XCTAssertTrue(up(to: yours), "Your move is gone")
        XCTAssertTrue(yours.label.contains("5") && yours.label.contains("2 without a next step"), "the started idea isn't counted: \(yours.label)")
        clear(yours)
        yours.tap()
        XCTAssertTrue(down(to: telescope), "the started idea isn't under Your move")
        shot("stands-4-started")
    }

    /// one of the four lines, brought on screen, saying these words
    @discardableResult func line(_ id: String, says words: [String]) -> XCUIElement {
        let e = el("money-stand-\(id)")
        XCTAssertTrue(down(to: e), "no line \(id)")
        let label = e.label
        for w in words { XCTAssertTrue(label.contains(w), "the line \(id) doesn't say \(w): \(label)") }
        return e
    }

    /// up from the screen's foot, where the app's own bar takes the tap
    func clear(_ e: XCUIElement) {
        if e.frame.maxY > app.windows.firstMatch.frame.height * 0.75 { page().swipeUp(velocity: .slow) }
    }

    /// The one table, behind the bar's button: Done and cut is a view of it; a filter of his own on the iPhone and the iPad; the iPad's table look, where a row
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
        XCTAssertTrue(el("money-notes-diagrams").waitForExistence(timeout: 6), "a row of the table doesn't open its stream")
        shot("table-4-stream")
        app.buttons["money-sheet-done"].firstMatch.tap()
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
