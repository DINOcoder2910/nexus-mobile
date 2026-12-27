// covers: Sources/Writing/LatexView.swift, Sources/Writing/GrapherSheetPage.swift, Sources/Common/WebPageHost.swift, Sources/Shell/IAPage.swift, NC/LatexPage.swift
import XCTest
import UIKit

/// The LaTeX editor (Dec 24 2026) on the Maths IA's draft (-NexusTestIAs): it opens from the IA's page, a word typed in it is there
/// when it is opened again, and the PDF the G14 made (made up in TestHooks+Latex) shows. It skips itself while the built core or the
/// app has no editor. Screenshots "pad-latex-…" (iPad) and "phone-latex-…" (iPhone).
class LatexTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusTestIAs"] + (name.contains("Report") ? ["-NexusTestNoG14"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-latex-" : "pad-latex-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    var web: XCUIElement { app.webViews["latex-web"].firstMatch }

    /// The box the draft is written in, the largest one on the page (a find box is smaller).
    var draft: XCUIElement { web.textViews.firstMatch }

    func holds(_ words: String) -> XCUIElement {
        let has = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
        let line = web.staticTexts.matching(has).firstMatch
        return line.waitForExistence(timeout: 15) ? line : web.textViews.matching(has).firstMatch
    }

    /// Both in one line of the draft: the word typed can stand anywhere in it ("A Zebracone.", "A cone.Zebra").
    func together(_ word: String, _ words: String) -> Bool {
        let letters = holds(word).label.replacingOccurrences(of: word, with: "")
        return letters.contains(words) && !letters.contains("The cone")
    }

    /// From the Maths IA's page.
    func openDraft() throws {
        let row = app.buttons["ia-latex"].firstMatch
        if phone { for _ in 0..<4 where !row.exists { app.swipeUp() } }
        try XCTSkipUnless(row.waitForExistence(timeout: 10), "the built core can't read a LaTeX IA yet")
        // the way to Overleaf is a button of its own only once the draft opens here
        try XCTSkipUnless(app.buttons["ia-overleaf"].firstMatch.waitForExistence(timeout: 5), "the built core has no LaTeX editor yet (latexPack): rebuild it from a nexus main with it")
        // (back from the editor XCTest can give the row no hit point, {-1, -1}, with it on screen and nothing over it: touch its place,
        // and the editor opening below is still the check that the tap did something)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try XCTSkipIf(el("latex-failed").waitForExistence(timeout: 2), "this build carries no latex.html yet: sh tools/latex/copy.sh ../nexus")
        XCTAssertTrue(web.waitForExistence(timeout: 10), "the LaTeX editor didn't open")
        // (a page opened again can be drawn with nothing of it told to XCTest, only its scroll bars: a touch below the words asks it)
        if !draft.waitForExistence(timeout: 20) {
            print("UITEST the LaTeX page told nothing of itself: touching it")
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        }
        XCTAssertTrue(draft.waitForExistence(timeout: 30), "the draft isn't on the page")
    }

    func testWriteAndSeeThePdf() throws {
        app.openGoAnywhere()
        let field = app.textFields["go-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Go anywhere didn't open")
        field.tap()
        field.typeText("ias")
        let place = app.buttons["go-p-ias"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 8), "Go anywhere doesn't list IAs")
        place.tap()
        let maths = app.buttons["ias-card-maths-ia"].firstMatch
        XCTAssertTrue(maths.waitForExistence(timeout: 10), "the IAs page has no Maths IA")
        maths.tap()
        XCTAssertTrue(el("ia-question").waitForExistence(timeout: 10), "the Maths IA's page didn't open")

        try openDraft()
        let line = holds("A cone.")
        XCTAssertTrue(line.exists, "the draft's words aren't on the page")
        sleep(1)
        shot("open")

        let tapped = line.frame
        line.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "a tap in the draft brought no keyboard")
        app.typeText("Zebra")
        // (on a busy Mac the keyboard comes before the page has the cursor, and the words are lost: tap and type again)
        for _ in 0..<2 where !holds("Zebra").exists {
            holds("A cone.").tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
            app.typeText("Zebra")
        }
        XCTAssertTrue(holds("Zebra").exists, "the word typed isn't in the draft")
        shot("typing")
        // under the finger, not at the top of the text (before the heading), where the first tap once left it
        XCTAssertTrue(together("Zebra", "cone."), "the first tap didn't put the cursor where it was: \(holds("Zebra").label), tapped at \(tapped)")
        // and a tap while the keyboard is up
        let next = holds("It leaks.")
        next.tap()
        app.typeText("Yak")
        XCTAssertTrue(holds("Yak").exists, "the second word typed isn't in the draft")
        XCTAssertTrue(together("Yak", "leak"), "the second tap didn't put the cursor where it was: \(holds("Yak").label)")
        shot("typing-again")

        // maths by eye (Dec 28 2026): a tap on the equation opens it as it looks, the keyboard types in it, and its source follows
        let equation = web.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Equation V = x'")).firstMatch
        XCTAssertTrue(equation.waitForExistence(timeout: 10), "the equation isn't on the page")
        equation.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "a tap on the equation brought no keyboard")
        sleep(1)
        app.typeText("y")
        shot("maths")
        // (an iPhone hides the source under it at first)
        let code = web.buttons["Show the code under it"].firstMatch
        if code.exists { code.tap() }
        XCTAssertTrue(holds("xy").exists || holds("yx").exists, "the letter typed in the equation isn't in its source")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        shot("maths-source")
        XCTAssertFalse(web.staticTexts.matching(NSPredicate(format: "label CONTAINS 'xy'")).firstMatch.exists, "Backspace in the equation did nothing")

        // straight back: the last word is saved on the way out
        app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label IN {'Back', 'Maths IA'}")).firstMatch.tap()
        XCTAssertTrue(web.waitForNonExistence(timeout: 10), "Back didn't leave the editor")
        try openDraft()
        XCTAssertTrue(holds("Zebra").exists, "the word typed is gone after opening the draft again")

        // the PDF beside the draft, or behind its button where there is no room for both
        let made = web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'volume of a cone'")).firstMatch
        if !made.waitForExistence(timeout: 15) {
            let pdf = web.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'PDF'")).firstMatch
            XCTAssertTrue(pdf.waitForExistence(timeout: 5), "nothing leads to the PDF")
            pdf.tap()
        }
        XCTAssertTrue(made.waitForExistence(timeout: 30), "the PDF from the G14 doesn't show")
        sleep(1)
        shot("pdf")

        // Claude beside the draft (over it on an iPhone): what it does here, then an answer the G14 made up
        let claude = web.buttons["Claude"].firstMatch
        XCTAssertTrue(claude.waitForExistence(timeout: 5), "no Claude button on the bar")
        claude.tap()
        let start = web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Make tables match'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Claude didn't open with its list")
        shot("claude")
        start.tap()
        XCTAssertTrue(holds("Nothing to change here").exists, "Claude's answer doesn't show")
        shot("claude-answer")
    }

    /// Anything on the page that says it.
    func says(_ words: String, _ how: String = "CONTAINS") -> XCUIElement {
        web.descendants(matching: .any).matching(NSPredicate(format: "label \(how) %@", words)).firstMatch
    }

    /// Hold a letter, the symbols, the algebra check, Listen and From Nexus, on a made-up report with no G14 to ask
    /// (TestHooks.latexReport, -NexusTestNoG14): one launch for all of them.
    func testReportsTools() throws {
        let opened = app.goStraight(to: "nexus://file/reports/roof-garden/latex/main.tex", until: web)
        try XCTSkipIf(el("latex-failed").exists, "this build carries no latex.html yet: sh tools/latex/copy.sh ../nexus")
        XCTAssertTrue(opened, "the report didn't open in the LaTeX editor")
        XCTAssertTrue(holds("The roof has to drain").exists, "the report's words aren't on the page")
        sleep(1)

        // Q stands in the middle of the line of maths
        let maths = says("Equation 0", "BEGINSWITH")
        XCTAssertTrue(maths.waitForExistence(timeout: 10), "the line of maths isn't on the page")
        let uses = says("Show all uses")
        for dx in [0.5, 0.49, 0.51] where !uses.exists {
            maths.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.5)).press(forDuration: 1)
            _ = uses.waitForExistence(timeout: 4)
        }
        shot("letter-held")
        XCTAssertTrue(uses.exists, "holding a letter brought no card")
        XCTAssertTrue(says("Rename", "==").exists, "the letter's card has no Rename")
        uses.tap()
        XCTAssertTrue(web.buttons["All symbols"].firstMatch.waitForExistence(timeout: 10), "Show all uses didn't open the letter in Symbols")
        shot("symbol-uses")
        web.buttons["All symbols"].firstMatch.tap()
        XCTAssertTrue(says("rainfall").waitForExistence(timeout: 5), "the list of symbols doesn't say what r is")
        shot("symbols")
        web.buttons["Close"].firstMatch.tap()

        // the check needs no G14: what it found is in the comments, or in Claude's panel
        web.buttons["Claude"].firstMatch.tap()
        let check = says("Check the algebra")
        XCTAssertTrue(check.waitForExistence(timeout: 10), "Claude's list has no Check the algebra")
        check.tap()
        let found = web.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'equal to the one before' OR label CONTAINS 'to look at'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15), "the check doesn't say which line is wrong")
        shot("algebra")
        web.buttons["Close"].firstMatch.tap()

        web.buttons["More"].firstMatch.tap()
        let listen = says("Listen", "BEGINSWITH")
        XCTAssertTrue(listen.waitForExistence(timeout: 5), "the page's menu has no Listen")
        listen.tap()
        XCTAssertTrue(web.buttons["Pause"].firstMatch.waitForExistence(timeout: 10), "Listen brought no player that reads")
        shot("listen")
        web.buttons["Stop and close"].firstMatch.tap()
        XCTAssertTrue(web.buttons["Stop and close"].firstMatch.waitForNonExistence(timeout: 5), "the player didn't close")

        // behind + where the bar is narrow
        let plus = web.buttons["Insert"].firstMatch
        if plus.exists { plus.tap() }
        let nexus = says("From Nexus", "BEGINSWITH")
        XCTAssertTrue(nexus.waitForExistence(timeout: 5), "nothing puts in a graph from Nexus")
        nexus.tap()
        XCTAssertTrue(says("Outflow by rainfall").waitForExistence(timeout: 10), "the graph from the Grapher isn't in the list")
        sleep(1)
        shot("from-nexus")
    }
}

final class LatexPhoneTests: LatexTests {
    override class var forPhone: Bool { true }
}
