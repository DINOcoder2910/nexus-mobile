// covers: Sources/Shell/{AskNextList,PersonOverview,PersonDates}.swift, Sources/Calendar/EventSheets.swift, Sources/Common/{CaptureSheet,TaskFactLines}.swift, Sources/Screens/TasksView.swift, NC/AskNext.swift
import XCTest

/// "Ask next time", dark, on the sample person Ms Lee (`-NexusTestAskNext`: two things to ask her, and two check-ins with her in the
/// Calendar): her page lists them, one more is added and one ticked with Undo; Tasks has them under Next time and not in All; the
/// next check-in's sheet has them and the one after doesn't; Capture says who a line waits for, and the chip lets it go.
/// Screenshots are "ask-…" (iPad) and "phone-ask-…" (iPhone, AskNextPhoneTests).
class AskNextPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        start(["-NexusTestDark"])
    }

    func start(_ more: [String]) {
        app.terminate()
        app.launchArguments = ["-NexusTestAskNext", "-NexusTestSlowToast", "-NexusTestFresh"] + more
        app.launch()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-ask-" : "ask-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func row(_ id: String, _ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, words)).firstMatch
    }

    func testHerPageAndTasks() {
        XCTAssertFalse(app.staticTexts["Ask Ms Lee about the portfolio"].exists, "it is on Today")
        XCTAssertTrue(app.goStraight(to: "nexus://subject/ms-lee", until: el("ws-person")), "her page didn't open")
        XCTAssertTrue(row("ask-next-open", "About the portfolio").waitForExistence(timeout: 15), "it isn't on her page")
        shot("1-page")

        // one more, under the others
        XCTAssertTrue(el("ask-next-add").waitForExistence(timeout: 8), "no box to add one")
        writeWords("whether the essay needs a title", in: "ask-next-add", app)
        app.typeText("\n")
        XCTAssertTrue(row("ask-next-open", "Whether the essay needs a title").waitForExistence(timeout: 15), "it wasn't added")
        shot("2-added")

        // ticked, and back with Undo
        row("ask-next-tick", "About the portfolio").tap()
        XCTAssertTrue(row("ask-next-open", "About the portfolio").waitForNonExistence(timeout: 15), "the tick left it")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(row("ask-next-open", "About the portfolio").waitForExistence(timeout: 30), "Undo didn't bring it back")

        // the task itself says whom to ask
        row("ask-next-open", "About the portfolio").tap()
        XCTAssertTrue(el("fact-ask").waitForExistence(timeout: 12), "the task doesn't say whom to ask")
        XCTAssertTrue((el("fact-ask").value as? String ?? "").contains("Ms Lee"), "it says \(String(describing: el("fact-ask").value))")
        shot("3-task")
    }

    func testTasksNextTime() {
        openTasks()
        let mine = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Blood drive sign-up sheet")).firstMatch
        XCTAssertFalse(mine.exists, "All has it")
        let tab = el("lens-Next time")
        XCTAssertTrue(tab.waitForExistence(timeout: 8), "no Next time tab")
        tab.tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "Next time doesn't have it")
        shot("4-tasks")
    }

    func openTasks() {
        if phone {
            app.tabBars.buttons["Go"].tap()
            let row = app.buttons["Tasks"].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            press(app.staticTexts["Tasks"].firstMatch, "Tasks in the sidebar")
        }
        XCTAssertTrue(el("tasks").waitForExistence(timeout: 15), "the Tasks screen isn't up")
    }

    func press(_ e: XCUIElement, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), "no \(what)")
        e.tap()
    }

    /// light, for the other look
    func testTheNextMeeting() {
        start([])
        XCTAssertTrue(app.goStraight(to: "nexus://calendar/" + day(1), until: meeting), "the check-in isn't in the Calendar")
        meeting.tap()
        XCTAssertTrue(row("ask-next-open", "About the portfolio").waitForExistence(timeout: 15), "the next check-in doesn't say what to ask")
        shot("5-event-light")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(row("ask-next-open", "About the portfolio").waitForNonExistence(timeout: 12), "the sheet stayed")
        XCTAssertTrue(app.goStraight(to: "nexus://calendar/" + day(3), until: meeting), "the later check-in isn't in the Calendar")
        usleep(800_000)
        meeting.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 12), "the later check-in's sheet didn't open")
        XCTAssertFalse(row("ask-next-open", "About the portfolio").waitForExistence(timeout: 4), "it is on a check-in that isn't the next")
    }

    var meeting: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Check-in with Ms Lee")).firstMatch }
    func day(_ n: Int) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Calendar.current.date(byAdding: .day, value: n, to: Date())!)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    func testCapture() {
        openTasks()
        app.tapNewTask()
        press(el("capture-field"), "capture box")
        el("capture-field").typeText("ask Ms Lee about the deadline")
        let chip = app.buttons["capture-ask-chip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 12), "Capture doesn't say whom it waits for")
        XCTAssertEqual(chip.label, "Waits for next time with Ms Lee")
        shot("6-capture")
        chip.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 8), "the chip stayed")
    }
}

final class AskNextPhoneTests: AskNextPadTests {
    override class var forPhone: Bool { true }
}
