// covers: Sources/Study/{EconPaper1,EconExampleRow,StudyPage,StudyLibrary}.swift, Sources/Shell/{GradesView,SubjectPage}.swift, Sources/Claude/ClaudeDemo.swift, Sources/Common/TestHooks.swift, Resources/Tools/econ/**, NC/SharedBackend.swift, @rustcore
import XCTest

/// Economics' Paper 1 prep and a class's Schoology grades on the iPad (Dec 3 2026), as the laptop's Study › Economics and its
/// subject Grades tab: the page, an answer written with a diagram drawn on the pad and marked (Claude's canned marking under
/// -NexusClaudeDemo, through the shared backend), a diagram drawn from memory against the model, the evaluation drill, then
/// the grades with an item opened. `-NexusTestEcon` gives Economics HL set up and graded (TestHooks.economics). Light and dark.
/// The screenshots ("pad-econ-…", "pad-grades-…") are printed in the ui-check log. Skips itself on the iPhone; EconPhoneTests is
/// its twin.
final class EconTests: XCTestCase {
    var app = XCUIApplication()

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

    /// Taps a row of a list by its identifier, scrolling the list until it can be tapped.
    func tap(_ id: String, _ why: String, in list: XCUIElement? = nil) {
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
        e.tap()
    }

    /// Taps a control on a page that is a scroll view, scrolling down until it can be tapped.
    func press(_ id: String, _ why: String) {
        reveal(el(id), why)
        el(id).tap()
    }

