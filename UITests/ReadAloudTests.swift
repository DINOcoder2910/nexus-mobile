// covers: Sources/Tutor/ReadAloudAnywhere.swift, Sources/Tutor/ReadAloud.swift, Sources/Common/SelectableText.swift
import XCTest

/// Read aloud on words selected anywhere in Nexus (Sources/Tutor/ReadAloudAnywhere.swift): the edit menu's row in a plain text box
/// (App feedback's, in a sheet), on plain text (an email), in the text editor, on a web page (the Browser) and in Nexus PDF; the bar over whatever is open,
/// with Pause and Stop. Screenshots named "readaloud-…".
class ReadAloudTests: XCTestCase {
    class var forPhone: Bool { false }
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func testATextBoxInASheet() {
        launch(["-NexusTestIdeas"])
        if phone {
            let add = el("phone-add")
            XCTAssertTrue(add.waitForExistence(timeout: 15), "no + on this screen")
            add.press(forDuration: 1.2)
        }
        let button = app.buttons["feedback-button"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no App feedback button")
        button.tap()
        XCTAssertTrue(wordsBox("feedback-input", app).waitForExistence(timeout: 10), "the feedback sheet didn't open")
        // (long enough that it is still being read when Pause is pressed; the box is the text editor, a web view)
        let editor = app.webViews["feedback-input"].firstMatch
        if phone {
            // one very long word: two taps pick it whole, with its menu. (An iPhone's press puts the cursor down and brings no menu, so
            // there is no Select All to press.)
            writeWords(String(repeating: "readingaloudtakesagoodwhile", count: 6) + "stop", in: "feedback-input", app)
            XCTAssertTrue(boxHolds("stop", in: "feedback-input", app), "the words didn't reach the box")
            editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 16)).doubleTap()
        } else {
            writeWords("Reading ".appending(String(repeating: "these words aloud takes a good while to finish and ", count: 4)) + "stop", in: "feedback-input", app)
            XCTAssertTrue(boxHolds("stop", in: "feedback-input", app), "the words didn't reach the box")
            selectAllInEditor(editor)
        }
        readIt("box")
        // every voice and the speed, over the bar; another voice goes on reading
        app.buttons["Voice and speed"].firstMatch.tap()
        let voices = app.buttons.matching(identifier: "read-voice")
        XCTAssertTrue(voices.firstMatch.waitForExistence(timeout: 10), "no voices to pick from")
        XCTAssertTrue(app.sliders["read-speed"].firstMatch.exists, "no speed slider")
        voices.element(boundBy: min(1, voices.count - 1)).tap()
        sleep(1)
        shot("readaloud-\(phone ? "phone" : "ipad")-voices")
        let pause = app.buttons["Pause reading"].firstMatch
        XCTAssertTrue(pause.exists, "another voice stopped the reading")
        app.buttons["Voice and speed"].firstMatch.tap()
        pause.tap()
        XCTAssertTrue(app.buttons["Go on reading"].firstMatch.waitForExistence(timeout: 5), "it didn't pause")
        stopIt()
    }

    func testPlainText() {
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
        selectAll()
        readIt("mail")
        stopIt()
    }

    /// The one text editor outside a board (an email being written here): it has no menu rows of its own.
    func testTheTextEditor() {
        launch(["-NexusTestMail", "-nexus-mail-tab-2", "all"])
        openRow("sidebar-mail")
        let compose = el("mail-new")
        XCTAssertTrue(compose.waitForExistence(timeout: 20), "no New mail")
        compose.tap()
        let body = app.webViews["mail-body"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10), "no compose box")
        // (on a busy Mac the keyboard is slow to come, and words typed before the page has the cursor are lost)
        let typed = body.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'the bar is still there' OR value CONTAINS 'the bar is still there'")).firstMatch
        for _ in 0..<3 where !typed.exists {
            body.tap()
            guard app.keyboards.firstMatch.waitForExistence(timeout: 15) else { continue }
            sleep(1)
            app.typeText("Reading these words aloud takes a good while to finish, so the bar is still there when it is looked for.")
            _ = typed.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(typed.exists, "the words didn't reach the editor")
        // (two taps pick a word, whose menu has no Select All in an editor, or only bring the cursor's menu, which has it)
        body.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 14)).doubleTap()
        selectAll()
        readIt("editor")
        stopIt()
    }

    func testAWebPage() {
        launch(["-NexusTestBrowser", "-NexusTestMail", "-NexusTestMotion"])
        openRow("sidebar-browser")
        let address = el("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        address.tap()
        address.typeText("https://quizlet.com/308298235/acids-and-bases-flash-cards/\n")
        let words = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Terms in this set'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 30), "the page isn't shown")
        // (the page can still be settling under the first press)
        for _ in 0..<3 {
            words.press(forDuration: 1.2)
            if app.menuItems["Copy"].firstMatch.waitForExistence(timeout: 3) { break }
        }
        readIt("web", long: false)
    }

    func testAPdf() {
        launch(["-NexusTestPdfApp"])
        let pages = el("pdf-pages")
        XCTAssertTrue(pages.waitForExistence(timeout: 25), "Nexus PDF didn't open the worksheet")
        sleep(1)
        // a press selects the word under it; the page's words start near its top left
        for (x, y) in [(0.4, 0.2), (0.35, 0.3), (0.45, 0.4), (0.3, 0.15)] {
            pages.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).press(forDuration: 1.2)
            if app.menuItems["Copy"].firstMatch.waitForExistence(timeout: 2) { break }
        }
        // (a PDF's Select All closes the menu, so the one word is read)
        readIt("pdf", long: false)
    }

    // MARK: helpers

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func launch(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    /// A row of the sidebar (the iPhone's Go page), opened.
    private func openRow(_ id: String) {
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            // (on a slow Mac the tab is listed before the window is drawn, and a tap then does nothing)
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

    /// Read aloud in the menu that is open, then the bar. One word (`long` false) can be over before the bar is looked for.
    private func readIt(_ name: String, long: Bool = true) {
        let base = "readaloud-\(phone ? "phone" : "ipad")-\(name)"
        // the row of menu items has the first few; its arrow opens them all as a list, where they are buttons (iOS 26)
        let row = NSPredicate(format: "label == 'Read aloud'")
        var read = app.menuItems.matching(row).firstMatch
        if !read.waitForExistence(timeout: 3) {
            app.tapEditMenuArrow()
            if !read.waitForExistence(timeout: 2) { read = app.buttons.matching(row).firstMatch; _ = read.waitForExistence(timeout: 2) }
        }
        shot(base + "-menu")
        XCTAssertTrue(read.exists, "no Read aloud in the edit menu, which has \(app.menuItems.allElementsBoundByIndex.map(\.label))")
        read.tap()
        let stop = app.buttons["Stop reading"].firstMatch.waitForExistence(timeout: 5)
        shot(base + "-bar")
        if long {
            XCTAssertTrue(stop, "no bar")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["Stop reading"].firstMatch.frame), "the bar is off the screen")
        }
    }

    /// Select All in the menu that is open, when it has it.
    @discardableResult
    private func selectAll() -> Bool {
        let all = app.menuItems["Select All"].firstMatch
        if all.waitForExistence(timeout: 4) { all.tap(); return true }
        // (an iPhone's row is short, and Read aloud can push Select All behind its arrow, which opens a list of buttons)
        app.tapEditMenuArrow()
        let listed = app.buttons["Select All"].firstMatch
        for _ in 0..<8 {
            if all.exists { all.tap(); return true }
            if listed.exists { listed.tap(); return true }
            usleep(500_000)
        }
        return false
    }

    /// Every word in the text editor (a web view), with the menu open. An editor's menu has Select All only while nothing is picked,
    /// so a press puts the cursor down first (the iPad's; an iPhone's press brings no menu).
    private func selectAllInEditor(_ editor: XCUIElement) {
        let words = editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 16))
        words.press(forDuration: 1.2)
        XCTAssertTrue(selectAll(), "no Select All in the cursor's menu")
        // (a tap on picked words opens their menu, when it isn't open already)
        if !app.menuItems["Copy"].firstMatch.waitForExistence(timeout: 4) { words.tap() }
    }

    private func stopIt() {
        app.buttons["Stop reading"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop reading"].firstMatch.waitForNonExistence(timeout: 5), "the bar stayed after Stop")
    }

    private func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

extension XCUIApplication {
    /// The arrow of the edit menu that is open. On an iPhone XCTest calls it "Forward" (run 51741890882), as Mail's and the
    /// Browser's own buttons are called, so it is the one in the menu's row, past its last item.
    func tapEditMenuArrow() {
        guard let last = menuItems.allElementsBoundByIndex.filter(\.exists).max(by: { $0.frame.maxX < $1.frame.maxX })?.frame else { return }
        let named = NSPredicate(format: "label == 'Forward' OR label == 'Show more items'")
        let found = buttons.matching(named).allElementsBoundByIndex + menuItems.matching(named).allElementsBoundByIndex
        found.first { $0.exists && abs($0.frame.midY - last.midY) < 8 && $0.frame.midX > last.maxX - 8 }?.tap()
    }
}

/// The same on the iPhone.
final class ReadAloudPhoneTests: ReadAloudTests {
    override class var forPhone: Bool { true }
}
