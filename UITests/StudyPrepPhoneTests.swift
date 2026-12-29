// covers: Sources/Study/{ChemPaper1View,StudyPage,BankQuestionCard,BookletPane}.swift, Sources/Study/Maths/**, Sources/Common/TestHooks.swift, Sources/Screens/SettingsView.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Chemistry's Paper 1 and Maths' practice papers on the iPhone (Dec 3 2026; the iPad has Paper1Tests and MathsPrepTests): each
/// opens from its subject's Study page, a 1A question is answered and marked, and the maths papers page shows its drill. The
/// screenshots ("phone-paper1-…", "phone-maths-…", "phone-day-start-…") are printed in the ui-check log. Skips on the iPad.
final class StudyPrepPhoneTests: XCTestCase {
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

    /// The app's first launch asks to send notifications; that alert sits over the screen and eats taps (SpaceLiveTests' way).
    func answerAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
            let b = springboard.buttons[name].firstMatch
            if b.waitForExistence(timeout: 2) { b.tap(); print("UISTEP answered the notifications alert"); return }
        }
    }

    /// Taps a row of a list, scrolling it into the top 70% of the screen (PhysicsPhoneTests' way).
    func tap(_ id: String, _ why: String) {
        if app.studyTap(id) { return }
        var e = el(id)
        if !e.waitForExistence(timeout: 8) { e = app.buttons[id].firstMatch }
        // (Go, where Study is a tile, is a scroll view, not a list)
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch }
        var tries = 0
        while !e.exists && tries < 4 { list.swipeDown(); sleep(1); tries += 1 }
        tries = 0
        // 16: the Study list holds every deck above the subjects' pages, and a Spanish class now writes its decks itself
        // between 20% and 70% of the screen: a row under the navigation bar is "hittable" but the tap lands on the bar (train 2 run 5)
        let top = app.frame.height * 0.2
        while !(e.exists && e.isHittable && e.frame.minY > top && e.frame.maxY < app.frame.height * 0.7) && tries < 16 {
            if e.exists && e.frame.minY <= top { list.swipeDown(velocity: .slow) } else { list.swipeUp(velocity: .slow) }
            sleep(1)
            tries += 1
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5), why)
        e.tap()
    }

    /// Starts with the sample data, then More › Study › the subject's Study page.
    func openStudy(_ args: [String], page: String, why: String) {
        app.launchArguments = args
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        answerAlert()
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        tap("sidebar-Study", "no Study row")
        sleep(2)
        answerAlert()
        tap(page, why)
    }

    func testChemistryPaper1OnTheIPhone() {
        openStudy(["-NexusTestPaper1"], page: "study-page-chemistry-hl", why: "no Study page row for Chemistry HL")
        answerAlert()
        tap("study-paper1", "no Paper 1 on Chemistry's Study page")
        XCTAssertTrue(el("p1-lede").waitForExistence(timeout: 15), "Paper 1 didn't open")
        sleep(1)
        shot("phone-paper1-home")
        tap("p1-1a-10", "no 1A set of 10")
        XCTAssertTrue(el("p1-picture").waitForExistence(timeout: 10), "the set didn't start")
        sleep(1)
        shot("phone-paper1-question")
        let opt = el("p1-opt-B")
        XCTAssertTrue(opt.waitForExistence(timeout: 8), "no option B")
        var tries = 0
        while !opt.isHittable && tries < 4 { app.swipeUp(velocity: .slow); sleep(1); tries += 1 }
        opt.tap()
        if el("p1-key-B").waitForExistence(timeout: 3) { el("p1-key-B").tap() }
        XCTAssertTrue(el("p1-verdict").waitForExistence(timeout: 8), "the answer wasn't marked")
        sleep(1)
        shot("phone-paper1-marked")
    }

    func testMathsPracticePapersOnTheIPhone() {
        openStudy(["-NexusTestMaths"], page: "study-page-math-aa-hl", why: "no Study page row for Math AA HL")
        answerAlert()
        // the notifications alert can take the tap on the page's row (train 2 run 4 stayed on the Study list): tap it again
        let row = el("study-page-math-aa-hl")
        if !el("tool-maths-papers").waitForExistence(timeout: 5) && row.exists && row.isHittable { row.tap() }
        tap("tool-maths-papers", "no Practice papers on Math AA HL's Study page")
        XCTAssertTrue(el("mp-lede").waitForExistence(timeout: 15), "Practice papers didn't open")
        sleep(1)
        shot("phone-maths-papers")
        let drill = el("mp-drill")
        var tries = 0
        while !(drill.exists && drill.isHittable) && tries < 6 { app.swipeUp(velocity: .slow); sleep(1); tries += 1 }
        XCTAssertTrue(drill.exists, "no no-calculator drill on the phone")
        shot("phone-maths-papers-below")
    }

    /// Settings › About's "Day starts at" picker: set to 6:00, shown, then put back to 4:00 so later tests on this simulator keep
    /// the usual day.
    func testDayStartInSettingsOnTheIPhone() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        answerAlert()
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        let row = app.buttons["Settings"].firstMatch
        var n = 0
        while !(row.exists && row.isHittable) && n < 8 { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp(); n += 1 }
        XCTAssertTrue(row.exists, "no Settings tile on Go")
        row.tap()
        app.openSettingsSection("about")
        let picker = el("settings-day-start")
        n = 0
        while !(picker.exists && picker.isHittable) && n < 30 { app.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(picker.isHittable, "no Day starts at in Settings › About")
        shot("phone-day-start-settings")
        // no floating + on Settings: it covered the picker's value
        XCTAssertFalse(app.buttons["phone-add"].firstMatch.exists, "the floating + is on Settings")
        picker.tap()
        let six = app.buttons["6:00"].firstMatch
        XCTAssertTrue(six.waitForExistence(timeout: 5), "the day start menu didn't open")
        shot("phone-day-start-menu")
        six.tap()
        sleep(1)
        XCTAssertTrue(el("settings-day-start").label.contains("6:00") || app.staticTexts["6:00"].exists, "the day start didn't change to 6:00")
        shot("phone-day-start-six")
        el("settings-day-start").tap()
        let four = app.buttons["4:00"].firstMatch
        if four.waitForExistence(timeout: 5) { four.tap() }
    }
}
