// covers: Sources/Screens/ActionsView.swift, Sources/Shell/OpeningSign.swift, Sources/Store/NexusStore+Actions.swift, Sources/Study/Tests/**, Sources/Study/Maths/MathsPrep{Home,PaperView,Library}.swift, Sources/Study/{BankLibrary,BankTabs,BankStem,BankQuestionView,BankView,BankViewsMenu,PracticePaperSheet,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage,PractiseNow,CramView,MasteryView}.swift, NC/{MasteryMap,BankViews,BankTable}.swift, Sources/Boards/BoardController+{Question,Booklet,Snap,Sheets,Sitting}.swift, Sources/Boards/SideBySide.swift, Sources/Boards/BoardExport.swift, NC/MarkschemeAt.swift, NC/PaperSitting.swift, NC/{SharedBackend,Booklets,Paper,PdfSpan}.swift, @rustcore, Sources/Shortcuts/**, NC/Shortcuts.swift, @boardbar, Sources/Study/{BankLibrary,BankTabs,BankStem,BankQuestionView,BankView,PracticePaperSheet,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage,PractiseNow,CramView,MasteryView}.swift, NC/MasteryMap.swift, Sources/Study/{BankLibrary,BankQuestionView,BankView,PracticePaperSheet,BankFilterSheet,BankAllFilters,BankQuestionCard,BookletPane,StudyPage,PractiseNow,CramView,MasteryView}.swift, NC/QuestionRun.swift, Sources/Boards/BoardController+Run.swift, Sources/Boards/BoardPicture.swift
import XCTest

