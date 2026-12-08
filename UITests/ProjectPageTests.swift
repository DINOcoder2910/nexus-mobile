// covers: Sources/Screens/{ProjectPart,NotebookEntrySheet}.swift, NC/{Projects,ProjectNotebook}.swift, Sources/Time/TimeTracker.swift, Sources/Common/UndoBar.swift
import XCTest
import UIKit

/// A side project's page on the iPad (this class) and the iPhone (ProjectPagePhoneTests), on sample data whose Nexus project is
/// kept by its own Claude (-NexusTestProject, Sources/Common/TestHooks.swift `sideProject`): the overview shows its stage, goal
/// and next milestone, the question its Claude left, and its log; answering the question takes it away. Screenshots
/// "project-…" ("phone-project-…" on the iPhone) are printed in ui-check's log.
class ProjectPageTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Scrolls the page until `e` shows (bounded, both ways).
    func reveal(_ e: XCUIElement, _ n: Int = 8) {
        var ups = 0
        while !(e.exists && e.isHittable) && ups < n { app.swipeUp(velocity: .slow); ups += 1 }
        var downs = 0
        while !(e.exists && e.isHittable) && downs < n { app.swipeDown(velocity: .slow); downs += 1 }
    }

    func testProjectPage() {
        app.launchArguments = ["-NexusTestProject"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }

        // the Nexus project's page: the iPad's sidebar row, the iPhone's Subjects tab
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            let row = el("subject-nexus")
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); swipes += 1 }
            XCTAssertTrue(row.exists, "no Nexus in Subjects")
            row.tap()
        } else {
            // the project's row, not the sidebar's own "Nexus" title: the last text that reads just "Nexus"
            // (the Projects group sits below the classes, so it is drawn only once the sidebar is scrolled to it)
            let sidebar = app.collectionViews.firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 30), "no sidebar")
            let named = sidebar.staticTexts.matching(NSPredicate(format: "label == %@", "Nexus"))
            var row = named.element(boundBy: max(0, named.count - 1))
            var swipes = 0
            while !(named.count > 0 && row.exists && row.isHittable) && swipes < 12 {
                sidebar.swipeUp(velocity: .slow); swipes += 1
                row = named.element(boundBy: max(0, named.count - 1))
            }
            XCTAssertTrue(row.exists, "no Nexus in the sidebar")
            row.tap()
        }

        let standing = el("project-standing")
        XCTAssertTrue(standing.waitForExistence(timeout: 15), "the project's page has no stage")
        XCTAssertTrue(standing.label.contains("Building"), "the stage: \(standing.label)")
        XCTAssertTrue(standing.label.contains("Project pages on the iPad"), "the next milestone: \(standing.label)")
        XCTAssertTrue(app.staticTexts["Show the log on the iPhone too?"].firstMatch.waitForExistence(timeout: 5), "the question waits")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "from Nexus Claude")).firstMatch.exists, "with who asked")
        shot("project-page")

        let entry = el("project-log-entry")
        reveal(entry)
        XCTAssertTrue(entry.exists, "no log")
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "project-log-entry").count, 2, "both log entries")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "project-log-entry", "Widget slow")).firstMatch.exists, "the blocker in the log")
        let notebookEntry = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@", "project-log-entry", "Sync bench", "Engineering notebook")).firstMatch
        reveal(notebookEntry)
        XCTAssertTrue(notebookEntry.exists, "the notebook entry with its Engineering notebook chip")
        shot("project-log")
        // messages between Claudes (the laptop's projMessages): shown once the iPad's core has the command (nexus projmsg.rs)
        let msg = el("project-message")
        if msg.waitForExistence(timeout: 3) {
            XCTAssertTrue(msg.label.contains("Paper sorter"), "the message doesn't say who it is from: \(msg.label)")
            shot("project-messages")
        } else {
            print("UINOTE no project messages: this core has no projMessages yet")
        }

        // answering: the note gets it, the question is ticked and leaves. The sample data can hold other questions above
        // ours (train 1 added "Should the iPad keep the laptop's order for Home?"), and the first box answers the first
        // question: answer from the top, one at a time, until ours has gone; each answer must take one question away.
        let question = app.staticTexts["Show the log on the iPhone too?"].firstMatch
        let boxes = app.descendants(matching: .any).matching(identifier: "project-answer-box")
        var answered = 0
        while question.exists && answered < 4 {
            let before = boxes.count
            // the first box with a frame: train 4 runs 9 and 11 matched one with none ({inf, inf}, never on screen), so no
            // swipe could reveal it and typing found no focus
            // run 12: every box read {0, 0, 0, 0} with the question scrolled above the top, so bring the question on screen
            // first, then take a box that is laid out
            reveal(question)
            let laidOut = { boxes.allElementsBoundByIndex.firstIndex { !$0.frame.isInfinite && !$0.frame.isEmpty && $0.frame.minY > 0 } }
            var settle = 0
            while laidOut() == nil && settle < 3 { app.swipeUp(velocity: .slow); sleep(1); settle += 1 }
            // its place among the boxes: each question's row has one box and its own Answer, so the same place finds that Answer
            let slot: Int = laidOut() ?? 0
            let box = boxes.element(boundBy: slot)
            reveal(box)
            XCTAssertTrue(box.exists, "no answer box")
            // train 3 runs 1 and 3: reveal's swipes leave the page gliding, so the box reads not hittable and the first tap
            // only stops the glide: let it settle, then tap until the box has the keyboard
            var focusTries = 0
            while !((box.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) && focusTries < 4 {
                sleep(1)
                // train 4 run 9: the box was off the built rows (no frame: a coordinate tap there throws), so reveal it again
                if !box.exists || box.frame.isInfinite || box.frame.isEmpty { reveal(box); focusTries += 1; continue }
                box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                focusTries += 1
            }
            box.typeText("Yes, the last three")
            XCTAssertTrue(((box.value as? String) ?? "").contains("last three"), "the typed answer isn't in the box: \(box.value ?? "nil")")
            // the Answer in the same row (train 4 run 13: the page's first Answer belonged to the question above, whose box was
            // empty, so it was off and the press did nothing: "2 is not less than 2")
            let send = app.descendants(matching: .any).matching(identifier: "project-answer").element(boundBy: slot)
            if !send.isHittable { reveal(send) } // the keyboard can cover it
            send.tap()
            var waited = 0
            while boxes.count >= before && waited < 15 {
                sleep(1); waited += 1
                // the first tap can land while the keyboard is still moving: tap Answer again if it is still on
                if waited % 5 == 0 && boxes.count >= before && send.exists && send.isEnabled {
                    if !send.isHittable { reveal(send) }
                    if send.isHittable { send.tap() }
                }
            }
            XCTAssertLessThan(boxes.count, before, "the answered question is still there (\(before) questions before)")
            if boxes.count >= before { break }
            answered += 1
        }
        XCTAssertFalse(question.exists, "the answered question is still there after \(answered) answers")
        shot("project-answered")

        // a notebook entry from here (a core that has projLog; an older one shows no button): the goal typed, Add, and it is
        // in the log with its Notebook chip
        let hide = app.keyboards.buttons["Hide keyboard"].firstMatch
        if hide.exists && hide.isHittable { hide.tap() }
        let newEntry = el("project-notebook-new")
        reveal(newEntry)
        guard newEntry.exists else { return }
        newEntry.tap()
        let goal = el("notebook-goal")
        XCTAssertTrue(goal.waitForExistence(timeout: 8), "the notebook entry sheet")
        goal.tap()
        goal.typeText("Mount the intake on the new plate")
        shot("project-notebook-entry")
        el("notebook-save").tap()
        let added = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "project-log-entry", "Mount the intake")).firstMatch
        reveal(added)
        XCTAssertTrue(added.waitForExistence(timeout: 10), "the new notebook entry in the log")
        XCTAssertTrue(added.label.contains("Engineering notebook"), "the entry's chip says Engineering notebook: \(added.label)")
        shot("project-notebook-added")
    }

    /// Stop on a timer that ran 45 minutes on the project's task (-NexusTestProjectTimer): the bar offers Log it and, since the
    /// project keeps an engineering notebook, Notebook entry; Log it puts a progress line in the project's log. A core without
    /// projLog offers neither.
    func testLogItAfterAProjectTimer() {
        // the bar stays 12 s (-NexusTestSlowToast, 9 s otherwise); on a cold simulator (train 4 run 13: 160 s for this test, 25 to
        // 46 s before) it still went before Log it was pressed, so a second try launches again: the hook puts a new 45-minute
        // timer on the task at every launch
        app.launchArguments = ["-NexusTestProjectTimer", "-NexusTestSlowToast"]
        for attempt in 1...2 {
            app.launch()
            let sample = app.buttons["Try with sample data"]
            if sample.waitForExistence(timeout: 8) { sample.tap() }
            let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
            let stop = app.buttons["Stop the timer"].firstMatch
            XCTAssertTrue(stop.waitForExistence(timeout: 25), "no running timer on the project's task")
            stop.tap()
            let logIt = el("toast-log-it")
            guard logIt.waitForExistence(timeout: 8) else {
                shot("project-timer-older-core")
                return
            }
            XCTAssertTrue(el("toast-notebook").exists, "no Notebook entry beside Log it for a project with notebook entries")
            shot("project-timer-log-it")
            guard logIt.exists else {
                print("UINOTE the Log it bar went before it was pressed (try \(attempt))")
                continue
            }
            logIt.tap()
            let logged = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Logged “Try the iPad planner”")).firstMatch
            XCTAssertTrue(logged.waitForExistence(timeout: 10), "Log it didn't say it logged the session")
            shot("project-timer-logged")
            return
        }
        XCTFail("the Log it bar went before it was pressed, twice")
    }
}

final class ProjectPagePhoneTests: ProjectPageTests {
    override class var forPhone: Bool { true }
}
