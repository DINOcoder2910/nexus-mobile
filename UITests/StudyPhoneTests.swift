// covers: Sources/Study/{StudyTools,StudyLibrary,ReviewView,UploadSheet,SheetsBrowser,StudyPage,PracticeView,StudyViews}.swift, NC/{StudyDeck,StudyFSRS,StudyReviewFile,StudySession,StudySheets,StudySheetsTable,StudyUnits,StudyUpload,Review,Cards,Chem,Tools}.swift, Sources/Tutor/TutorDrawer.swift, Resources/Tools/**, @rustcore
import XCTest

/// Study on the iPhone (Nov 16 2026): the same features as the iPad, laid out for the phone: the Study page as one list (the practice
/// sheets on their own screen, with a Filter menu), units, Practice classifying, the chemistry tools and Upload a sheet (the demo's
/// canned Claude answer, -NexusStudyUploadDemo). Screenshots ("phone-study-…") are printed in the ui-check log. Skips on the iPad.
final class StudyPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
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
        // slow swipes, back the other way once the row is seen: a fast swipe flew past the units card once the Study page had more
        // tools above it (Dec 2)
        var tries = 0
        // (10: back from the sheets the page is at its foot, and the Study page has grown: R1 is far above)
        while !e.exists && tries < 10 { list.swipeDown(); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable) && tries < 12 {
            if e.exists && e.frame.midY < list.frame.midY { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
            tries += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap() }
        sleep(1)
    }

    func testStudyOnTheIPhone() {
        app.launchArguments = ["-NexusStudyUploadDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        shot("phone-study-home")

        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        sleep(1)
        shot("phone-study-page")
        app.collectionViews.firstMatch.swipeUp()
        sleep(1)
        shot("phone-study-page-lower")

        tap("study-sheets", "no Practice sheets row")
        XCTAssertTrue(el("study-sheet").waitForExistence(timeout: 8), "no sheets list")
        sleep(1)
        shot("phone-study-sheets")
        // the one table's sheet of tools: only the ones without a markscheme
        app.addTableCondition("ms", "table-option-none", phone: true, before: { self.shot("phone-study-sheets-filter") })
        XCTAssertTrue(app.buttons["table-chip-0"].firstMatch.waitForExistence(timeout: 5), "no chip says what is filtered")
        shot("phone-study-sheets-no-markscheme")
        app.buttons["table-chip-off-0"].firstMatch.tap()
        XCTAssertTrue(el("study-sheet").waitForExistence(timeout: 5), "taking the condition off didn't bring the sheets back")
        back()

        tap("study-theme-R1", "no R1 theme row")
        sleep(1)
        shot("phone-study-units")
        tap("study-unit-R1.2", "no R1.2 unit row")
        sleep(1)
        shot("phone-study-unit")
        back(); back()

        tap("study-practice-acids", "no Practice classifying row")
        XCTAssertTrue(el("practice-start").waitForExistence(timeout: 8), "Practice has no Start")
        el("practice-start").tap()
        XCTAssertTrue(el("practice-option-1").waitForExistence(timeout: 5), "no options")
        sleep(1)
        shot("phone-study-practice")
        el("practice-option-1").tap()
        sleep(1)
        shot("phone-study-practice-answer")
        back()

        for (tool, name) in [("vsepr", "phone-study-vsepr"), ("molecules", "phone-study-molecules"), ("acidbase", "phone-study-acidbase")] {
            tap("study-tool-" + tool, "no \(tool) row")
            // the tool is a web page: wait for its words, not a fixed time (the first page of a run loads slowest)
            // train 7 run 6 (twice): the VSEPR row sat under the nav bar, so the tap hit the bar and the Study page stayed (the video
            // shows it): when no web page came, pull the list down a little and tap the row again
            if !app.webViews.firstMatch.waitForExistence(timeout: 10) {
                app.collectionViews.firstMatch.swipeDown(velocity: .slow); sleep(1)
                tap("study-tool-" + tool, "no \(tool) row")
            }
            XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 20), "the \(tool) tool didn't open")
            XCTAssertTrue(app.webViews.firstMatch.staticTexts.firstMatch.waitForExistence(timeout: 45), "the \(tool) page stayed blank")
            sleep(2)
            shot(name)
            back()
        }

        tap("study-upload", "no Upload a sheet button")
        let sort = el("upload-sort")
        XCTAssertTrue(sort.waitForExistence(timeout: 10), "the upload doesn't ask what the file is")
        sort.tap()
        // the form's top (Claude's summary): File it is at the bottom of a list that only makes the rows on screen
        XCTAssertTrue(el("upload-summary").waitForExistence(timeout: 30), "the upload's form didn't come up")
        sleep(1)
        shot("phone-study-upload-form")
        app.swipeUp(); sleep(1)
        shot("phone-study-upload-form-lower")
        let file = el("upload-file")
        var n = 0
        while !(file.exists && file.isHittable) && n < 8 { app.swipeUp(); n += 1 }
        XCTAssertTrue(file.exists, "no File it")
        file.tap()
        XCTAssertTrue(el("upload-undo").waitForExistence(timeout: 10), "no Undo after filing")
        sleep(1)
        shot("phone-study-upload-filed")
    }
}