/// The question bank on the iPad (Nov 23 2026), as on the laptop: Study's Question bank (the papers, Working on, the questions with their
/// filters), a question's page (the question cut from its board, marks 1 2 3, the markscheme beside it), and Insert › Mark as question
/// on the paper's board. `-NexusTestBank` gives Chemistry HL's bank as the laptop leaves it (TestHooks.questionBank). The screenshots
/// ("pad-bank-…") are printed in the ui-check log. Skips itself on the iPhone; BankPhoneTests is its twin.
final class BankTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// (train 18 run 6) the navigation bars' first button was a hidden one (tap hit point {-1, -1}, nothing happened): tap the
    /// hittable BackButton, and again once if the page we want hasn't come
    func goBack(until id: String) {
        for _ in 0..<2 {
            _ = app.buttons["BackButton"].firstMatch.waitForExistence(timeout: 5)
            let back = app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.first { $0.isHittable }
            if let back { back.tap() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
            if el(id).waitForExistence(timeout: 6) { return }
        }
    }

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

    /// What moved the iPad's pages and boards (the app's NavTrace), printed with the steps.
    func trace(_ at: String) {
        let t = el("nav-trace")
        print("UISTEP trace \(at): " + (t.exists ? t.label : "(none)"))
    }

    /// Taps what has this identifier (or label), scrolling the list it is in until it can be tapped.
    /// A button in a sheet (All filters): pressed straight. `tap` swipes the list until it is hittable, and a swipe in a sheet
    /// can pull the sheet down (Dec 14: "All filters has no Source").
    func sheetTap(_ id: String, _ why: String) {
        let e = el(id)
        // 20 s: on a slow simulator, with the bank's paper boards being made one by one behind it, the sheet's sections
        // came after its Show button (train 16 run 7)
        XCTAssertTrue(e.waitForExistence(timeout: 20), why)
        e.tap()
    }

    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        let e = el(id)
        _ = e.waitForExistence(timeout: 8)
        // a list only keeps the rows near the screen. A row that is there but can't be tapped (off screen, or under the system's
        // notifications alert, which the first swipe answers) is scrolled toward: down when it is in the list's upper half. A row
        // that is gone may be above, so look up first (4 swipes), then down. Nov 23, PR #55: swiping only up lost the sidebar's
        // Study row, which the alert had made untappable while it was on screen.
        let l = list ?? page
        // Dec 4, PR #104: on a slow runner the Study page's list (collection view 1) wasn't there yet 2 s after the sidebar tap,
        // and the first swipe failed "No matches found for Element at index 1"
        _ = l.waitForExistence(timeout: 15)
        var downs = 0
        for _ in 0..<14 {
            if e.exists && e.isHittable { break }
            if e.exists {
                if e.frame.midY < l.frame.midY { l.swipeDown() } else { l.swipeUp() }
            } else if downs < 4 {
                l.swipeDown(); downs += 1
            } else {
                l.swipeUp()
            }
            sleep(1) // let the list settle: a tap while it glides only stops it (BankPhoneTests, Nov 24)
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
        findPage()
    }

    func launch(_ more: [String] = []) {
        app.launchArguments = ["-NexusTestBank", "-NexusTestNavTrace", "-NexusTestSlowToast"] + more  // a slow simulator took longer than the Undo bar's 5 s to reach Undo (train 9 run 2)
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
    }

    /// The list a tap swipes. By the way there (Study, the subject, its bank) it is the app's first; straight there, openBank finds it.
    var pageIndex = 0
    var page: XCUIElement { app.collectionViews.element(boundBy: pageIndex) }

    /// Chemistry HL's question bank, straight by its link: the way there (the sidebar, Study, its units, the bank's row) took 110 to 240
    /// seconds of each test, and testQuestionBank1StudyAndCram walks it.
    func openBank(_ more: [String] = []) {
        launch(more)
        let lede = el("bank-lede")
        XCTAssertTrue(app.goStraight(to: "bank?class=chemistry-hl", until: lede), "the question bank didn't open")
        sleep(2)
        findPage()
    }

    /// The bank's own list, for `page`: it lies under the tabs, which the words beside them (bank-lede) are part of.
    private func findPage() {
        let lede = el("bank-lede").frame
        let p = CGPoint(x: lede.midX, y: lede.midY + 300)
        pageIndex = app.collectionViews.allElementsBoundByIndex.lastIndex { $0.frame.contains(p) } ?? 0
    }

    /// A pill's menu stays open for more picks: a tap on the page's title bar, by a point taken from the element (the open menu makes
    /// the page not hittable, and Escape doesn't close a menu in the simulator, Dec 8 ci-lessons), closes it.
    func closeMenu() { app.navigationBars["Question bank"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }

    /// Study › Practise now › Mastery (Dec 12 2026, the laptop's Mastery.tsx): every unit in a row, and R3.1, felt hard in the
    /// Paper 2 sat two days ago (-NexusTestFelt), marked felt hard and shaky (nexus mastery.rs felt).
    func testMasteryMarksAUnitThatFeltHard() {
        app.launchArguments = ["-NexusTestFelt", "-NexusTestBank", "-NexusTestNavTrace"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachRow("study-mastery", timeout: 30), "no Mastery row in Practise now")
        el("study-mastery").tap()
        // the map is a lazy list from S1.1 down: R3.1 is made only once it's scrolled near (train 14 run 1 waited at the top)
        XCTAssertTrue(el("mastery-lede").waitForExistence(timeout: 20), "the mastery map didn't open")
        let unit = el("mastery-R3.1")
        var n = 0
        while !(unit.exists && unit.isHittable) && n < 14 { app.swipeUp(); n += 1 }
        XCTAssertTrue(unit.waitForExistence(timeout: 5), "the mastery map has no R3.1 row")
        XCTAssertTrue(unit.descendants(matching: .any)["mastery-felt"].firstMatch.exists, "R3.1 isn't marked felt hard after Paper 2")
        XCTAssertEqual(unit.descendants(matching: .any)["mastery-level-R3.1"].firstMatch.label, "shaky", "a unit felt hard counts as weak")
        shot("pad-mastery-felt")
    }

    // The bank in six tests, each from the start (Dec 21 2026: one test of 20 minutes, which failed 24 of 45 runs at some step or other
    // and then ran none of the steps after it). Numbered, so they keep their order.

    func testQuestionBank1StudyAndCram() {
        launch()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")

        // Practise now at the top: the sample's question marked Review later is one of its rows (the laptop's studyStand)
        XCTAssertTrue(reachRow("practise-review", timeout: 30), "no Review later row in Practise now")
        shot("pad-practise-now")
        // each unit's bank: a bar on its chip, and on its page how much is done with the questions not done (R3.1: the Acids paper's two)
        // (train 3 run 6: back up at Practise now, the units card was below the rows the list builds: swipe to the chip)
        let chip = el("study-chip-R3.1")
        XCTAssertTrue(reachRow("study-chip-R3.1", timeout: 10), "no R3.1 chip")
        XCTAssertTrue(chip.label.contains("0 of 2 bank questions done"), "the R3.1 chip doesn't say its bank: \(chip.label)")
        chip.tap()
        let facts = el("unit-bank")
        XCTAssertTrue(facts.waitForExistence(timeout: 15), "no Question bank on R3.1's page")
        XCTAssertTrue(el("unit-bank-go").exists, "no Practise the 2 not done")
        shot("pad-unit-bank")
        let unitBack = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        (unitBack.waitForExistence(timeout: 3) ? unitBack : app.navigationBars.buttons.firstMatch).tap()
        XCTAssertTrue(reachRow("practise-review", timeout: 10), "Back didn't return to the Study page")
        // Cram: the last hours before the paper, as the laptop's
        tap("study-cram", "no Cram on the Study page")
        XCTAssertTrue(el("cram-lede").waitForExistence(timeout: 15), "Cram didn't open")
        sleep(1)
        // its grade forecast under the lede, when the core forecasts this subject (none on a core without gradeForecast)
        let cramForecast = el("cram-forecast")
        if cramForecast.waitForExistence(timeout: 4) {
            XCTAssertTrue(cramForecast.label.hasPrefix("Forecast: Likely"), "the forecast line: \(cramForecast.label)")
        }
        shot("pad-cram")
        // a deck's weakest cards, weakest first and unscheduled, when the sample has any slipping
        let weakest = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cram-review-'")).firstMatch
        if weakest.exists && weakest.isHittable {
            weakest.tap()
            XCTAssertTrue(app.buttons["Show answer"].waitForExistence(timeout: 10), "the weakest cards didn't open as a review")
            shot("pad-cram-review")
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(el("cram-lede").waitForExistence(timeout: 10), "Close didn't return to Cram")
        }
        let cramBack = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        (cramBack.waitForExistence(timeout: 3) ? cramBack : app.navigationBars.buttons.firstMatch).tap()
        XCTAssertTrue(reachUnits(timeout: 10), "Back didn't return to the Study page from Cram")
        // Study's page: the bank right under Memorise, above the chemistry tools (it was the page's last section)
        let bankRow = el("study-bank")
        for _ in 0..<8 where !(bankRow.exists && bankRow.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(bankRow.waitForExistence(timeout: 10), "no Question bank on the Study page")
        shot("pad-study-bank-up")
        let toolsRow = el("study-paper1")
        if toolsRow.exists { XCTAssertLessThan(bankRow.frame.minY, toolsRow.frame.minY, "the Question bank comes before the chemistry tools") }
        // the bank in a few lines, the paper pinned as Working on
        tap("study-bank", "no Question bank on the Study page", in: app.collectionViews.firstMatch)
        // (the row half under the screen's foot takes the tap and doesn't open: Dec 22)
        if !el("bank-lede").waitForExistence(timeout: 10) {
            app.collectionViews.firstMatch.swipeUp(velocity: .slow); sleep(1)
            tap("study-bank", "no Question bank on the Study page", in: app.collectionViews.firstMatch)
        }
        XCTAssertTrue(el("bank-lede").waitForExistence(timeout: 10), "the question bank didn't open")
        sleep(2)
        shot("pad-bank")
    }

    func testQuestionBank2MakeATest() {
        openBank()
        // Make a test (Dec 14 2026): the papers, units and how many of each kind, each saying how many are free; Claude's own new
        // questions are its last choice (the Practice paper sheet: its units and marks; not written here, it asks Claude)
        bankTab("tests")
        tap("mp-make", "no Make a test in the bank's Tests")
        XCTAssertTrue(el("tm-make").waitForExistence(timeout: 10), "the Make a test sheet didn't open")
        // the kinds sit under the papers and units: with every paper a board (train 16) they can start below the sheet's fold
        let kind = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tm-kind-'")).firstMatch
        // the sheet's own list, by its id (firstMatch is the sidebar or the Study page under the sheet; an index read before the
        // list loads picks the page too, run 6)
        let sheetList = app.collectionViews["tm-list"]
        _ = sheetList.waitForExistence(timeout: 10)
        for _ in 0..<5 where !kind.waitForExistence(timeout: 3) { sheetList.swipeUp() }
        XCTAssertTrue(kind.waitForExistence(timeout: 5), "Make a test has no count for any kind of question")
        sleep(1)
        shot("pad-bank-test-maker")
        // only up: a swipe down on a sheet already at its top pulls the sheet away (run 8 lost "tm-list" that way)
        let claudeNew = el("tm-claude-new")
        for _ in 0..<8 where !(claudeNew.exists && claudeNew.isHittable) { sheetList.swipeUp(); sleep(1) }
        XCTAssertTrue(claudeNew.waitForExistence(timeout: 5), "no Or new questions written by Claude")
        claudeNew.tap()
        XCTAssertTrue(el("practice-write").waitForExistence(timeout: 5), "the Practice paper sheet didn't open")
        XCTAssertTrue(el("practice-marks").exists, "the Practice paper sheet has no marks")
        shot("pad-bank-practice-paper")
        tap("practice-cancel", "no Cancel on the Practice paper sheet")
        XCTAssertTrue(el("tm-make").waitForExistence(timeout: 5), "Cancel didn't go back to Make a test")
        // made at once (no note to Claude): it opens at its start, its source and the papers it came from on it
        el("tm-make").tap()
        XCTAssertTrue(el("mp-start").waitForExistence(timeout: 15), "the test didn't open at its start")
        // the source chip sits under the sections and instructions: on a slow simulator the start can be up before it is made
        let source = el("test-source")
        for _ in 0..<4 where !source.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(source.waitForExistence(timeout: 5), "the test doesn't say where it's from")
        sleep(2)
        shot("pad-bank-test-intro")
        // PDF to send: the test and its markscheme drawn as two PDFs, handed to the share sheet (AirDrop, Messages, Files…)
        tap("mp-send-pdf", "no PDF to send on the test")
        let shareSheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(shareSheet.waitForExistence(timeout: 30), "PDF to send didn't open the share sheet with the PDFs")
        sleep(1)
        shot("pad-bank-test-pdf-share")
        if app.buttons["Close"].exists { app.buttons["Close"].tap() } else { shareSheet.swipeDown(velocity: .fast) }
        XCTAssertTrue(el("mp-start").waitForExistence(timeout: 10), "the share sheet didn't close back to the test")
        goBack(until: "bank-lede")
        XCTAssertTrue(el("bank-lede").waitForExistence(timeout: 10), "Back didn't return to the question bank")
        // the tests made from this bank, findable: Generated from past papers, with the papers used
        XCTAssertTrue(el("mp-paper").waitForExistence(timeout: 10), "the test made isn't under Tests")
        sleep(1)
        shot("pad-bank-tests")
        bankTab("mistakes")
        XCTAssertTrue(el("mistakes-lede").waitForExistence(timeout: 10), "the Mistakes tab is empty")
        shot("pad-bank-mistakes")
    }

    func testQuestionBank3FindingPapers() {
        openBank()
        bankTab("papers")
        // the card's own id doesn't come through a List row on the iPad (a9e4986), so look for its section's title and its Go on chip
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Working on'")).firstMatch.exists,
                      "no Working on (the pinned Acids paper)")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Go on at'")).firstMatch.exists,
                      "the pinned Acids paper has no Go on at its bookmark")

        // finding papers: the filters right on the page (Dec 8, no sheet): Source picked from its pill's menu (it stays open for
        // more), where each is from read off its folder and name; here the old-syllabus test from a past year
        tap("bank-pf-origin", "no Source pill for the papers")
        let past = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Past years'")).firstMatch
        XCTAssertTrue(past.waitForExistence(timeout: 5), "the papers' Source has no Past years' school tests")
        XCTAssertTrue(el("bank-pf-quick-ms").exists, "the papers' quick picks aren't on the page")
        past.tap()
        sleep(1)
        shot("pad-bank-papers-source-menu")
        closeMenu()
        XCTAssertTrue(el("bank-pf-origin").label.contains("Past years"), "the Source pill doesn't say what's picked: \(el("bank-pf-origin").label)")
        XCTAssertTrue(el("bank-pf-added").exists, "no Added for the papers")
        // the list draws only the rows on screen, and the papers sit under Working on: scroll to it (Dec 2, PR #89)
        // the past year's test is the Kinetics paper; look for its title, not a label (a question row's unit says "Mole & Atomic
        // Structure" further down, and the old check found that one, Dec 8)
        let atomic = app.buttons.matching(NSPredicate(format: "identifier == 'bank-paper-title' AND label BEGINSWITH 'Kinetics'")).firstMatch
        var pastSwipes = 0
        while !atomic.exists && pastSwipes < 4 { page.swipeUp(velocity: .slow); pastSwipes += 1 }
        XCTAssertTrue(atomic.waitForExistence(timeout: 5), "the past year's test isn't listed")
        // each paper shows its first page; Peek shows its first pages without opening it
        XCTAssertTrue(el("bank-paper-thumb").waitForExistence(timeout: 5), "a paper has no first page on its row")
        shot("pad-bank-papers-past-tests")
        tap("bank-paper-peek", "a paper has no Peek")
        XCTAssertTrue(el("bank-paper-peek-pages").waitForExistence(timeout: 10), "Peek didn't show the paper's pages")
        shot("pad-bank-paper-peek")
        let away = app.otherElements["PopoverDismissRegion"]
        if away.exists { away.tap() } else { closeMenu() }
        XCTAssertFalse(el("bank-paper-peek-pages").waitForExistence(timeout: 2), "Peek didn't close")
        sleep(1)
        for _ in 0..<pastSwipes { page.swipeDown(velocity: .slow) }
        tap("bank-pf-clear", "no Clear beside the papers' filters")
        sleep(1)
        // the papers' order has Newest added: a heading per day added, newest first (Dec 12: his iPad lacked it, the Dec 8 branch
        // never rode a train)
        tap("bank-papers-order", "no order button for the papers")
        let newest = app.buttons["Newest added"].firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 5), "the papers' order has no Newest added")
        shot("pad-bank-papers-order-menu")
        newest.tap()
        sleep(2)
        let addedHead = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added ' OR label BEGINSWITH 'Day added not known'")).firstMatch
        XCTAssertTrue(el("bank-papers-order").label.contains("Newest added"), "the order button doesn't say Newest added: \(el("bank-papers-order").label)")
        var headSwipes = 0
        while !addedHead.waitForExistence(timeout: 4) && headSwipes < 3 { page.swipeUp(velocity: .slow); headSwipes += 1 }
        XCTAssertTrue(addedHead.exists, "Newest added shows no day headings")
        shot("pad-bank-papers-newest-added")
        for _ in 0..<headSwipes { page.swipeDown(velocity: .slow) }
        sleep(1)
        tap("bank-papers-order", "no order button for the papers")
        let folder = app.buttons["Folder"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5), "the papers' order has no Folder")
        folder.tap()
        sleep(2)
        page.swipeDown(velocity: .fast)
        sleep(1)

        // a paper not sorted yet sorts here, and one with no markscheme gets one written here: no laptop needed (Dec 4). Not tapped:
        // both ask Claude.
        // (the list draws only the rows near the screen, and another paper not sorted yet may come first: scroll until both show)
        let sortHere = el("bank-paper-sort"), writeMs = el("bank-paper-markscheme")
        var sortSwipes = 0
        while !(sortHere.exists && writeMs.exists) && sortSwipes < 10 { page.swipeUp(velocity: .slow); sortSwipes += 1; sleep(1) }
        XCTAssertTrue(sortHere.waitForExistence(timeout: 5), "the Kinetics paper, not sorted yet, has no Sort it")
        XCTAssertTrue(writeMs.waitForExistence(timeout: 5), "a paper with no markscheme has no Write a markscheme")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'on the laptop (Study'")).firstMatch.exists,
                       "a paper still says to sort it on the laptop")
        shot("pad-bank-sort-here")
        for _ in 0..<(sortSwipes + 1) { page.swipeDown(velocity: .slow) }
    }

    func testQuestionBank4Filters() {
        openBank()
        // the questions' filters on the page (Dec 8): a quick pick, two units with Any / All beside them (OR / AND), Match all /
        // Match any once two filters are set, and Added
        bankTab("questions")
        tap("bank-f-quick-review", "no Review later quick pick on the page")
        sleep(1)
        XCTAssertTrue(el("bank-f-mark").label.contains("Review later"), "the Marked pill doesn't say Review later: \(el("bank-f-mark").label)")
        XCTAssertTrue(el("bank-f-pace").exists, "no Timed pill (the laptop's More filters) on the page")
        shot("pad-bank-filter-review")
        tap("bank-f-unit", "no Unit pill")
        let unitPicks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bank-f-unit-' AND NOT identifier ENDSWITH '-none' AND NOT identifier ENDSWITH '-anyall' AND NOT identifier ENDSWITH '-selectall' AND NOT identifier ENDSWITH '-except' AND NOT identifier ENDSWITH '-join'"))
        XCTAssertTrue(unitPicks.firstMatch.waitForExistence(timeout: 5), "the Unit pill's menu has no units")
        unitPicks.element(boundBy: 0).tap()
        sleep(1)
        unitPicks.element(boundBy: 1).tap()
        sleep(1)
        shot("pad-bank-filter-units")
        closeMenu()
        shot("pad-bank-filter-units-closed")
        // (the page can be back at its top after the menu closes, and a list only holds the rows near the screen: Dec 22)
        let anyAll = el("bank-f-unit-anyall")
        for _ in 0..<8 where !anyAll.exists { page.swipeUp(velocity: .slow); sleep(1) }
        XCTAssertTrue(anyAll.waitForExistence(timeout: 5), "two units picked, but no Any / All beside the Unit pill")
        XCTAssertEqual(anyAll.value as? String, "Any", "two units start on Any (OR)")
        anyAll.tap()
        sleep(1)
        XCTAssertEqual(el("bank-f-unit-anyall").value as? String, "All", "Any / All didn't switch to All (AND)")
        // And / Or per filter (Dec 14, in place of one Match all / Match any): each set filter has its own, starting on And
        let unitJoin = el("bank-f-unit-join")
        XCTAssertTrue(unitJoin.waitForExistence(timeout: 5), "two filters set, but no And / Or before the Unit pill")
        XCTAssertEqual(unitJoin.value as? String, "And", "a filter starts on And")
        XCTAssertTrue(el("bank-f-mark-join").exists, "no And / Or before the Marked pill")
        unitJoin.tap()
        sleep(1)
        XCTAssertEqual(el("bank-f-unit-join").value as? String, "Or", "And / Or didn't switch to Or")
        shot("pad-bank-filters-any-all")
        // All filters (Dec 14): the big sheet back beside the pills; Source opens down to its folders and single papers, Marks
        // to its numbers, and a filter can be All except these
        tap("bank-f-all", "no All filters beside the pills")
        // 20 s for every wait in the All filters sheet: on a slow simulator the bank's papers are still being made into boards
        // behind it, and each wait came up short in turn (train 16 runs 7 and 9). The press can land while the Any / All menu
        // above is still closing and only finish closing it (train 16+17 run 3: no sheet in 20 s): one more press then.
        if !el("bank-fm-show").waitForExistence(timeout: 8) { tap("bank-f-all", "no All filters beside the pills") }
        XCTAssertTrue(el("bank-fm-show").waitForExistence(timeout: 20), "All filters has no Show button")
        sheetTap("bank-fm-tab-origin", "All filters has no Source")
        let opens = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bank-fm-origin-open-'"))
        if opens.firstMatch.waitForExistence(timeout: 20) { opens.firstMatch.tap(); sleep(1) }
        shot("pad-bank-all-filters-source")
        sheetTap("bank-fm-tab-marks", "All filters has no Marks")
        sheetTap("bank-fm-marks-open-3-4", "Marks 3-4 doesn't open down")
        XCTAssertTrue(el("bank-fm-marks-3").waitForExistence(timeout: 20), "3-4 marks has no 3 marks inside it")
        sheetTap("bank-fm-marks-3-4", "no 3-4 marks to tick")
        let except = app.buttons["All except these"].firstMatch
        XCTAssertTrue(except.waitForExistence(timeout: 20), "a filter picked has no All except these")
        except.tap()
        sleep(1)
        shot("pad-bank-all-filters-except")
        sheetTap("bank-fm-done", "All filters has no Done")
        sleep(1)
        XCTAssertTrue(el("bank-f-chip-marks").waitForExistence(timeout: 20), "the marks picked in All filters show no chip by the pills")
        tap("bank-f-added", "no Added pill")
        tap("bank-f-added-7", "Added has no Last week")
        sleep(1)
        XCTAssertTrue(el("bank-f-added").label.contains("Last week"), "the Added pill doesn't say Last week: \(el("bank-f-added").label)")
        shot("pad-bank-filters-added")
        tap("bank-f-clear", "no Clear beside the questions' filters")
    }

    /// The Table look: the filters over the one table, a view of its own, one saved on the laptop, which brings its filter, and one saved
    /// here with the filters on now.
    func testQuestionBank7TheTable() {
        openBank()
        bankTab("questions")
        let look = app.segmentedControls["bank-look"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 8), "no Cards | Table switch")
        XCTAssertTrue(look.buttons["Cards"].isSelected, "the bank doesn't open on the cards")
        look.buttons["Table"].tap()
        let unit = app.buttons["table-view-unit"].firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "the Table look has no views of its own")
        XCTAssertTrue(el("bank-find").exists && el("bank-f-type").exists, "Find or the filters went with it")
        XCTAssertFalse(el("bank-views").exists, "the Views menu stands beside the table's strip")
        XCTAssertTrue(el("table-head-difficulty").waitForExistence(timeout: 5), "no Difficulty column")
        shot("pad-bank-table")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table-row-'"))
        let all = rows.count
        let laptops = app.buttons["table-view-my-structured"].firstMatch
        XCTAssertTrue(laptops.waitForExistence(timeout: 8), "the laptop's view isn't in the strip")
        laptops.tap()
        sleep(2)
        XCTAssertTrue(el("bank-f-type").label.contains("Structured"), "the laptop's view didn't bring its filter: \(el("bank-f-type").label)")
        XCTAssertTrue(laptops.isSelected, "he isn't on the view he pressed")
        XCTAssertTrue(rows.count > 0 && rows.count < all, "the view leaves \(rows.count) of \(all) questions")
        shot("pad-bank-table-laptop-view")
        app.buttons["table-views-more"].firstMatch.tap()
        app.pickInMenu("table-view-new")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "nothing asks for the view's name")
        name.typeText("Mine")
        app.alerts.buttons["Save"].firstMatch.tap()
        let mine = app.buttons["table-view-my-mine"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "the new view isn't in the strip")
        look.buttons["Cards"].tap()
        // the filters stay with the look changed, and the Cards' menu has the same views
        XCTAssertTrue(el("bank-views").waitForExistence(timeout: 8), "no Views menu over the cards")
        XCTAssertTrue(el("bank-f-type").label.contains("Structured"), "the filter went with the table")
        el("bank-views").tap()
        let saved = app.buttons["Mine"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the table's view isn't among the bank's views")
        saved.tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 8) && mine.isSelected, "the view didn't open the table on itself")
        look.buttons["Cards"].tap() // (the look is remembered)
        XCTAssertTrue(el("bank-views").waitForExistence(timeout: 8), "the cards didn't come back")
    }

    func testQuestionBank5Orders() {
        openBank()
        bankTab("questions")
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
        XCTAssertTrue(heading("Question 1").waitForExistence(timeout: 8) || { page.swipeUp(); return heading("Question 1").waitForExistence(timeout: 5) }(), "no Question 1 heading")
        shot("pad-bank-by-number")
        XCTAssertTrue(heading("Question 2").waitForExistence(timeout: 2) || { page.swipeUp(); return heading("Question 2").waitForExistence(timeout: 5) }(), "no Question 2 heading")
        shot("pad-bank-by-number-2")
        order("Where it's from")
        shot("pad-bank-by-origin")
        order("Unit")
        let unit = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Electron configurations'")).firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 8) || { page.swipeUp(); return unit.waitForExistence(timeout: 5) }(), "no S1.3 Electron configurations heading")
        shot("pad-bank-by-unit")
        order("Newest added")
        let byAdded = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Added ' OR label BEGINSWITH 'Day added not known'")).firstMatch
        XCTAssertTrue(byAdded.waitForExistence(timeout: 8) || { page.swipeUp(); return byAdded.waitForExistence(timeout: 5) }(), "the questions' Newest added shows no day headings")
        shot("pad-bank-by-added")
        order("Paper order")
        tap("bank-fold-all", "no Show all in full")
        page.swipeDown(velocity: .fast)
        page.swipeDown(velocity: .fast)
    }

    func testQuestionBank6AQuestionAndItsBoard() {
        openBank()
        // Go on at Q2: the question cut from its board, with the handwriting under it
        bankTab("papers")
        tap("bank-paper-continue", "no Go on at for the bookmarked paper")
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 30), "the question's page didn't open")  // run 11: it opened, after 10 s
        XCTAssertTrue(el("bq-clip").waitForExistence(timeout: 15), "no clip of the question from its board")
        // the "Opening…" sign (Dec 14) goes once the question is in
        let openingSign = el("opening")
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: openingSign)], timeout: 8) == .completed, "the Opening sign stayed after the question was in")
        sleep(3)
        shot("pad-bank-question")

        // 1 2 3: Done
        tap("bq-done", "no Done button")
        sleep(1)
        XCTAssertTrue(el("bq-done").isSelected, "Done isn't shown as the mark")
        shot("pad-bank-marked")
        // Hard asks why it lost marks; Done again puts the mark back for what follows
        tap("bq-hard", "no Hard button")
        // let the mark's write and the reads after it (the bank, Practise now's stand) settle before asking for the picker: on a
        // slow runner the first look right after Hard timed out evaluating the page (ui-check on f874fc5, Dec 4)
        sleep(3)
        XCTAssertTrue(el("why-command-term").waitForExistence(timeout: 10), "Hard doesn't ask why it lost marks")
        tap("why-command-term", "no Misread the command term")
        sleep(1)
        XCTAssertTrue(el("why-command-term").isSelected, "the reason isn't shown as picked")
        shot("pad-bank-why")
        tap("bq-done", "no Done button")
        sleep(1)

        // the markscheme beside the question
        if el("bq-ms").waitForExistence(timeout: 10) {
            tap("bq-ms", "no Markscheme button")
            XCTAssertTrue(el("bq-ms-pane").waitForExistence(timeout: 10), "the markscheme didn't open beside the question")
            sleep(3)
            shot("pad-bank-markscheme")
            tap("bq-ms", "no Hide the markscheme button")
            sleep(1)
        } else {
            shot("pad-bank-no-markscheme")
            XCTFail("the Acids paper's markscheme wasn't found")
        }

        // the data booklet beside the question (the laptop's D): chemistry's first, physics' one tap away
        tap("bq-booklet", "no Data booklet button")
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open beside the question")
        sleep(3)
        shot("pad-bank-booklet")
        let physics = el("bq-booklet-subjects").buttons["Physics HL"].firstMatch
        XCTAssertTrue(physics.waitForExistence(timeout: 5), "the booklet pane has no switch to physics' booklet")
        physics.tap()
        sleep(2)
        shot("pad-bank-booklet-physics")
        let maths = el("bq-booklet-subjects").buttons["Math AA HL"].firstMatch
        XCTAssertTrue(maths.waitForExistence(timeout: 5), "the booklet pane has no switch to maths' formula booklet")
        maths.tap()
        sleep(2)
        shot("pad-bank-booklet-maths")
        el("bq-booklet-subjects").buttons["Chemistry HL"].firstMatch.tap()
        tap("bq-booklet", "no Hide the data booklet button")
        sleep(1)

        // Write on it opens the paper's board; Insert › Mark as question boxes a question into the bank
        tap("bq-board", "no Write on it")
        let boardOpened = app.buttons["Insert"].firstMatch.waitForExistence(timeout: 30)
        trace("after Write on it")
        XCTAssertTrue(boardOpened, "the paper's board didn't open")
        sleep(3)
        shot("pad-bank-board")
        // the board's Markscheme opens beside it at the answer to the question in view (when the paper's answers are found)
        if el("board-ms").waitForExistence(timeout: 5) {
            el("board-ms").tap()
            sleep(3)
            shot("pad-bank-board-markscheme")
            if el("board-ms").exists { el("board-ms").tap(); sleep(1) }
        }
        // Sit it (the laptop's sitting.tsx): a clock at the top, the markscheme shut until Finish, then Mark it and the score
        if el("sit-it").waitForExistence(timeout: 5) {
            el("sit-it").tap()
            XCTAssertTrue(el("sit-left").waitForExistence(timeout: 10), "Sit it shows no clock")
            if el("board-ms").exists { XCTAssertTrue(el("board-ms").isEnabled, "the markscheme stays open while the clock runs (his Dec 13 ask)") }
            XCTAssertFalse(el("sit-it").exists, "Sit it stays in the bar while sitting")
            XCTAssertFalse(el("sit-stop").exists, "Stop is in Edit, not on the clock")
            shot("pad-sit-clock")
            // the panel: dragged, it moves; Hide leaves the time alone (the sitting runs on), its arrow brings it back
            let panel = el("sit-grip")
            let before = panel.frame
            panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -150, dy: 220)))
            sleep(1)
            XCTAssertGreaterThan(el("sit-grip").frame.minY, before.minY + 100, "the clock's panel doesn't follow a drag")
            tap("sit-hide", "no Hide on the clock")
            XCTAssertTrue(el("sit-show").waitForExistence(timeout: 5), "Hide doesn't leave the time alone")
            XCTAssertFalse(el("sit-finish").exists, "Hide keeps the buttons")
            XCTAssertTrue(el("sit-left").exists, "the time goes when hidden")
            shot("pad-sit-hidden")
            tap("sit-show", "no arrow to show it again")
            XCTAssertTrue(el("sit-finish").waitForExistence(timeout: 5), "the buttons don't come back")
            // Edit: Stop asks first, and Keep it keeps the sitting
            tap("sit-edit", "no Edit on the clock")
            shot("pad-sit-edit")
            let stop = app.buttons["Stop sitting…"]
            if stop.waitForExistence(timeout: 5) {
                stop.tap()
                // train 16+17 run 9: the menu was still opening and the first tap was lost (the menu still listed Stop)
                let ask = app.alerts["Stop this sitting?"]
                if !ask.waitForExistence(timeout: 5) && stop.exists { stop.tap() }
                XCTAssertTrue(ask.waitForExistence(timeout: 10), "Stop doesn't ask first")
                app.alerts.buttons["Keep it"].tap()
                XCTAssertTrue(el("sit-finish").waitForExistence(timeout: 5), "Keep it ended the sitting")
            }
            el("sit-pause").tap()
            XCTAssertTrue(el("sit-resume").waitForExistence(timeout: 5), "Pause doesn't stop the clock")
            el("sit-resume").tap()
            tap("sit-finish", "no Finish")
            if el("sit-q").waitForExistence(timeout: 10) {
                let got = el("sit-got")
                // train 3 run 7: the first tap didn't give the box the keyboard ("Neither element nor any descendant has keyboard focus")
                var tries = 0
                repeat { got.tap(); sleep(1); tries += 1 } while !((got.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) && tries < 4
                got.typeText("1")
                sleep(2)
                shot("pad-sit-mark")
                tap("sit-mark-later", "Mark it has no Later")
            }
            XCTAssertTrue(el("sit-close").waitForExistence(timeout: 10), "no score after marking")
            shot("pad-sit-score")
            tap("sit-close", "the score can't be put away")
            XCTAssertTrue(el("sit-it").waitForExistence(timeout: 5), "no Sit it again after the score is put away")
        } else {
            shot("pad-sit-none")
        }
        if el("board-mode-menu").exists { el("board-mode-menu").tap(); app.buttons["Insert"].firstMatch.tap(); sleep(1) } // a folded bar
        else { el("board-mode-insert").tap(); sleep(1) }
        tap("insert-question", "Insert has no Mark as question", in: app)
        let box = el("question-box")
        XCTAssertTrue(box.waitForExistence(timeout: 5), "no box to draw round the question")
        sleep(1)
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.30))
        from.press(forDuration: 0.3, thenDragTo: box.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.42)))
        // the board's toast (board-toast) says where it went, or why not
        let added = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is in the question bank'")).firstMatch
        let toast = el("board-toast")
        XCTAssertTrue(added.waitForExistence(timeout: 10),
                      "no word that the question went into the bank (the toast: \(toast.exists ? toast.label : "none"))")
        shot("pad-bank-marked-on-board")

        // back from the board to the question
        // the board's own back button (BoardBar: "Close the board"); there is no navigation bar Close over a board
        let close = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the board has no Close the board"); close.tap()
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 15), "closing the board didn't come back to the question")
        sleep(2)
        shot("pad-bank-back-to-question")

        // Solve full screen (the laptop's F): the board over the whole screen from the question; Close comes back to it
        let count = el("bq-count").label
        tap("bq-solve", "no Solve full screen")
        let back = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 30), "Solve full screen didn't open the board")
        sleep(3)
        shot("pad-bank-solve")
        // from question to question on the board itself (Dec 24), the tick marks it Done, and closing comes back to the one he is at
        let name = app.buttons["board-title"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "solving, the bar doesn't name the question")
        let was = name.label
        XCTAssertTrue(was.contains("Question"), "solving, the bar says \(was) instead of the question")
        let next = el("board-q-next"), prev = el("board-q-prev")
        XCTAssertTrue(next.exists && prev.exists, "solving, the bar has no Previous and Next question")
        XCTAssertTrue(next.isEnabled || prev.isEnabled, "the board knows only this one question")
        let forward = next.isEnabled
        (forward ? next : prev).tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", was), object: name)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 20), .completed, "the bar still names \(was) after \(forward ? "Next" : "Previous") question")
        sleep(2)
        shot("pad-bank-solve-next")
        let tick = el("board-q-done")
        XCTAssertEqual(tick.label, "Mark Done")
        tick.tap()
        XCTAssertTrue(app.buttons["Done, tap to take it back"].firstMatch.waitForExistence(timeout: 5), "the tick doesn't show Done")
        shot("pad-bank-solve-done")
        app.buttons["Done, tap to take it back"].firstMatch.tap()
        // Room to work: space under the question, and Undo takes it back
        let room = el("board-q-room"), undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 10), "solving, the bar has no Room to work")
        room.tap()
        sleep(2)
        shot("pad-bank-solve-room")
        XCTAssertTrue(undo.isEnabled, "Room to work can't be undone")
        undo.tap()
        sleep(1)
        // and back again, so the rest of this test is at the question it opened
        (forward ? prev : next).tap()
        let home = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", was), object: name)
        XCTAssertEqual(XCTWaiter().wait(for: [home], timeout: 20), .completed, "the other way didn't go back to \(was)")
        (forward ? next : prev).tap()
        sleep(3)
        // the data booklet beside the board while solving (the bar's Data booklet)
        let book = el("board-booklet")
        XCTAssertTrue(book.waitForExistence(timeout: 10), "solving, the board's bar has no Data booklet")
        book.tap()
        XCTAssertTrue(el("bq-booklet-pane").waitForExistence(timeout: 10), "the data booklet didn't open beside the board")
        sleep(3)
        shot("pad-bank-solve-booklet")
        back.tap()
        XCTAssertTrue(el("bq-count").waitForExistence(timeout: 15), "closing the full screen board didn't come back to the question")
        XCTAssertNotEqual(el("bq-count").label, count, "closing the board came back to the question it was opened from, not the one he went to")
        shot("pad-bank-back-to-next")
    }

    /// Insert space inside a question (Murtaza, Dec 15 2026): the room opened on the paper shows in the question's picture as
    /// blank room under its words, the page itself at its own shape, never the whole page stretched over the room
    /// (BoardExport.draw drew each page into its frame, which spans the room). `-NexusTestBankSpace` opens 360 of room in question 2.
    func testRoomInAQuestionKeepsThePageItsShape() {
        openBank(["-NexusTestBankSpace"])
        bankTab("questions")
        // the list builds only the rows near the screen: tap() scrolls to question 2 (run 49518227992 waited without scrolling).
        // Its board opens with the page in two parts and the room between; closing it comes back to its picture in the list
        let clip = el("bank-card-clip-2")
        tap("bank-card-clip-2", "the questions aren't shown in full")
        let close = app.buttons["Close the board"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 30), "tapping the question didn't open its board")
        sleep(3)
        shot("pad-bank-space-board")
        close.tap()
        XCTAssertTrue(clip.waitForExistence(timeout: 20), "closing the board didn't come back to the questions list")
        sleep(3)
        shot("pad-bank-space-list")
    }

    func testSolvingFromTheListOnTheIPad() {
        openBank()
        bankTab("questions")
        solveFromTheList("pad")
        // History (the sidebar foot's clock): the Done and the Hard just pressed, newest first, each with Undo
        let history = app.buttons["sidebar-history"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 20), "no History icon at the sidebar's foot")
        history.tap()
        let marked = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Marked question 2'")).firstMatch
        XCTAssertTrue(marked.waitForExistence(timeout: 15), "History doesn't list the question's Done and Hard")
        sleep(1)
        shot("pad-actions")
    }

    /// A repeat (Dec 14, bank sort's repeats): a sheet's question already in the bank says so on its page instead of who sorted it,
    /// and one tap opens the question it repeats (whose markscheme it uses). The sample's Energetics Q2 (Review later) repeats the
    /// Atomic structure test's Q2.
    func testARepeatShowsTheQuestionItRepeats() {
        launch()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachRow("practise-review", timeout: 30), "no Review later row in Practise now")
        tap("practise-review", "no Review later row")
        // Link repeats, on a core that has it (rebuilt from nexus after Dec 14): it looks through the bank and says what it found
        let linkBtn = el("bank-link-repeats")
        if linkBtn.waitForExistence(timeout: 5) {
            linkBtn.tap()
            let said = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'in your bank twice' AND NOT (label BEGINSWITH 'Looking')")).firstMatch // (the progress line "Looking for questions in your bank twice…" has the words too)
            XCTAssertTrue(said.waitForExistence(timeout: 30), "Link repeats said nothing")
            shot("pad-bank-link-repeats")
        }
        tap("bank-q-2", "the bank didn't list the Review later question")
        let facts = el("bq-facts")
        XCTAssertTrue(facts.waitForExistence(timeout: 15), "the question's page didn't open")
        if !facts.label.contains("already in your bank") {
            // a core that shows each question once (rebuilt after Dec 15) lists the repeat as the question it repeats: that page is
            // the first one's, with the copy's mark and where it was given (train 18 run 5: S1.3 "Sorted by the decision model")
            XCTAssertTrue(facts.label.contains("decision model"), "the page says neither it's a repeat nor the sorted original: \(facts.label)")
            let via = el("bq-via")
            XCTAssertTrue(via.waitForExistence(timeout: 10), "the first one's page doesn't say where the copy's mark was given")
            XCTAssertTrue(via.label.contains("Energetics test"), "the shared mark doesn't say where it was given: \(via.label)")
            shot("pad-bank-shared-mark")
            return
        }
        XCTAssertTrue(facts.label.contains("already in your bank"), "the repeat's page doesn't say it's already in the bank: \(facts.label)")
        let same = el("bq-same")
        XCTAssertTrue(same.waitForExistence(timeout: 5), "no link to the question it repeats")
        XCTAssertTrue(same.label.contains("Atomic structure test"), "the link doesn't name the paper: \(same.label)")
        sleep(1)
        shot("pad-bank-repeat")
        same.tap()
        let pred = NSPredicate(format: "label CONTAINS 'decision model'")
        let other = app.descendants(matching: .any).matching(identifier: "bq-facts").matching(pred).firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 15), "the link didn't open the Atomic structure test's question")
        // one mark per question (a core rebuilt after Dec 15): the copy's Review later shows here, with where the working is
        let via = el("bq-via")
        if via.waitForExistence(timeout: 5) {
            XCTAssertTrue(via.label.contains("Energetics test"), "the shared mark doesn't say where it was given: \(via.label)")
            shot("pad-bank-shared-mark")
        }
    }

    /// Solving from the list (Murtaza, Dec 1): every question of the filter in full, Done and Hard on each, Show markschemes, Collapse
    /// all, and a question's picture opens its board, which comes back to the list.
    func solveFromTheList(_ p: String) {
        let clip = el("bank-card-clip-2")
        tap("bank-card-clip-2", "the questions aren't shown in full")
        // the tap opened its board: close it and look at the list
        let close = app.buttons["Close the board"].firstMatch
        let listBoard = close.waitForExistence(timeout: 30)
        trace("after tapping a question in the list")
        XCTAssertTrue(listBoard, "tapping a question in the list didn't open its board")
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
        // the bar says what it did, with Undo (Actions): Undo puts Done back, then Hard again
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo on the bar after Hard")
        // press at once: the shot before it used up the bar's 12 s on a slow simulator (train 12 run 9); the bar was shown in train 7
        undo.tap()
        // Undo goes through the core and reloads the list: on a busy CI Mac it came at 9 s (train 9 run 1)
        XCTAssertTrue(waitOn(done, timeout: 20), "Undo didn't put Done back")
        XCTAssertEqual(hard.value as? String, "off", "Hard stayed on after Undo")
        tap("bank-card-hard-2", "no Hard on the question")
        XCTAssertTrue(waitOn(hard), "Hard didn't come on again")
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
        tap("bank-fold-all", "no Collapse all")
        sleep(1)
        XCTAssertFalse(el("bank-card-clip-2").exists, "Collapse all left the questions in full")
        shot("\(p)-bank-list-collapsed")
        tap("bank-fold-all", "no Show all in full")
        // the list keeps the scroll place it had folded, so question 2 may be built off screen: look back up the list for it
        var back = 0
        while !el("bank-card-clip-2").waitForExistence(timeout: 5) && back < 4 { app.swipeDown(); back += 1 }
        // or it is further down: the swipes up the page can end at its top, above the questions
        back = 0
        while !el("bank-card-clip-2").exists && back < 12 { app.swipeUp(velocity: .slow); back += 1 }
        XCTAssertTrue(el("bank-card-clip-2").exists, "Show all in full didn't bring the questions back (the toggle reads \(el("bank-fold-all").label))")
    }

    func waitOn(_ e: XCUIElement, timeout: TimeInterval = 8) -> Bool {
        let done = expectation(for: NSPredicate(format: "value == 'on'"), evaluatedWith: e)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

}
