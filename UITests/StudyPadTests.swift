// covers: Sources/Study/{StudyTools,StudyLibrary,ReviewView,UploadSheet,SheetsBrowser,StudyPage,ExamReadiness,PracticeView,StudyViews,UnitsUpdate}.swift, NC/{StudyDeck,StudyFSRS,StudyReviewFile,StudySession,StudySheets,StudySheetsTable,StudyUnits,StudyUpload,Review,Cards,Chem,Tools}.swift, Sources/Tutor/TutorDrawer.swift, Resources/Tools/**, @rustcore
import XCTest

/// Study on the iPad (Nov 16 2026): a chemistry workstream's Study page (units, Memorise, tools, the practice sheets beside them), a
/// theme's units and a unit, Practice classifying, the VSEPR chart, Enthalpies and Molecules on their own screens, and Upload a sheet
/// with the demo's canned Claude answer (-NexusStudyUploadDemo). The screenshots ("pad-study-…") are printed in the ui-check log.
/// Skips itself on the iPhone.
final class StudyPadTests: XCTestCase {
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

    /// Taps what has this identifier (or label), scrolling the list it is in until it can be tapped.
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        // a list only keeps the rows on screen: a row that is gone may be above (the page is still scrolled down), so look up first, then down
        let l = list ?? app.collectionViews.firstMatch
        var tries = 0
        // since Study's launcher (train 8) sits above the tools, the page's foot (practice, bank) is further from them: 4 swipes
        // up from there no longer reached the tools (train 10 run 1 "no vsepr row", the tree held only units, practice and bank)
        while !e.exists && tries < 10 { l.swipeDown(); tries += 1 }
        tries = 0
        // a row that is there but not hittable yet (the sidebar still settling after the sample data) is waited for, not swiped
        // away: train 10 run 2 swiped the sidebar to its foot from a Study row that was on screen ("no Study row")
        while !(e.exists && e.isHittable) && tries < 8 { if e.exists { sleep(1) } else { l.swipeUp() }; tries += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// Update what's covered sits in the units' header, above the units card, which a list doesn't build once the page is scrolled
    /// down to R1 (train 2 run 3): drag the page a little at a time until it can be tapped
    func reachUpdate() -> Bool {
        let b = el("units-update-open")
        var n = 0
        // the Study page's own list: the one holding the units card (train 3 run 1: index 1 became Practice sheets' list)
        var page = app.collectionViews.element(boundBy: 1)
        let probe = el("study-theme-R1")
        if probe.exists {
            let p = CGPoint(x: probe.frame.midX, y: probe.frame.midY)
            if let i = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(p) }) { page = app.collectionViews.element(boundBy: i) }
        }
        while !(b.exists && b.isHittable) && n < 12 {
            let down = !b.exists || b.frame.midY < page.frame.midY
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.35 : 0.65))
            from.press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.65 : 0.35)))
            sleep(1)
            n += 1
        }
        return b.exists && b.isHittable
    }

    /// A row of the Update what's covered sheet: its list only builds the rows near the screen, and R1 is below the S themes
    /// (train 2 run 4): swipe the sheet's own list until the row can be tapped
    func reachSheetRow(_ id: String) -> Bool {
        let row = el(id)
        let save = el("units-update-save")
        _ = save.waitForExistence(timeout: 8)
        var n = 0
        while !(row.exists && row.isHittable) && n < 10 {
            // the sheet's own list: the one just under its Save button (train 3 run 3: a built row below the sheet's edge
            // pointed at the Study page's list behind the sheet, so the swipes moved the page and never the sheet)
            var list = app.collectionViews.allElementsBoundByIndex.last ?? app.collectionViews.firstMatch
            if save.exists {
                let p = CGPoint(x: save.frame.midX - 40, y: save.frame.maxY + 60)
                if let i = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(p) }) { list = app.collectionViews.element(boundBy: i) }
            }
            if row.exists && row.frame.midY < list.frame.midY { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
            sleep(1)
            n += 1
        }
        return row.exists && row.isHittable
    }

    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap() }
        sleep(1)
    }

    /// Update what's covered: every unit at once from Units covered; Save writes the one changed, and it shows when opened again
    func testUpdateWhatsCovered() {
        app.launchArguments = ["-NexusStudyUploadDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        XCTAssertTrue(reachUpdate(), "no Update what's covered")
        el("units-update-open").tap()
        let sheetRow = el("units-update-R1.2-done")
        if !reachSheetRow("units-update-R1.2-done") {
            // what shows instead (train 2 run 2: no sheet, no shot)
            shot("pad-units-update-missing")
            print("UISTEP save exists: \(el("units-update-save").exists) cancel: \(el("units-update-cancel").exists)")
        }
        XCTAssertTrue(sheetRow.exists, "the sheet has no R1.2 row")
        XCTAssertTrue(el("units-update-claude").exists, "the sheet has no Ask Claude from my notes")
        // whatever R1.2 is, set it to another status
        let to = el("units-update-R1.2-done").isSelected ? "partial" : "done"
        el("units-update-R1.2-\(to)").tap()
        sleep(1)
        shot("pad-units-update")
        el("units-update-save").tap()
        sleep(2)
        XCTAssertTrue(reachUpdate(), "no Update what's covered after Save")
        el("units-update-open").tap()
        XCTAssertTrue(reachSheetRow("units-update-R1.2-\(to)"), "the sheet didn't open again")
        XCTAssertTrue(el("units-update-R1.2-\(to)").isSelected, "R1.2 wasn't saved as \(to)")
        el("units-update-cancel").tap()
    }

    func testStudyOnTheIPad() {
        app.launchArguments = ["-NexusStudyUploadDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        shot("pad-study-home")

        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        sleep(2)
        shot("pad-study-page")

        // the sheets beside: search narrows them
        let search = el("study-sheets-search")
        if search.waitForExistence(timeout: 5) {
            search.tap(); search.typeText("hess"); sleep(1)
            shot("pad-study-sheets-search")
            tap("study-sheets-clear", "Find has no Clear")
            sleep(1)
        }
        // the one table's views and columns (DataTable)
        let noms = app.buttons["table-view-noms"].firstMatch
        XCTAssertTrue(noms.waitForExistence(timeout: 5), "the sheets have no views")
        noms.tap(); sleep(1)
        XCTAssertTrue(noms.isSelected, "No markscheme wasn't picked")
        shot("pad-study-sheets-no-markscheme")
        app.buttons["table-view-unit"].firstMatch.tap()
        app.tableLook("Table")
        XCTAssertTrue(el("table-head-marks").waitForExistence(timeout: 8), "the table look has no Marks column")
        shot("pad-study-sheets-table")
        app.tableLook("List")
        sleep(1)

        tap("study-theme-R1", "no R1 theme row", in: app.collectionViews.firstMatch)
        sleep(1)
        shot("pad-study-units")
        tap("study-unit-R1.2", "no R1.2 unit row")
        sleep(1)
        shot("pad-study-unit")
        back(); back()

        tap("study-practice-acids", "no Practice classifying row", in: app.collectionViews.firstMatch)
        XCTAssertTrue(el("practice-start").waitForExistence(timeout: 8), "Practice has no Start")
        sleep(1)
        shot("pad-study-practice-setup")
        el("practice-start").tap()
        XCTAssertTrue(el("practice-option-1").waitForExistence(timeout: 5), "no options")
        el("practice-option-1").tap()
        XCTAssertTrue(el("practice-next").waitForExistence(timeout: 5), "no Next after answering")
        sleep(1)
        shot("pad-study-practice-answer")
        back()

        for (tool, name) in [("vsepr", "pad-study-vsepr"), ("enthalpies", "pad-study-enthalpies"), ("molecules", "pad-study-molecules"), ("acidbase", "pad-study-acidbase")] {
            // the Study page's own list, not the sidebar (collectionViews.firstMatch; train 3 runs 4 and 6 "no vsepr row")
            let mid = CGPoint(x: app.frame.width * 0.4, y: app.frame.height * 0.5)
            let page = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(mid) }).map { app.collectionViews.element(boundBy: $0) }
            tap("study-tool-" + tool, "no \(tool) row", in: page ?? app.collectionViews.firstMatch)
            // the tool is a web page: wait for its words, not a fixed time (the first page of a run loads slowest)
            XCTAssertTrue(app.webViews.firstMatch.staticTexts.firstMatch.waitForExistence(timeout: 30), "the \(tool) page stayed blank")
            sleep(2)
            shot(name)
            back()
        }

        // Cells (Dec 12 2026, the laptop's board Cells card): its page, with the calculator and maths cells that run here
        do {
            let mid = CGPoint(x: app.frame.width * 0.4, y: app.frame.height * 0.5)
            let page = app.collectionViews.allElementsBoundByIndex.lastIndex(where: { $0.frame.contains(mid) }).map { app.collectionViews.element(boundBy: $0) }
            tap("study-tool-cells", "no Cells row", in: page ?? app.collectionViews.firstMatch)
            XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30), "the Cells page didn't open")
            sleep(4)
            shot("pad-study-cells")
            back()
        }

        tap("study-upload", "no Upload a sheet button")
        let sort = el("upload-sort")
        XCTAssertTrue(sort.waitForExistence(timeout: 10), "the upload doesn't ask what the file is")
        sleep(1)
        shot("pad-study-upload-describe")
        sort.tap()
        // the form's top (Claude's summary): File it is at the bottom of a list that only makes the rows on screen
        XCTAssertTrue(el("upload-summary").waitForExistence(timeout: 30), "the upload's form didn't come up")
        sleep(1)
        shot("pad-study-upload-form")
        let file = el("upload-file")
        var n = 0
        while !(file.exists && file.isHittable) && n < 8 { app.swipeUp(); n += 1 }
        XCTAssertTrue(file.exists, "no File it")
        file.tap()
        XCTAssertTrue(el("upload-undo").waitForExistence(timeout: 10), "no Undo after filing")
        sleep(1)
        shot("pad-study-upload-filed")
        app.buttons["Done"].firstMatch.tap()
        sleep(2)
        shot("pad-study-page-after")
    }
}
