// covers: Sources/Study/{BankLibrary,BankTabs,BankStem,BankQuestionView,BankView,BankViewsMenu,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage}.swift, Sources/Boards/BoardController+{Question,Booklet,Snap}.swift, NC/{SharedBackend,Booklets,Paper,PdfSpan}.swift, @rustcore, Sources/Shortcuts/**, NC/Shortcuts.swift, @boardbar, Sources/Study/{BankLibrary,BankTabs,BankStem,BankQuestionView,BankView,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage}.swift, Sources/Study/{BankLibrary,BankQuestionView,BankView,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage}.swift, Sources/Boards/BoardController+{Question,Booklet,Snap,Run}.swift, NC/{SharedBackend,Booklets,Paper,PdfSpan,QuestionRun}.swift
import XCTest

/// The question bank on the iPhone (Nov 23 2026): the same as BankTests on the iPad, laid out for the phone (the markscheme in a sheet,
/// Mark as question in the board's Insert sheet). `-NexusTestBank` gives Chemistry HL's bank as the laptop leaves it. Screenshots
/// ("phone-bank-…") are printed in the ui-check log. Skips on the iPad.
final class BankPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// The system's first-keyboard tip, if this test brought it up, is answered here, so it doesn't carry over the simulator
    /// into the next test that types (SpanishPhoneTests failed to type on 80e8744 and 7784cc5, Nov 23, PR #55).
    override func tearDownWithError() throws {
        let tip = app.buttons["Continue"].firstMatch
        if tip.exists { tip.tap() }
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Study's units, below the subject's tools (StudyShelf.swift)
    func reachUnits(timeout: TimeInterval = 10) -> Bool { reachRow("study-theme-R1", timeout: timeout) }

    /// A row of the Study page, which opens with the subject's tools: wait for the page, then swipe its list (down the page
    /// first, then back up) until the row is on screen (a list only builds the rows near the screen)
    func reachRow(_ id: String, timeout: TimeInterval = 10) -> Bool {
        let row = el(id)
        let shelf = el("shelf-learn")
        let start = Date()
        // the Learn group can sit below the screen's edge (Start studying is a tall row): the page's first row says it is there too
        let top = el("start-studying")
        while !row.exists && !shelf.exists && Date().timeIntervalSince(start) < timeout {
            if top.exists && Date().timeIntervalSince(start) > 6 { break }
            sleep(1)
        }
        var index: Int?
        var n = 0
        while !(row.exists && row.isHittable) && n < 14 {
            if index == nil {
                let probe = shelf.exists ? shelf : row.exists ? row : top
                if probe.exists {
                    let p = CGPoint(x: probe.frame.midX, y: probe.frame.midY)
                    index = app.collectionViews.allElementsBoundByIndex.lastIndex { $0.frame.contains(p) }
                }
            }
            let list = index.map { app.collectionViews.element(boundBy: $0) } ?? app.collectionViews.firstMatch
            if row.exists {
                if row.frame.midY < list.frame.midY { list.swipeDown() } else { list.swipeUp() }
            } else if n < 6 {
                list.swipeUp()
            } else {
                list.swipeDown()
            }
            sleep(1)
            n += 1
        }
        return row.waitForExistence(timeout: 2)
    }

    func tap(_ id: String, _ why: String) {
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        // a list only keeps the rows on screen: a row that is gone may be above (the page is still scrolled down), so look up first, then down
        // (Go, where Study is a tile, is a scroll view, not a list)
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch }
        var tries = 0
        // with every markscheme shown the list is long and Hide markschemes is at its top: a tap on the status bar scrolls
        // the list to its top first, then up to 12 fast swipes (8 weren't always enough, Dec 4)
        if !e.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap(); sleep(2) }
        while !e.exists && tries < 12 { list.swipeDown(velocity: .fast); sleep(1); tries += 1 }
        tries = 0
        // into the top 70% of the screen, clear of the tab bar and the timer pill (docs/ci-lessons.md, Nov 22). Each swipe is let
        // settle: a tap while the list still glides only stops it (6de89d9, Nov 24: Go on at was tapped mid-glide and nothing opened)
        // and below the navigation bar: a row scrolled up under it still counts as hittable, but the tap lands on the bar (f874fc5,
        // Dec 4: with Hard's why picker the page is longer, Write on it sat at y 14-66 under the bar and the board never opened)
        let bar = app.navigationBars.firstMatch
        let top = bar.exists ? bar.frame.maxY : 0
        while !(e.exists && e.isHittable && e.frame.minY >= top && e.frame.maxY < app.frame.height * 0.7) && tries < 8 {
            if e.exists && (e.frame.minY < top || e.frame.maxY < list.frame.minY + 100) { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
            sleep(1)
            tries += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// One of the bank's tabs (BankTabs.swift)
    func bankTab(_ name: String) {
        let t = el("bank-tab-" + name)
        XCTAssertTrue(t.waitForExistence(timeout: 10), "the bank has no \(name) tab")
        t.tap()
        sleep(1)
        XCTAssertTrue(t.isSelected, "the \(name) tab didn't open")
    }

    func testQuestionBankOnTheIPhone() {
        app.launchArguments = ["-NexusTestBank"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        // the bank's row is below the units: swipe up to it (tap() looks up first, and its query timed out at the page's top, Dec 8)
        var toBank = 0
        while !el("study-bank").exists && toBank < 6 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); sleep(1); toBank += 1 }

        tap("study-bank", "no Question bank on the Study page")
        XCTAssertTrue(el("bank-lede").waitForExistence(timeout: 10), "the question bank didn't open")
        sleep(2)
        shot("phone-bank")
        bankTab("papers")
        shot("phone-bank-papers")
        bankTab("questions")
        shot("phone-bank-questions")
        // the questions' filters right on the page (Dec 8, no sheet): a quick pick sets Marked, Clear takes it off
        tap("bank-f-quick-left", "no Not done yet quick pick on the page")
        sleep(1)
        XCTAssertTrue(el("bank-f-mark").label.contains("Not"), "the Marked pill doesn't say Not marked yet: \(el("bank-f-mark").label)")
        XCTAssertTrue(el("bank-f-added").exists, "no Added pill on the iPhone")
        shot("phone-bank-filtered")
        // All filters (Dec 14): every filter in one sheet, each opening down (the iPhone shows them one under another)
        tap("bank-f-all", "no All filters on the iPhone")
        XCTAssertTrue(el("bank-fm-show").waitForExistence(timeout: 5), "All filters has no Show button")
        shot("phone-bank-all-filters")
        // (pressed straight: `tap` scrolls the list behind until the element sits below the top bar, and those swipes can pull the
        // sheet down; Done lives in the sheet's own bar)
        let fmDone = el("bank-fm-done")
        XCTAssertTrue(fmDone.waitForExistence(timeout: 8), "All filters has no Done")
        fmDone.tap()
        sleep(1)
        tap("bank-f-clear", "no Clear beside the questions' filters")
        sleep(1)

        // the questions of every paper by question number (every question 1 under one heading), then by unit in the syllabus' order
        func order(_ name: String) {
            let o = el("bank-order")
            XCTAssertTrue(o.waitForExistence(timeout: 5), "no Order menu")
            o.tap()
            let b = app.buttons[name].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "the Order menu has no \(name)")
            b.tap()
            sleep(2)
        }
        func heading(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        }
        // one line a question, so the headings are near each other
        tap("bank-fold-all", "no Collapse all")
        order("Question number")
        XCTAssertTrue(heading("Question 1").waitForExistence(timeout: 8) || { app.collectionViews.firstMatch.swipeUp(); return heading("Question 1").waitForExistence(timeout: 5) }(), "no Question 1 heading")
        shot("phone-bank-by-number")
        XCTAssertTrue(heading("Question 2").waitForExistence(timeout: 2) || { app.collectionViews.firstMatch.swipeUp(); return heading("Question 2").waitForExistence(timeout: 5) }(), "no Question 2 heading")
        shot("phone-bank-by-number-2")
        order("Unit")
        let unit = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Electron configurations'")).firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 8) || { app.collectionViews.firstMatch.swipeUp(); return unit.waitForExistence(timeout: 5) }(), "no S1.3 Electron configurations heading")
        shot("phone-bank-by-unit")
        // Newest added: a heading per day the paper went into the bank (Dec 12)
        order("Newest added")
        let byAdded = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added ' OR label BEGINSWITH 'Day added not known'")).firstMatch
        XCTAssertTrue(byAdded.waitForExistence(timeout: 8) || { app.collectionViews.firstMatch.swipeUp(); return byAdded.waitForExistence(timeout: 5) }(), "the questions' Newest added shows no day headings")
        shot("phone-bank-by-added")
        order("Paper order")
        tap("bank-fold-all", "no Show all in full")
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        sleep(1)

        bankTab("papers")
        tap("bank-paper-continue", "no Go on at for the bookmarked paper")
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 10), "the question's page didn't open")
        XCTAssertTrue(el("bq-clip").waitForExistence(timeout: 15), "no clip of the question from its board")
        sleep(3)
        shot("phone-bank-question")

        tap("bq-hard", "no Hard button")
        sleep(1)
        XCTAssertTrue(el("bq-hard").isSelected, "Hard isn't shown as the mark")
        shot("phone-bank-marked")
        // Hard asks why it lost marks
        XCTAssertTrue(el("why-time").waitForExistence(timeout: 10), "Hard doesn't ask why it lost marks")

        if el("bq-ms").waitForExistence(timeout: 10) {
            tap("bq-ms", "no Markscheme button")
            XCTAssertTrue(el("bq-ms-pane").waitForExistence(timeout: 10), "the markscheme didn't open")
            sleep(3)
            shot("phone-bank-markscheme")
            let done = app.buttons["Close the markscheme"].firstMatch
            if done.exists { done.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(1)
        } else {
            shot("phone-bank-no-markscheme")
            XCTFail("the Acids paper's markscheme wasn't found")
        }

        // the data booklet (the laptop's D): a sheet over the question, chemistry's first
        tap("bq-booklet", "no Data booklet button")
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open")
        sleep(3)
        shot("phone-bank-booklet")
        let maths = el("bq-booklet-subjects").buttons["Math AA HL"].firstMatch
        XCTAssertTrue(maths.waitForExistence(timeout: 5), "the booklet has no switch to maths' formula booklet")
        maths.tap()
        sleep(2)
        shot("phone-bank-booklet-maths")
        el("bq-booklet-subjects").buttons["Chemistry HL"].firstMatch.tap()
        let closeBook = app.buttons["Close the booklet"].firstMatch
        XCTAssertTrue(closeBook.waitForExistence(timeout: 5), "the booklet has no Close"); closeBook.tap()
        sleep(1)

        // the board's Insert menu: Mark as question
        tap("bq-board", "no Write on it")
        // the iPhone's board has the tool pill (PhoneToolPill): + opens Insert's sheet, whose rows include Mark as question
        let insert = el("phone-tool-plus")
        XCTAssertTrue(insert.waitForExistence(timeout: 30), "the paper's board didn't open (no + in the tool pill)")
        sleep(3)
        insert.tap()
        XCTAssertTrue(el("phone-tool-sheet").waitForExistence(timeout: 10), "+ didn't open Insert's sheet")
        let mark = app.buttons["Mark as question"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "Insert's sheet has no Mark as question")
        sleep(1)
        shot("phone-bank-insert")
        mark.tap()
        let box = el("question-box")
        XCTAssertTrue(box.waitForExistence(timeout: 5), "no box to draw round the question")
        sleep(1)
        // the system's first-keyboard tip ("Speed up your typing…") sits over everything and takes the drag (Nov 23, PR #55)
        let tip = app.buttons["Continue"].firstMatch
        if tip.exists { tip.tap(); sleep(1) }
        shot("phone-bank-box")
        box.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.30))
            .press(forDuration: 0.3, thenDragTo: box.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.40)))
        // the board's toast (board-toast) says where it went, or why not
        let added = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is in the question bank'")).firstMatch
        let toast = el("board-toast")
        XCTAssertTrue(added.waitForExistence(timeout: 10),
                      "no word that the question went into the bank (the toast: \(toast.exists ? toast.label : "none"))")
        shot("phone-bank-marked-on-board")
        // the board's own back button (BoardBar: "Close the board"); there is no navigation bar Close over a board
        let close = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the board has no Close the board"); close.tap()
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 15), "closing the board didn't come back to the question")
        sleep(1)
        shot("phone-bank-back-to-question")

        // Solve full screen (the laptop's F): the board over the whole phone from the question; Close comes back to it
        tap("bq-solve", "no Solve full screen")
        let back = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 30), "Solve full screen didn't open the board")
        sleep(3)
        shot("phone-bank-solve")
        // from question to question on the board itself (Dec 24); closing comes back to the one he is at
        let name = app.buttons["board-title"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "solving, the bar doesn't name the question")
        let was = name.label, next = el("board-q-next"), prev = el("board-q-prev")
        XCTAssertTrue(was.contains("Question"), "solving, the bar says \(was) instead of the question")
        XCTAssertTrue(next.isHittable && prev.isHittable && el("board-q-done").isHittable, "Previous, Next and Done don't fit the iPhone's bar")
        (next.isEnabled ? next : prev).tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", was), object: name)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 20), .completed, "the bar still names \(was) after going to another question")
        sleep(2)
        shot("phone-bank-solve-next")
        // the data booklet under the board while solving (⋯ › Data booklet; the panes stack on a phone)
        let boardMore = el("board-more")
        XCTAssertTrue(boardMore.waitForExistence(timeout: 10), "the board has no ⋯")
        boardMore.tap()
        // (the question page's own Data booklet, bq-booklet, is still under the board)
        let bookRow = app.buttons.matching(NSPredicate(format: "label == 'Data booklet' AND identifier != 'bq-booklet'")).firstMatch
        XCTAssertTrue(bookRow.waitForExistence(timeout: 5), "solving, the board's ⋯ has no Data booklet")
        bookRow.tap()
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open under the board")
        sleep(3)
        shot("phone-bank-solve-booklet")
        back.tap()
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 15), "closing the full screen board didn't come back to the question")
    }

    func testSolvingFromTheListOnTheIPhone() {
        app.launchArguments = ["-NexusTestBank"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        // straight to the bank: testQuestionBankOnTheIPhone goes there by Go, Study and the subject
        XCTAssertTrue(app.goStraight(to: "bank?class=chemistry-hl", until: el("bank-lede")), "the question bank didn't open")
        sleep(2)
        bankTab("questions")
        solveFromTheList("phone")
    }

    /// A view saved on the laptop as a table, opened from the cards' Views menu: its filter comes with it, the questions one line each.
    func testTheTableOnTheIPhone() {
        app.launchArguments = ["-NexusTestBank"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.goStraight(to: "bank?class=chemistry-hl", until: el("bank-lede")), "the question bank didn't open")
        sleep(2)
        bankTab("questions")
        tap("bank-views", "no Views menu over the cards")
        let laptops = app.buttons["Structured ones"].firstMatch
        XCTAssertTrue(laptops.waitForExistence(timeout: 5), "the laptop's view isn't in the menu")
        laptops.tap()
        let tab = app.buttons["table-view-my-structured"].firstMatch
        for _ in 0..<4 where !tab.waitForExistence(timeout: 4) { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
        XCTAssertTrue(tab.exists && tab.isSelected, "the view didn't open the table on itself")
        shot("phone-bank-table")
        tap("bank-look", "no Cards | Table switch")
        let cards = app.segmentedControls["bank-look"].buttons["Cards"].firstMatch
        if !cards.isSelected { cards.tap() } // (the look is remembered)
        XCTAssertTrue(el("bank-views").waitForExistence(timeout: 8), "the cards didn't come back")
    }

    /// Solving from the list (Murtaza, Dec 1): every question of the filter in full, Done and Hard on each, Show markschemes, Collapse
    /// all, and a question's picture opens its board, which comes back to the list.
    func solveFromTheList(_ p: String) {
        let clip = el("bank-card-clip-2")
        tap("bank-card-clip-2", "the questions aren't shown in full")
        // the tap opened its board: close it and look at the list
        let close = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 30), "tapping a question in the list didn't open its board")
        sleep(3)
        shot("\(p)-bank-list-board")
        close.tap()
        XCTAssertTrue(clip.waitForExistence(timeout: 20), "closing the board didn't come back to the questions list")
        sleep(2)
        shot("\(p)-bank-list")

        // Done, then Hard in its place, then Hard off again
        let done = el("bank-card-done-2"), hard = el("bank-card-hard-2")
        tap("bank-card-done-2", "no Done on the question")
        XCTAssertTrue(waitOn(done), "Done didn't come on")
        tap("bank-card-hard-2", "no Hard on the question")
        XCTAssertTrue(waitOn(hard), "Hard didn't come on")
        XCTAssertEqual(done.value as? String, "off", "Done stayed on with Hard")
        shot("\(p)-bank-list-hard")
        tap("bank-card-hard-2", "no Hard on the question")
        sleep(1)

        // each question's markscheme part under it
        tap("bank-show-ms", "no Show markschemes")
        let ms = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'bank-card-ms-' OR identifier BEGINSWITH 'bank-card-no-ms-'")).firstMatch
        XCTAssertTrue(ms.waitForExistence(timeout: 20), "Show markschemes showed none")
        sleep(2)
        shot("\(p)-bank-list-markschemes")
        tap("bank-show-ms", "no Hide markschemes")

        // Collapse all: one line each; Show all in full again
        // "every question in full" is kept between launches (AppStorage bank.full), so an earlier test can leave it at one line each
        if el("bank-fold-all").label.contains("Show all") { tap("bank-fold-all", "no Show all in full"); sleep(1) }
        tap("bank-fold-all", "no Collapse all")
        // the list redraws every card: wait for the picture to go rather than looking once after a second (Dec 2 run)
        var gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: el("bank-card-clip-2"))
        if XCTWaiter().wait(for: [gone], timeout: 8) != .completed && el("bank-fold-all").label.contains("Collapse") {
            // a tap while the list still glided (after Hide markschemes) only stops it: the button still says Collapse all (Dec 4)
            sleep(1); tap("bank-fold-all", "no Collapse all")
            gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: el("bank-card-clip-2"))
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "Collapse all left the questions in full")
        }
        XCTAssertFalse(el("bank-card-clip-2").exists, "Collapse all left the questions in full")
        shot("\(p)-bank-list-collapsed")
        tap("bank-fold-all", "no Show all in full")
        XCTAssertTrue(el("bank-card-clip-2").waitForExistence(timeout: 10), "Show all in full didn't bring the questions back")
    }

    func waitOn(_ e: XCUIElement) -> Bool {
        let done = expectation(for: NSPredicate(format: "value == 'on'"), evaluatedWith: e)
        return XCTWaiter().wait(for: [done], timeout: 8) == .completed
    }

}
