// covers: Sources/Study/{BankPractise,BankSetView,PracticeRun,BankTabs,BankStem,BankView,MistakesView}.swift, NC/PracticeSets.swift
import XCTest

/// The question bank's Practise and its practice sets (Dec 22 2026), on the iPad: what to practise and the map of units, a multiple
/// choice set answered to its end, a structured question on its live board, marked against the markscheme. `-NexusTestBankDemo` puts
/// three made-up mock papers in Chemistry HL's bank (UITests/BankDemo). Screenshots: "pad-practise-…", "pad-set-…". Skips on the iPhone.
class PracticeSetTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    var p: String { Self.forPhone ? "phone" : "pad" }

    override func setUpWithError() throws {
        try XCTSkipIf((UIDevice.current.userInterfaceIdiom == .phone) != Self.forPhone, "the other device's")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// On the page's scroll view until it can be pressed.
    func tap(_ id: String, _ why: String) {
        if app.studyTap(id) { return }
        let e = el(id)
        _ = e.waitForExistence(timeout: 10)
        for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeDown(velocity: .slow); sleep(1) }
        XCTAssertTrue(e.exists && e.isHittable, why)
        e.tap()
    }

    /// The bank opened from Chemistry HL's Study page, on Practise.
    func openBank() {
        app.launchArguments = ["-NexusTestBankDemo", "-NexusTestNavTrace"]
        app.launchEnvironment["NEXUS_TEST_FILES"] = Bundle(for: PracticeSetTests.self).resourceURL?.appendingPathComponent("BankDemo").path ?? ""
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 20) {
            sample.tap()
            if sample.waitForExistence(timeout: 3) { sample.tap() }
        }
        if Self.forPhone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
            go.tap()
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        // the shelf's own row, or the one lower down the page
        XCTAssertTrue(el("shelf-learn").waitForExistence(timeout: 20), "the Study page didn't open")
        tap(el("study-shelf-bank").waitForExistence(timeout: 5) ? "study-shelf-bank" : "study-bank", "no Question bank on the Study page")
        XCTAssertTrue(el("bank-lede").waitForExistence(timeout: 20), "the question bank didn't open")
        XCTAssertTrue(el("practise-start").waitForExistence(timeout: 20), "Practise isn't what the bank opens on")
        sleep(1)
    }

    func testPractiseAndALetterSet() {
        openBank()
        shot("\(p)-practise")
        // what fits is counted as he picks (from 10: what was picked last stays, also from another test)
        tap("practise-n-10", "no 10 under How many")
        let fit = el("practise-fit").label
        tap("practise-n-5", "no 5 under How many")
        XCTAssertTrue(el("practise-n-5").isSelected, "5 isn't picked")
        XCTAssertNotEqual(el("practise-fit").label, fit, "the minutes didn't change with fewer questions")
        app.swipeUp(velocity: .slow)
        sleep(1)
        shot("\(p)-practise-map")
        app.swipeDown(velocity: .fast)

        // Multiple choice: a letter, checked against the markscheme on its own
        tap("practise-quick-mcq", "no Multiple choice to start at once")
        XCTAssertTrue(el("set-choices").waitForExistence(timeout: 30), "the set didn't open on a question with letters")
        sleep(3)
        shot("\(p)-set-mcq")
        // the iPhone's floating + lay on the letters and the green button (Dec 22 2026)
        XCTAssertTrue(el("phone-add").waitForNonExistence(timeout: 5), "the floating + is over the set's own buttons")
        // (a button in the iPad's bar says it is enabled while it is grey, so there it is pressed: nothing is checked)
        if Self.forPhone { XCTAssertFalse(el("set-check").isEnabled, "Check it is ready before a letter is picked") } else { el("set-check").tap() }
        XCTAssertFalse(el("set-verdict").waitForExistence(timeout: 2), "Check it is ready before a letter is picked")
        el("set-choice-B").tap()
        XCTAssertTrue(el("set-choice-B").isSelected, "B isn't picked")
        el("set-check").tap()
        XCTAssertTrue(el("set-verdict").waitForExistence(timeout: 20), "the letter wasn't checked against the markscheme")
        sleep(1)
        shot("\(p)-set-verdict")
        XCTAssertTrue(el("set-next").waitForExistence(timeout: 5) && el("set-next").isEnabled, "no Next question after the letter")
        el("set-next").tap()
        // the next one starts clean
        XCTAssertTrue(el("set-check").waitForExistence(timeout: 10), "Next question didn't open the next one")
        XCTAssertFalse(el("set-choice-B").isSelected, "the last question's letter came along")
        el("set-choice-A").tap()
        el("set-check").tap()
        XCTAssertTrue(el("set-verdict").waitForExistence(timeout: 20), "the second letter wasn't checked")

        // finish here: how it went, with the ones not done to go back to
        el("tool-more").tap()
        let finish = app.buttons["set-finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "⋯ has no Finish here")
        finish.tap()
        XCTAssertTrue(el("set-score").waitForExistence(timeout: 20), "no score after finishing")
        XCTAssertTrue(el("set-skipped").exists, "the questions not done can't be gone back to")
        sleep(1)
        shot("\(p)-set-result")
        // back on Practise, the set is in the list
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(el("practise-start").waitForExistence(timeout: 15), "Back didn't return to Practise")
        for _ in 0..<8 where !el("practise-set").exists { app.swipeUp() }
        XCTAssertTrue(el("practise-set").waitForExistence(timeout: 10), "the set isn't under Your sets")
        shot("\(p)-practise-after")
    }

    func testAStructuredQuestionOnItsBoard() {
        openBank()
        tap("practise-n-5", "no 5 under How many")
        tap("practise-kind-2", "no Paper 2 under Kind")
        tap("practise-start", "no Start")
        XCTAssertTrue(el("set-clip").waitForExistence(timeout: 30), "the set's first question isn't shown")
        sleep(3)
        shot("\(p)-set-question")
        // the paper's board is made behind the question: a moment on a slow simulator
        sleep(6)
        el("set-clip").tap()
        if Self.forPhone {
            let close = app.buttons["Close the board"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 30), "tapping the question didn't open its board")
            sleep(3)
            shot("\(p)-set-board")
            close.tap()
            XCTAssertTrue(el("set-clip").waitForExistence(timeout: 20), "closing the board didn't come back to the question")
        } else {
            XCTAssertTrue(app.buttons["Close this pane"].firstMatch.waitForExistence(timeout: 30), "the question didn't become its board")
            sleep(3)
            shot("\(p)-set-board")
        }
        // Check it: the markscheme beside the question, and its parts' marks
        el("set-check").tap()
        XCTAssertTrue(el("set-marks").waitForExistence(timeout: 10), "Check it showed no marks to give")
        _ = el("set-ms-part").waitForExistence(timeout: 20)
        sleep(2)
        shot("\(p)-set-markscheme")
        let full = el("set-all-marks")
        if full.exists { full.tap() } else { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'set-got-'")).firstMatch.tap() }
        let next = el("set-next")
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no Next question")
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: next)
        wait(for: [ready], timeout: 15)
        XCTAssertTrue(el("set-marks-head").label.contains(" of "), "the marks aren't said: \(el("set-marks-head").label)")
        shot("\(p)-set-marked")
        next.tap()
        XCTAssertTrue(el("set-check").waitForExistence(timeout: 15), "the next question didn't open")
        XCTAssertEqual(el("set-pip-1").value as? String, "full marks", "the first place doesn't show what it got")
        shot("\(p)-set-second")
    }
}