    /// Scrolls the page until the element is on screen, clear of the foot (a drag also puts the keyboard away).
    func reveal(_ e: XCUIElement, _ why: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), why)
        if app.keyboards.count > 0 { scrollPage(); sleep(1) }
        var swipes = 0
        while !(e.isHittable && e.frame.maxY < app.frame.height * 0.9) && swipes < 8 { scrollPage(); sleep(1); swipes += 1 }
    }

    /// Scrolls the page up by a drag. The page is the scroll view named "econ-page" (the first scroll view can be a pad or a
    /// text box). The drag starts in the middle of the part of the page that is on the screen (the iPad runs apps in windows,
    /// and a drag at a window's edge moves or resizes it), above the keyboard, and not on a pad (a finger there draws).
    func scrollPage() {
        let named = app.scrollViews["econ-page"].firstMatch
        if !named.exists { print("UIDEBUG no econ-page scroll view:\n\(app.debugDescription)") }
        let page = named.exists ? named : app.scrollViews.firstMatch
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var area = page.frame.intersection(board.frame).insetBy(dx: 30, dy: 12)
        if app.keyboards.count > 0 {
            let k = app.keyboards.firstMatch.frame
            if k.minY > area.minY { area.size.height = min(area.height, k.minY - area.minY - 16) }
        }
        let pads = app.descendants(matching: .any).matching(identifier: "econ-pad").allElementsBoundByIndex.map { $0.frame.insetBy(dx: -6, dy: -6) }
        let x = area.midX
        var y = area.minY + area.height * 0.85
        while y > area.minY + 30 && pads.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) { y -= 16 }
        let zero = board.coordinate(withNormalizedOffset: .zero)
        zero.withOffset(CGVector(dx: x, dy: y))
            .press(forDuration: 0.05, thenDragTo: zero.withOffset(CGVector(dx: x, dy: max(area.minY + 4, y - area.height * 0.45))))
    }

    /// A stroke across the middle of a pad.
    func draw(on pad: XCUIElement) {
        let from = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8))
        let to = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.2))
        from.press(forDuration: 0.1, thenDragTo: to)
        let a = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
        let b = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.8))
        a.press(forDuration: 0.1, thenDragTo: b)
    }

    /// Economics' list (on the iPad the sidebar is a list too).
    func econList() -> XCUIElement {
        let named = app.collectionViews["econ-home"].firstMatch
        return named.exists ? named : app.collectionViews.element(boundBy: max(0, app.collectionViews.count - 1))
    }

    /// Back on Economics: its title, then its list scrolled to the top, where the tabs are (a list drops rows that are off screen
    /// from the tree, so the lede and the tabs vanish once a question further down was tapped).
    func backOnEconomics() {
        XCTAssertTrue(app.navigationBars["Economics"].firstMatch.waitForExistence(timeout: 10), "not back on Economics")
        let tab = app.buttons["Diagrams"].firstMatch
        var n = 0
        while !(tab.exists && tab.isHittable) && n < 8 { econList().swipeDown(); sleep(1); n += 1 }
        XCTAssertTrue(tab.exists && tab.isHittable, "Economics' tabs aren't on screen")
    }

    func testEconAndGradesLight() { run(dark: false) }
    func testEconAndGradesDark() { run(dark: true) }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestEcon", "-NexusClaudeDemo", "-NexusTestSlowToast"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-economics-hl", "no Study page row for Economics HL", in: app.collectionViews.element(boundBy: 1))
        tap("study-econ", "no Paper 1 on Economics' Study page", in: app.collectionViews.firstMatch)

        // the page: Paper 1's questions by unit
        XCTAssertTrue(el("econ-lede").waitForExistence(timeout: 15), "Economics didn't open")
        sleep(2)
        shot("pad-econ-home-\(mode)")

        // an answer to the business cycle question, a diagram drawn for (a), marked
        tap("econ-q-q-3-1-b", "no business cycle question")
        press("econ-start", "no Start the clock")
        XCTAssertTrue(el("econ-clock").waitForExistence(timeout: 5), "the clock didn't start")
        press("econ-a", "no box for (a)")
        app.typeText("The business cycle shows real GDP rising and falling around its long-term trend. In an expansion output grows and unemployment falls; at the peak the economy is above potential and inflation rises. ")
        let pads = app.descendants(matching: .any).matching(identifier: "econ-pad")
        XCTAssertTrue(pads.firstMatch.waitForExistence(timeout: 5), "no pad to draw on")
        reveal(pads.element(boundBy: 0), "the pad for (a) isn't on screen")
        draw(on: pads.element(boundBy: 0))
        press("econ-b", "no box for (b)")
        app.typeText("GDP figures miss inequality, the informal economy and the environment, so comparing countries needs care. ")
        sleep(1)
        shot("pad-econ-write-\(mode)")
        press("econ-mark", "no Mark it")
        XCTAssertTrue(el("econ-grade").waitForExistence(timeout: 30), "the answer wasn't marked")
        sleep(1)
        shot("pad-econ-marked-\(mode)")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Economics"].firstMatch.waitForExistence(timeout: 10), "not back on Economics")
        sleep(2) // the list reloads on coming back; a query during that can time out
        let essay = el("econ-essay")
        var downs = 0
        while !essay.exists && downs < 10 { econList().swipeUp(); sleep(1); downs += 1 }
        XCTAssertTrue(essay.exists, "the marked piece isn't listed")
        backOnEconomics()

        // a diagram from memory: drawn, then the model and its checklist
        app.buttons["Diagrams"].firstMatch.tap()
        sleep(1)
        shot("pad-econ-diagrams-\(mode)")
        tap("econ-diagram-ad-as", "no AD/AS diagram")
        XCTAssertTrue(pads.firstMatch.waitForExistence(timeout: 10), "no pad on the diagram")
        reveal(pads.firstMatch, "the diagram's pad isn't on screen")
        draw(on: pads.firstMatch)
        press("econ-show-model", "no Show the model")
        XCTAssertTrue(el("econ-model").waitForExistence(timeout: 5), "the model isn't shown")
        press("econ-check-0", "no first checklist line")
        sleep(1)
        shot("pad-econ-diagram-\(mode)")
        press("econ-diagram-save", "no Save")
        XCTAssertTrue(el("econ-diagram-saved").waitForExistence(timeout: 10), "the try wasn't saved")
        app.navigationBars.buttons.firstMatch.tap()

        // Find examples: Claude (the canned demo here) finds one on the web, Keep adds it to the bank
        backOnEconomics()
        app.buttons["Examples"].firstMatch.tap()
        sleep(1)
        press("econ-find", "no Find examples")
        XCTAssertTrue(el("econ-found").waitForExistence(timeout: 30), "Claude's example didn't show")
        press("econ-find-keep", "no Keep")
        // an example's title is the label of the button that opens it (Dec 10 2026), so it is found among the buttons
        // the bank is a lazy list under the found card: its rows below the screen aren't in the tree until scrolled to
        let kept = app.buttons.matching(NSPredicate(format: "label CONTAINS 'RBI holds the repo rate'")).firstMatch
        var down = 0
        let home = econList()
        while !kept.waitForExistence(timeout: 2) && down < 8 && home.exists { home.swipeUp(velocity: .slow); sleep(1); down += 1 }
        XCTAssertTrue(kept.waitForExistence(timeout: 10), "the kept example isn't in the bank")
        shot("pad-econ-find-examples-\(mode)")
        // tapped, it opens to its explanation as bullet points with where it sits in the IB course
        var more = 0
        while !(kept.isHittable && kept.frame.maxY < app.frame.height * 0.9) && more < 3 && home.exists { home.swipeUp(velocity: .slow); sleep(1); more += 1 }
        kept.tap()
        XCTAssertTrue(el("econ-example-full").waitForExistence(timeout: 5), "the example didn't open to its explanation")
        sleep(1)
        shot("pad-econ-example-open-\(mode)")
        kept.tap()
        // a core example whose video is in the clips folder has Watch the video, which plays it in Learn's player
        let watch = el("econ-example-watch")
        var back = 0 // the core examples sit above the bank's Extras the test scrolled down to
        while !watch.exists && back < 10 { home.swipeDown(); sleep(1); back += 1 }
        // the Economics page is a List, with no scroll view for reveal()'s drag (train 12 run 10 stopped there): nudge the list
        // itself by a short drag, the way that brings the row to the middle
        XCTAssertTrue(watch.waitForExistence(timeout: 10), "no Watch the video on the oil shock example")
        var nudge = 0
        while !(watch.isHittable && watch.frame.minY > 140 && watch.frame.maxY < app.frame.height * 0.9) && nudge < 5 && home.exists {
            let mid = home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let dy: CGFloat = watch.frame.minY <= 140 ? 220 : -220
            mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 0, dy: dy)))
            sleep(1); nudge += 1
        }
        shot("pad-econ-example-watch-\(mode)")

        // the evaluation drill, marked out of 4 (back up to the tabs first: the bank scrolled them away)
        let evaluation = app.buttons["Evaluation"].firstMatch
        var up = 0
        while !(evaluation.exists && evaluation.isHittable) && up < 10 { home.swipeDown(); sleep(1); up += 1 }
        evaluation.tap()
        sleep(1)
        shot("pad-econ-evaluation-\(mode)")
        let topic = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'econ-topic-'")).firstMatch
        var swipes = 0 // the drill's topics sit below the angles, off screen, so not yet in the tree
        while !(topic.exists && topic.isHittable) && swipes < 8 { econList().swipeUp(velocity: .slow); sleep(1); swipes += 1 }
        XCTAssertTrue(topic.exists, "no evaluation topic")
        topic.tap()
        press("econ-drill-text", "no box for the drill")
        app.typeText("In the short run higher rates cut demand, but in the long run the effect depends on how far firms and households borrow, as India found in 2022. ")
        press("econ-drill-check", "no Check my evaluation")
        XCTAssertTrue(el("econ-drill-score").waitForExistence(timeout: 30), "the drill wasn't marked")
        sleep(1)
        shot("pad-econ-drill-\(mode)")

        // the grades: Economics HL's page (its name in the sidebar), then its Grades
        let row = app.staticTexts["Economics HL"].firstMatch
        swipes = 0
        // clear of the sidebar's foot, where its toolbar (Files, Settings…) sits over the list and takes the tap
        while !(row.exists && row.isHittable && row.frame.maxY < app.frame.height * 0.75) && swipes < 10 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); sleep(1); swipes += 1 }
        XCTAssertTrue(row.exists, "no Economics HL in the sidebar")
        row.tap()
        let grades = app.buttons["Grades"].firstMatch
        XCTAssertTrue(grades.waitForExistence(timeout: 15), "no Grades on Economics HL's page")
        grades.tap()
        XCTAssertTrue(el("grades-period-card").waitForExistence(timeout: 15), "the grades didn't open")
        sleep(2)
        shot("pad-grades-\(mode)")
        el("grades-item").tap()
        XCTAssertTrue(el("grades-teacher").waitForExistence(timeout: 5), "the item didn't open to the teacher's comment")
        sleep(1)
        shot("pad-grades-open-\(mode)")

        // if Schoology has it wrong: fix the score (shown in its place, "your fix"), Undo on the bar; then hide it and show it again
        let list = app.collectionViews["grades"].exists ? app.collectionViews["grades"].firstMatch : app.collectionViews.firstMatch
        tap("gr-fix", "no box for the real score", in: list)
        el("gr-fix").typeText("7")
        // train 3 run 5: the 7 was typed before the box had the keyboard and Save saved nothing: type it again if it isn't there
        if !(((el("gr-fix").value as? String) ?? "").contains("7")) { sleep(1); el("gr-fix").tap(); el("gr-fix").typeText("7") }
        tap("gr-fix-save", "no Save for the real score", in: list)
        // train 3 run 7: the first tap on Save only ended the typing (the 7 stayed in the box, unsaved): tap it again
        var saves = 1
        while !el("gr-fixed").waitForExistence(timeout: 4) && el("gr-fix-save").exists && saves < 3 { el("gr-fix-save").tap(); saves += 1 }
        XCTAssertTrue(el("gr-fixed").waitForExistence(timeout: 10), "the fixed score isn't marked as his")
        XCTAssertTrue(app.staticTexts["7 / 7"].firstMatch.exists, "the fixed score isn't shown in Schoology's place")
        sleep(1)
        shot("pad-grades-fixed-\(mode)")
        // the score's keyboard can still be up, over the bar (train 3 run 4: "Failed to scroll to visible" on Undo)
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        // a tap at its middle: XCUITest can't "scroll to visible" a keyboard key (train 3 run 6, kAXErrorCannotComplete)
        if hide.exists { hide.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1) }
        // the bar's Undo, in the app's own window: the keyboard's window has an Undo key too (train 8 run 3: firstMatch was that
        // key, y 930 below an 834-high screen, after the bar had gone)
        let undo = app.windows.element(boundBy: 0).buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo after fixing a score")
        // train 4 run 14: the bar read y 930 on an 834-high screen (still riding above a keyboard going away): wait for it to land
        var settle = 0
        // train 12 runs 9-12: Hide keyboard taps left the keyboard up and the bar below the screen for 30 s: the score box still
        // has the focus, so press its Done (return): an empty box saves nothing and the keyboard goes
        if app.keyboards.count > 0 { app.typeText("\n"); sleep(1) }
        while !(undo.frame.maxY <= app.frame.maxY && undo.isHittable) && settle < 6 {
            let hideKeys = app.keyboards.buttons["Hide keyboard"].firstMatch
            if app.keyboards.count > 0 && settle % 2 == 1 { app.typeText("\n") } else if hideKeys.exists { hideKeys.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            sleep(1); settle += 1
        }
        // train 5 run 1: still y 930 after 6 s on a slow simulator: tap where it sits when it's on screen, else wait once more
        if !undo.isHittable { sleep(4) }
        // train 8 run 1: the bar's foot (y 1015) ran past app.frame, so this fell to undo.tap(), which can't scroll a bar into view:
        // tap near its top whenever its top is on screen
        // train 12 runs 8 and 9: the frame read before the tap was stale (the bar still moving), so the tap missed: read it fresh
        // and tap again while the bar is still there and the fix still on
        let bottom = max(app.frame.maxY, app.windows.firstMatch.frame.maxY)
        var presses = 0
        repeat {
            let uf = undo.frame
            if uf.minY >= 0 && uf.minY < bottom - 12 { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: uf.midX, dy: uf.minY + min(18, uf.height / 2))).tap() } else if undo.isHittable { undo.tap() } else { sleep(2) }
            presses += 1
        } while !el("gr-fixed").waitForNonExistence(timeout: 4) && undo.exists && presses < 3
        // Undo puts the grades file back and the page reads it again: on a busy CI Mac that read took over 10 s (train 11 run 3 for
        // Hide; train 12 runs 9 and 11 for the fix, the bar gone and the fix still showing 14 s on)
        XCTAssertTrue(el("gr-fixed").waitForNonExistence(timeout: 30), "Undo left the fix on")
        tap("gr-hide", "no Hide it", in: list)
        XCTAssertTrue(el("gr-hidden").waitForExistence(timeout: 10), "no word of a hidden item")
        // the list redraws a moment after the note (train 4 run 11; train 11 run 2: over 10 s on a Mac running 3 classes at once): wait for the row to go
        XCTAssertTrue(app.staticTexts["Unit 3 test (macro)"].firstMatch.waitForNonExistence(timeout: 25), "the hidden item is still listed")
        shot("pad-grades-hidden-\(mode)")
        tap("gr-hidden", "no Show for the hidden ones", in: list)
        tap("gr-show", "no Show it again", in: list)
        XCTAssertTrue(el("gr-hidden").waitForNonExistence(timeout: 10), "Show it again left it hidden")
    }
}
