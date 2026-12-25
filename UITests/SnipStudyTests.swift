// covers: Sources/Boards/SnipBar.swift, Sources/Recordings/RecordingsView.swift, Sources/Search/GoAnywhereSheet.swift, Sources/Tutor/ReadAloudAnywhere.swift, NC/RecordingSnips.swift, NC/LensCards.swift
import XCTest

/// Snips into study material (Dec 24 2026): the scissors' To the question bank with its subjects, a snip in a class at its moment,
/// Go anywhere's lessons and bank questions, and "What Nexus has on …" in the edit menu. The answers a newer core gives are made up
/// (-NexusTestSnipBank, -NexusTestLens in TestHooks+Extras.swift), and nothing is sent to the bank. Screenshots "snipstudy-…".
class SnipStudyTests: XCTestCase {
    class var forPhone: Bool { false }
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func testTheScissorsSendToTheQuestionBank() {
        launch(["-NexusTestSnip", "-NexusTestSnipBank", "-NexusTestSlowToast", "-board.dark", "never"])
        // an iPhone's narrow bar keeps the scissors inside ⋯, as the submenu "Snip"
        let snip = app.buttons[phone ? "board-more" : "board-snip"].firstMatch
        XCTAssertTrue(snip.waitForExistence(timeout: 30), "the snip didn't open by itself")
        sleep(2)
        hideSidebar()
        snip.tap()
        if phone {
            let scissors = app.buttons.matching(NSPredicate(format: "label == 'Snip'")).firstMatch
            XCTAssertTrue(scissors.waitForExistence(timeout: 10), "no Snip in ⋯")
            scissors.tap()
        }
        let bank = menuRow("To the question bank")
        XCTAssertTrue(bank.waitForExistence(timeout: 10), "no To the question bank in the scissors' menu")
        XCTAssertTrue(menuRow("Sort it").exists, "no Sort it")
        shot("scissors")
        bank.tap()
        XCTAssertTrue(menuRow("Chemistry HL").waitForExistence(timeout: 5), "the subjects aren't listed")
        sleep(1)
        shot("scissors-subjects")
    }

    func testASnipInAClassAtItsMoment() {
        launch(["-NexusTestRecordings", "-NexusTestRecSnip"])
        openRow("sidebar-recordings")
        let lesson = app.buttons["rec-row-Redox: writing half-equations"].firstMatch
        _ = lesson.waitForExistence(timeout: 15)
        reveal(lesson)
        XCTAssertTrue(lesson.exists, "the class isn't listed")
        lesson.tap()
        XCTAssertTrue(app.buttons["rec-accept"].firstMatch.waitForExistence(timeout: 15) || app.staticTexts["Summary"].firstMatch.waitForExistence(timeout: 5),
                      "the class didn't open")
        // the class page has tabs: its pictures are under Moments, its words under Transcript
        openTab("rec-tab-moments")
        let small = app.buttons["rec-snip"].firstMatch
        reveal(small, 14)
        XCTAssertTrue(small.exists, "the snip isn't among the pictures")
        XCTAssertEqual(small.label, "Your snip at 0:12")
        shot("recording-pictures")
        openTab("rec-tab-said")
        let there = app.buttons["rec-snip-at"].firstMatch
        reveal(there, 14)
        XCTAssertTrue(there.exists, "the snip isn't in the transcript")
        let after = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Atoms first, then oxygens'")).firstMatch
        if after.exists { XCTAssertLessThan(there.frame.minY, after.frame.minY, "the snip stands after words said later") }
        shot("recording-transcript")
    }

