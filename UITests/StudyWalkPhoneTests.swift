// covers: Sources/Walk/*.swift, Sources/Intents/StudyWalkIntent.swift, Sources/Claude/LiveSession.swift, NC/{StudyWalk,StudyWalkWords,StudyWalkRecord,Launcher}.swift
import XCTest

/// Study walk (Sources/Walk) on the iPhone, on its demo (`-NexusWalkDemo`: no microphone, voice or Claude; a stage's name stands still
/// there). Pictures of every stage in dark, and of three in light: "study-walk-…".
final class StudyWalkPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The page itself at a stage, with `sign` on it.
    private func stage(_ name: String, sign: String, dark: Bool = true) {
        app.launchForTables(["-NexusWalkDemo", name] + (dark ? ["-NexusTestDark"] : []))
        XCTAssertTrue(app.goStraight(to: "studyWalk", until: el(sign)), "Study walk isn't at \(name)")
        sleep(1)
        tableShot("study-walk-\(name)-\(dark ? "dark" : "light")")
    }

    private func buttonsInReach() {
        let screen = app.windows.firstMatch.frame
        for id in ["walk-again", "walk-pause", "walk-skip"] {
            let b = app.buttons[id].firstMatch
            XCTAssertTrue(b.exists, "no \(id)")
            XCTAssertGreaterThan(b.frame.minY, screen.height * 0.6, "\(id) isn't at the foot")
            XCTAssertLessThanOrEqual(b.frame.maxY, screen.maxY, "\(id) is off the screen")
            XCTAssertGreaterThanOrEqual(b.frame.width, 44)
        }
    }

    func testBefore() {
        stage("before", sign: "walk-start")
        XCTAssertTrue(el("walk-ready").label.hasSuffix("all work offline"), "it says: \(el("walk-ready").label)")
        let chemistry = app.buttons["walk-pick-chemistry-hl"].firstMatch
        chemistry.tap()
        XCTAssertTrue(chemistry.isSelected, "Chemistry isn't picked")
        XCTAssertTrue(el("walk-ready").label.hasPrefix("116 questions"), "it says: \(el("walk-ready").label)")
    }

    func testAskingAndListening() {
        stage("asking", sign: "walk-question")
        buttonsInReach()
        app.terminate()
        stage("listening", sign: "walk-said")
        buttonsInReach()
    }

    func testCheckingAndTelling() {
        stage("checking", sign: "walk-said")
        app.terminate()
        stage("telling", sign: "walk-points")
        buttonsInReach()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'comes back in about 10 minutes'")).firstMatch.exists, "nothing says it comes back")
    }

    func testRightAndDontKnow() {
        stage("right", sign: "walk-points")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'comes back'")).firstMatch.exists, "a right answer doesn't come back")
        app.terminate()
        stage("dontknow", sign: "walk-points")
    }

    func testOfflineAndPaused() {
        stage("offline", sign: "walk-points")
        XCTAssertTrue(el("walk-rough").exists, "the card doesn't say it was a quick check")
        app.terminate()
        stage("paused", sign: "walk-pause")
        XCTAssertEqual(app.buttons["walk-pause"].firstMatch.label, "Carry on")
    }

    func testDone() {
        stage("done", sign: "walk-restart")
        let row = app.buttons["walk-lesson"].firstMatch
        XCTAssertTrue(row.exists, "nothing to go back over")
        row.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["walk-restart"].firstMatch)
        wait(for: [gone], timeout: 15)
    }

    func testLight() {
        stage("before", sign: "walk-start", dark: false)
        app.terminate()
        stage("telling", sign: "walk-points", dark: false)
        app.terminate()
        stage("done", sign: "walk-restart", dark: false)
    }

    /// In from Study, a walk started, paused and a question skipped; then another tab, where the pill is the way back.
    func testFromStudyAndBack() {
        app.launchForTables(["-NexusWalkDemo", "-NexusTestDark"])
        XCTAssertTrue(app.goStraight(to: "study", until: app.buttons["study-walk"].firstMatch), "Study has no Study walk")
        app.buttons["study-walk"].firstMatch.tap()
        let start = app.buttons["walk-start"].firstMatch
        if start.waitForExistence(timeout: 10) { start.tap() }
        let pause = app.buttons["walk-pause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 15), "the walk didn't start")
        pause.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'walk-pause' AND label == 'Carry on'")).firstMatch.waitForExistence(timeout: 5), "it isn't paused")
        pause.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'walk-pause' AND label == 'Pause'")).firstMatch.waitForExistence(timeout: 5), "it didn't carry on")
        let first = el("walk-question").label
        app.buttons["walk-skip"].firstMatch.tap()
        let next = expectation(for: NSPredicate(format: "label != %@", first), evaluatedWith: el("walk-question"))
        wait(for: [next], timeout: 10)
        // (stopped there, or the demo is over before the pill is looked at)
        pause.tap()
        // (back first: the walk hides the tab bar. Then by its tab: a link starts the app anew, and the walk is over)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        let today = app.tabBars.buttons["Today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "no tab bar after going back")
        today.tap()
        XCTAssertTrue(app.buttons["walk-pill"].firstMatch.waitForExistence(timeout: 10), "no pill on Today")
        sleep(1)
        tableShot("study-walk-pill-dark")
        app.buttons["walk-pill"].firstMatch.tap()
        XCTAssertTrue(el("walk-question").waitForExistence(timeout: 10), "the pill isn't the way back")
        XCTAssertEqual(pause.label, "Carry on", "the walk didn't stay paused")
    }
}
