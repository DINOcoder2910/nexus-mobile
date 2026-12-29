// covers: Sources/Study/{SheetLabels,SheetLabelView,SheetsBrowser,StudyLibrary}.swift
import XCTest

/// Say what a sheet is (his Dec 11 feedback from the iPad on the Chemistry HL sheets, "lemme be able to clarify what they are and
/// edit if needed"): a sheet's tag button opens its label, a new name, a kind and who it's from are saved through the laptop's
/// backend (bankPaperFacts) and the row shows them. Needs a core with `bankSheetLabels` (nexus branch claude/project-thread-vgvkpg):
/// without it the button isn't there. The screenshots ("sheet-label-…") are the preview. iPad only.
final class SheetLabelPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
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
    func labelled(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch }

    /// Taps what has this identifier, scrolling the list it is in until it can be tapped.
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
        if app.studyTap(id) { return }
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        let l = list ?? app.collectionViews.firstMatch
        var tries = 0
        while !e.exists && tries < 4 { l.swipeDown(); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable) && tries < 8 { l.swipeUp(); tries += 1 }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    var sidebar: XCUIElement { app.collectionViews["Sidebar"].firstMatch }

    func hideKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.exists { hide.tap() }
        sleep(1)
    }

    func testLabelASheet() {
        app.launchArguments = ["-NexusTestNoBankCheck"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        tap("sidebar-Study", "no Study row", in: sidebar)
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        tap("study-sheets", "no way to every sheet")
        let search = app.searchFields["Search sheets"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no sheets beside the Study page")
        search.tap()
        search.typeText("acids\n")
        sleep(1)
        hideKeyboard()

        let tag = el("sheet-label")
        XCTAssertTrue(tag.waitForExistence(timeout: 20), "no tag button on the sheet (does the core answer bankSheetLabels?)")
        shot("sheet-label-row-before")
        tag.tap()
        let name = el("label-title")
        XCTAssertTrue(name.waitForExistence(timeout: 8), "the label didn't open")
        name.tap()
        name.typeText("Rohan Sir acids test\n")
        sleep(1)
        // the From section sits below Units: on a slow or short form it is not built until it is scrolled to (train 13 run 2)
        let someone = el("label-from-new")
        var swipes = 0
        while !(someone.exists && someone.isHittable) && swipes < 5 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            sleep(1); swipes += 1
        }
        XCTAssertTrue(someone.waitForExistence(timeout: 5), "no Someone else… box under From")
        someone.tap()
        someone.typeText("Rohan Sir\n")
        sleep(2)
        XCTAssertTrue(el("label-from-Rohan Sir").waitForExistence(timeout: 8), "who it's from joins the list, ticked")
        let kind = el("label-kind")
        if kind.waitForExistence(timeout: 5) {
            kind.tap()
            sleep(1)
            let past = app.buttons["Past paper (IB)"].firstMatch
            if past.waitForExistence(timeout: 5) { past.tap() }
        }
        sleep(2)
        shot("sheet-label-form")
        tap("label-done", "no Done")
        sleep(2)
        hideKeyboard()
        XCTAssertTrue(labelled("Rohan Sir acids test").waitForExistence(timeout: 10), "the sheet shows its new name")
        shot("sheet-label-row")
    }
}
