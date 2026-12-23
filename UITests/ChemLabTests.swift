// covers: Sources/Study/{ChemLabView,StudyPage}.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Chemistry's lab on the iPad (Dec 3 2026), as on the laptop: Study › Chemistry lab, one search for a reaction (the Haber process,
/// balanced, through the energetics, Gibbs, equilibrium, kinetics and redox lenses) or a substance (sulfuric acid), and a lens switched
/// off and on again (saved in the subject's study/chem.yaml). The screenshots ("pad-chemlab-…") are printed in the ui-check log. Skips
/// itself on the iPhone.
final class ChemLabTests: XCTestCase {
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

    /// Brings what has this identifier on screen, scrolling the list it is in (Paper1Tests.tap), and taps it if asked.
    func reach(_ id: String, _ why: String, in list: XCUIElement? = nil, tap: Bool = true) {
        let e = el(id)
        _ = e.waitForExistence(timeout: 8)
        let l = list ?? app.collectionViews.firstMatch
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
            sleep(1)
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        if tap { e.tap() }
    }

    /// Drags the lab's list by its right margin, clear of the lenses' sliders (a swipe in the middle moved the temperature slider
    /// instead of the list: PR #109's second run). `towardEnd` moves the content up, to what is further down.
    func drag(_ l: XCUIElement, towardEnd: Bool) {
        let from = l.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: towardEnd ? 0.75 : 0.3))
        let to = l.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: towardEnd ? 0.3 : 0.75))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    /// Scrolls the lab's list until what has this identifier is on screen; `below`: where it is when the list hasn't made it yet.
    func scrollTo(_ id: String, _ why: String, in l: XCUIElement, below: Bool = true) {
        let e = el(id)
        for _ in 0..<16 {
            if e.exists && e.isHittable { break }
            if e.exists { drag(l, towardEnd: e.frame.midY > l.frame.midY) } else { drag(l, towardEnd: below) }
            sleep(1)
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func launch() {
        app.launchArguments = ["-NexusTestPaper1"]
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
    }

    func openLab() {
        reach("sidebar-Study", "no Study row")
        sleep(2)
        reach("study-page-chemistry-hl", "no Study page row for Chemistry HL", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(reachUnits(timeout: 10), "no units on the Study page")
        reach("study-chemlab", "no Chemistry lab under Tools on Chemistry's Study page", in: app.collectionViews.firstMatch)
        XCTAssertTrue(el("lab-search").waitForExistence(timeout: 10), "the lab didn't open")
    }

    func look(_ words: String) {
        let field = el("lab-search")
        field.tap()
        let old = (field.value as? String) ?? ""
        if !old.isEmpty && old != field.placeholderValue { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2)) }
        field.typeText(words)
        el("lab-go").tap()
    }

    func testLabReadsAReactionAndASubstanceThroughLenses() {
        launch()
        openLab()
        // the lab's own list (once the search row scrolls away, a list found by what it contains is lost: PR #109's first run)
        let byId = app.collectionViews["lab-list"]
        let list = byId.waitForExistence(timeout: 5) ? byId : app.collectionViews.element(boundBy: app.collectionViews.count - 1)
        sleep(1)
        shot("pad-chemlab-empty")

        // a named reaction: balanced, with ΔH from the table and ΔG at the slider's temperature
        look("Haber process")
        let eq = el("lab-equation")
        XCTAssertTrue(eq.waitForExistence(timeout: 10), "no equation for the Haber process")
        XCTAssertTrue(eq.label.contains("2NH"), "balanced: \(eq.label)")
        let dh = el("lab-dh")
        XCTAssertTrue(dh.waitForExistence(timeout: 5), "no ΔH")
        XCTAssertTrue(dh.label.contains("91.8"), "ΔH° of the Haber process: \(dh.label)")
        sleep(1)
        shot("pad-chemlab-haber")
        scrollTo("lab-dg", "no ΔG in the Gibbs lens", in: list)
        XCTAssertTrue(el("lab-dg").label.contains(": spontaneous at 298 K"), "ΔG at 298 K: \(el("lab-dg").label)")
        sleep(1)
        shot("pad-chemlab-gibbs")
        scrollTo("lab-kc", "no Kc in the equilibrium lens", in: list)
        scrollTo("lab-ea", "no Eₐ slider in the kinetics lens", in: list)
        sleep(1)
        shot("pad-chemlab-kinetics")

        // a lens off, then on again: the strip keeps it
        scrollTo("lab-lens-kinetics", "no kinetics lens in the strip", in: list, below: false)
        el("lab-lens-kinetics").tap()
        let lens = el("lab-lens-kinetics")
        var off = false
        for _ in 0..<10 where !off { off = (lens.value as? String) == "off"; if !off { sleep(1) } }
        XCTAssertTrue(off, "the kinetics lens didn't switch off")
        sleep(1)
        shot("pad-chemlab-lens-off")
        lens.tap()

        // a substance: its name and the substance lenses
        look("H2SO4")
        let name = el("lab-name")
        XCTAssertTrue(name.waitForExistence(timeout: 10), "no substance for H2SO4")
        XCTAssertTrue(el("lens-acids").waitForExistence(timeout: 5), "no acids and bases lens")
        sleep(1)
        shot("pad-chemlab-substance")
        // the Orbitals lens (Dec 9): ethene's σ and π and its sp² hybrids, Learn's bonding animations a tap away
        look("C2H4")
        XCTAssertTrue(el("lab-name").waitForExistence(timeout: 10), "no substance for C2H4")
        scrollTo("lab-orb-facts", "no Orbitals lens for ethene", in: list, below: true)
        scrollTo("lab-orb-overlay", "no Hybrids, σ and π button", in: list, below: true)
        sleep(1)
        shot("pad-chemlab-orbitals")
        el("lab-orb-overlay").tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), "the bonding lesson didn't open")
        sleep(3)
        shot("pad-chemlab-orbitals-lesson")
    }
}