    func testSearchHasLessonsAndBankQuestions() {
        launch(["-NexusClaudeDemo", "-NexusTestLens"])
        if phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            go.tap()
            let find = app.buttons["launch-search"].firstMatch
            XCTAssertTrue(find.waitForExistence(timeout: 10), "no Find")
            find.tap()
        } else {
            XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up")
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), "no Go anywhere button over the sidebar")
            button.tap()
        }
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search sheet didn't open")
        field.tap()
        field.typeText("oxidation")
        let lesson = app.buttons["go-l-chemistry-hl-sample-redox"].firstMatch
        XCTAssertTrue(waitAndReveal(lesson), "no lesson that says the words")
        shot("search-lessons")
        let question = app.buttons["go-question"].firstMatch
        XCTAssertTrue(waitAndReveal(question), "no question of the question bank")
        shot("search-questions")
        question.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 8), "the question didn't open")
    }

    func testWhatNexusHasOnSelectedWords() {
        launch(["-NexusTestMail", "-nexus-mail-tab-2", "all"])
        openRow("sidebar-mail")
        let row = el("mail-row-t3")
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the class mail isn't in the Inbox")
        row.tap()
        let words = el("mail-text")
        XCTAssertTrue(words.waitForExistence(timeout: 15), "the mail didn't open")
        // (the mail can still be settling under the first press)
        for _ in 0..<3 {
            words.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 12, dy: 10)).press(forDuration: 1.2)
            if app.menuItems["Copy"].firstMatch.waitForExistence(timeout: 4) { break }
        }
        let named = NSPredicate(format: "label BEGINSWITH 'What Nexus has on'")
        var look = app.menuItems.matching(named).firstMatch
        if !look.waitForExistence(timeout: 3) {
            app.tapEditMenuArrow()
            if !look.waitForExistence(timeout: 2) { look = app.buttons.matching(named).firstMatch; _ = look.waitForExistence(timeout: 2) }
        }
        shot("selected-words")
        XCTAssertTrue(look.exists, "no What Nexus has on, only \(app.menuItems.allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(look.label.contains("“"), "the row doesn't name the words: \(look.label)")
        look.tap()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the search sheet didn't open")
        let typed = (field.value as? String) ?? ""
        XCTAssertTrue(!typed.isEmpty && "Hi all, The redox set is attached.".contains(typed), "it opened on “\(typed)”")
        sleep(2)
        shot("selected-words-search")
    }

    // MARK: helpers

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func menuRow(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch }

    private func launch(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    /// The sidebar floats over the board in landscape: put away with the board bar's Sidebar button (as SnipTests).
    private func hideSidebar() {
        if phone { return }
        let width = app.windows.firstMatch.frame.width
        for _ in 0..<4 {
            let close = app.buttons.matching(NSPredicate(format: "label == 'Close the board'")).allElementsBoundByIndex.first { $0.exists && $0.frame.width > 0 }
            guard let close, close.frame.minX > width * 0.1 else { return }
            let sides = app.buttons.matching(identifier: "Sidebar").allElementsBoundByIndex.filter { $0.exists }
            guard let side = sides.max(by: { $0.frame.minX < $1.frame.minX }) else { return }
            side.tap()
            sleep(2)
        }
    }

    /// A row of the sidebar (the iPhone's Go page), opened (as ReadAloudTests).
    private func openRow(_ id: String) {
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: go)], timeout: 30), .completed, "the Go tab can't be tapped")
            go.tap()
        }
        let row = el(id)
        _ = row.waitForExistence(timeout: phone ? 4 : 15)
        for _ in 0..<8 where !(row.exists && row.isHittable) {
            if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(row.exists, "no \(id)")
        row.tap()
    }

    private func openTab(_ id: String) {
        let tab = app.buttons[id].firstMatch
        // the tabs are near the top: swipe down to them first (reveal goes up first, and comes back only as far as it went)
        var tries = 0
        while !(tab.exists && tab.isHittable) && tries < 14 { pullDown(); tries += 1 }
        reveal(tab, 14)
        XCTAssertTrue(tab.exists && tab.isHittable, "no \(id)")
        // a tap while the class is still laying out can be lost
        for _ in 0..<3 where !tab.isSelected { tab.tap(); sleep(1) }
        XCTAssertTrue(tab.isSelected, "\(id) didn't open")
    }

    /// Scrolls the page until `e` shows (bounded, both ways).
    private func reveal(_ e: XCUIElement, _ n: Int = 8) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < n { app.swipeUp(velocity: .slow); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable) && tries < n { pullDown(); tries += 1 }
    }

    /// Back up the page. On the iPad the class's line is pinned over its top third, and a drag that starts there moves the
    /// playhead, not the page (as RecordingsTests.pullDown).
    private func pullDown() {
        guard !phone else { app.swipeDown(velocity: .slow); return }
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.85))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0)
    }

    /// A row of the search sheet's list: swiped inside the list only (a swipe down on the sheet would close it).
    private func waitAndReveal(_ e: XCUIElement) -> Bool {
        if e.waitForExistence(timeout: 10), e.isHittable { return true }
        let list = app.scrollViews.containing(NSPredicate(format: "identifier BEGINSWITH 'go-'")).firstMatch
        for _ in 0..<6 where !(e.exists && e.isHittable) { (list.exists ? list : app as XCUIElement).swipeUp(velocity: .slow) }
        return e.exists
    }

    private func shot(_ name: String) {
        let full = "snipstudy-\(phone ? "phone" : "ipad")-\(name)"
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }
}

/// The same on the iPhone.
final class SnipStudyPhoneTests: SnipStudyTests {
    override class var forPhone: Bool { true }
}
