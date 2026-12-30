// covers: Sources/Screens/{ProjectPart,ProjectPage,ProjectBand,ProjectLogStream,ProjectPanelView,ProjectLinkCard,NotebookEntrySheet}.swift, Sources/Shell/SubjectPage.swift, NC/{Projects,ProjectPage,ProjectNotebook}.swift, Sources/Time/TimeTracker.swift, Sources/Common/UndoBar.swift
import XCTest
import UIKit

/// A side project's page on the iPad (this class) and the iPhone (ProjectPagePhoneTests), on sample data whose Nexus project is
/// kept by its own Claude (-NexusTestProject, Sources/Common/TestHooks.swift `sideProject`): the overview shows its stage, goal
/// and next milestone, the question its Claude left, and its log; answering the question takes it away. Screenshots
/// "project-…" ("phone-project-…" on the iPhone) are printed in ui-check's log.
class ProjectPageTests: XCTestCase {
    let app = XCUIApplication()
    /// something in the scroll view to move: on a wide iPad the log, the side and an open panel each scroll on their own
    var inside = "project-log"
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
        // held drags on the page itself, straight to where its frame says it is: on the landscape iPad `app.swipeDown` starts at the
        // screen's left edge, and opened the Drawer over the page
        if !(e.exists && e.isHittable) { bringNear(e, at: 0.4) }
        for way in [CGFloat(-1), 1] {
            var tries = 0
            while !(e.exists && e.isHittable) && tries < n {
                let area = pageArea()
                dragPage(way * area.height * 0.55, x: area.midX)
                tries += 1
            }
        }
    }

    /// The page's scrolling part on screen (the scroll view holding the project's card), less the tab bar and the keyboard
    /// where they cover it. On the iPad it also runs under the floating sidebar, so drags go at the page's own x.
    func pageArea() -> CGRect {
        let window: CGRect = app.windows.firstMatch.frame
        let page = app.scrollViews.containing(NSPredicate(format: "identifier == %@", inside)).firstMatch
        let f: CGRect = page.exists ? page.frame : .null
        var area: CGRect
        if f.isNull || f.isEmpty || f.isInfinite {
            let top: CGFloat = window.minY + window.height * 0.3
            area = CGRect(x: window.minX, y: top, width: window.width, height: window.height * 0.6)
        } else {
            area = f.intersection(window)
        }
        for cover in [app.tabBars.firstMatch, app.keyboards.firstMatch] where cover.exists {
            let top: CGFloat = cover.frame.minY
            if top > area.minY && top < area.maxY { area.size.height = top - area.minY }
        }
        return area.insetBy(dx: 0, dy: 10)
    }

    /// Drags the page by `dy` (more than 0: its content goes down) through the middle of its on-screen part at `x` (never
    /// near the screen's foot or a window's edge), slowly, and holds before letting go, so the page stops where the finger
    /// does: a whole swipe glides on.
    func dragPage(_ dy: CGFloat, x: CGFloat) {
        let area: CGRect = pageArea()
        guard area.height > 60 else { return }
        let limit: CGFloat = area.height * 0.6
        let step: CGFloat = max(-limit, min(limit, dy))
        let half: CGFloat = step / 2
        let startY: CGFloat = area.midY - half
        let endY: CGFloat = area.midY + half
        let left: CGFloat = area.minX + 24
        let right: CGFloat = area.maxX - 24
        let px: CGFloat = min(max(x, left), right)
        // points from the page's own scroll view, not from `app`: on the landscape iPad the app's own point isn't turned with
        // the screen (train 4 run 14: `app.swipeDown()` pressed at (417, 129), in the page's head, not the middle)
        let page = app.scrollViews.containing(NSPredicate(format: "identifier == %@", inside)).firstMatch
        let base: XCUIElement = page.exists ? page : app.windows.firstMatch
        let origin: CGRect = base.frame
        let dx: CGFloat = px - origin.minX
        let zero = base.coordinate(withNormalizedOffset: .zero)
        zero.withOffset(CGVector(dx: dx, dy: startY - origin.minY)).press(forDuration: 0.05, thenDragTo: zero.withOffset(CGVector(dx: dx, dy: endY - origin.minY)),
                                                                         withVelocity: XCUIGestureVelocity(400), thenHoldForDuration: 0.4)
    }

    /// Brings `e` (a text or a button: they keep their frames off screen) to `at` of the page's height from its top, in held
    /// drags measured by its frame, until it is there or the page stops moving (at its top or foot).
    func bringNear(_ e: XCUIElement, at: CGFloat) {
        var last: CGFloat = .nan
        for _ in 0..<6 {
            guard e.exists else { return }
            let f: CGRect = e.frame
            let area: CGRect = pageArea()
            guard !f.isNull, !f.isInfinite, !f.isEmpty else { return }
            let target: CGFloat = area.minY + area.height * at
            let dy: CGFloat = target - f.midY
            if abs(dy) < 20 || abs(f.midY - last) < 3 { return }
            last = f.midY
            // by the page's edge: under the middle can lie the box of words for its Claude, which scrolls by itself (PR 193)
            dragPage(dy, x: area.maxX)
        }
    }

    /// The box in `question`'s own row: the nearest laid-out box under its title, on the page. A text field off screen has no
    /// frame ({0, 0, 0, 0} or {inf, inf}); the box of a row above sits over the title.
    func ownBox(under question: XCUIElement, in boxes: XCUIElementQuery) -> Int? {
        let q: CGRect = question.frame
        let area: CGRect = pageArea()
        guard !q.isNull, !q.isInfinite, !q.isEmpty else { return nil }
        let below: CGFloat = q.maxY - 4
        let all: [XCUIElement] = boxes.allElementsBoundByIndex
        var best: Int? = nil
        var bestY: CGFloat = .greatestFiniteMagnitude
        for i in 0..<all.count {
            let f: CGRect = all[i].frame
            if f.isNull || f.isInfinite || f.isEmpty { continue }
            if f.minY < below || f.midY <= area.minY || f.midY >= area.maxY { continue }
            if f.minY < bestY { best = i; bestY = f.minY }
        }
        return best
    }

    func testProjectPage() {
        app.launchArguments = ["-NexusTestProject"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()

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
        // (the iPhone's stage line and How it's moving are shut)
        XCTAssertTrue(app.unfold("line-stage"), "the stage line didn't open")
        XCTAssertTrue(el("project-stage").label.contains("Building"), "the stage: \(el("project-stage").label)")
        XCTAssertTrue(el("project-next-line").label.contains("Project pages on the iPad"), "the next milestone: \(el("project-next-line").label)")
        XCTAssertTrue(app.staticTexts["Show the log on the iPhone too?"].firstMatch.waitForExistence(timeout: 5), "the question waits")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "from Nexus Claude")).firstMatch.exists, "with who asked")
        XCTAssertTrue(app.unfold("fold-moving"), "How it's moving didn't open")
        let pulse = el("project-pulse")
        XCTAssertTrue(pulse.waitForExistence(timeout: 5), "no How it's moving")
        XCTAssertTrue(pulse.label.contains("steps in two weeks"), "how it moves: \(pulse.label)")
        if app.windows.firstMatch.frame.width > 1000 {
            XCTAssertGreaterThan(pulse.frame.minX, el("project-log").frame.maxX - 1, "how it moves is beside the log")
        }

        let entry = el("project-log-entry")
        reveal(entry)
        XCTAssertTrue(entry.exists, "no log")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "project-log-entry", "days late")).firstMatch.exists, "a log entry's day is no deadline")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@", "project-log-entry", "Widget slow", "problem, by its Claude")).firstMatch.exists, "the problem in the log")
        openDays()
        let notebookEntry = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@", "project-log-entry", "Sync bench", "engineering notebook")).firstMatch
        reveal(notebookEntry)
        XCTAssertTrue(notebookEntry.exists, "the notebook entry says what it is")

        // its own Claude, from the band: the messages between Claudes and the link
        let claude = el("project-claude-open")
        reveal(claude)
        claude.tap()
        XCTAssertTrue(el("detail-close").waitForExistence(timeout: 8), "its own Claude didn't open")
        inside = "project-link"
        // messages between Claudes (the laptop's projMessages): shown once the iPad's core has the command (nexus projmsg.rs)
        let msg = el("project-message")
        if msg.waitForExistence(timeout: 3) {
            XCTAssertTrue(msg.label.contains("Paper sorter"), "the message doesn't say who it is from: \(msg.label)")
        } else {
            print("UINOTE no project messages: this core has no projMessages yet")
        }

        // Link it with its own Claude (the laptop's ProjectLink): the words with its name, where they go, Copy
        let link = el("project-link")
        reveal(link)
        XCTAssertTrue(link.exists, "no Link it with its own Claude card")
        XCTAssertTrue(link.label.contains("Link it with its own Claude"), "not linked yet: \(link.label)")
        // the words are a tap away (Copy takes them without showing them)
        let show = el("project-link-show")
        reveal(show)
        // near the top: the words and Copy open under it
        bringNear(show, at: 0.25)
        show.tap()
        let words = el("project-link-prompt")
        XCTAssertTrue(words.waitForExistence(timeout: 10), "Show the words to paste didn't show them")
        reveal(words)
        XCTAssertTrue(words.label.contains("This project is Nexus,"), "the words carry its name: \(words.label.prefix(80))")
        XCTAssertTrue(el("project-link-where").label.contains("Project instructions"), "where they go")
        let copy = el("project-link-copy")
        reveal(copy)
        shot("project-link")
        copy.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Copied. Paste it")).firstMatch.waitForExistence(timeout: 5), "the toast says where to paste")
        shot("project-link-copied")
        el("detail-close").tap()
        XCTAssertTrue(el("detail-close").waitForNonExistence(timeout: 8), "its own Claude didn't close")
        inside = "project-side"

        // answering: the note gets it, the question is ticked and leaves. The sample data can hold other questions (train 1
        // added "Should the iPad keep the laptop's order for Home?"), so ours is answered in its own row: the box under its
        // title and the Answer beside that box; each answer must take one question away.
        let question = app.staticTexts["Show the log on the iPhone too?"].firstMatch
        let boxes = app.descendants(matching: .any).matching(identifier: "project-answer-box")
        let answers = app.descendants(matching: .any).matching(identifier: "project-answer")
        var answered = 0
        while question.exists && answered < 4 {
            let before = boxes.count
            // train 4 run 14: the page sat at its foot (the log) and whole swipes down never brought the question back. On the
            // iPad they start in the page's fixed head (title, tabs), above its scrolling part, so only swipes up moved it; and
            // a text field off screen has no frame to scroll by (runs 9 to 13: {inf, inf} or {0, 0, 0, 0}). The question's
            // text keeps its frame off screen: held drags inside the page put it near the top, its row's box right under it.
            if question.frame.isEmpty || question.frame.isInfinite { reveal(question) }
            bringNear(question, at: 0.1)
            var found = ownBox(under: question, in: boxes)
            if found == nil { sleep(1); bringNear(question, at: 0.05); found = ownBox(under: question, in: boxes) }
            guard let slot = found else {
                shot("project-no-box")
                XCTFail("no answer box on screen under the question (\(before) boxes; the question at \(question.frame), the page \(pageArea()))")
                break
            }
            let box = boxes.element(boundBy: slot)
            // tap until the box has the keyboard (train 3 runs 1 and 3: the first tap can land as the page settles)
            var focusTries = 0
            while !((box.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) && focusTries < 4 {
                // a box off the built rows has no frame and a coordinate tap there throws (train 4 run 9): bring its row back
                if box.frame.isInfinite || box.frame.isEmpty { bringNear(question, at: 0.1) }
                if !box.frame.isInfinite && !box.frame.isEmpty { box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                sleep(1)
                focusTries += 1
            }
            let answer = "Yes, the last three"
            app.typeText(answer)
            // a slow simulator can drop the tail of the typing (train 14 run 1 kept "Yes, the last"): type what's missing once
            // (the box is the editor's page: its words are texts in it)
            let words = app.webViews["project-answer-box"].firstMatch.staticTexts.firstMatch
            let typed = words.exists ? words.label : ""
            if !typed.contains("last three") && answer.hasPrefix(typed) && !typed.isEmpty { app.typeText(String(answer.dropFirst(typed.count))) }
            XCTAssertTrue(words.label.contains("last three"), "the typed answer isn't in the box: \(words.label)")
            // the Answer beside the box: the row puts both on one line (train 4 run 13 pressed the Answer of the question above,
            // off while its box was empty, so nothing was sent: "2 is not less than 2")
            let rowY: CGFloat = box.frame.midY
            var send: XCUIElement = answers.element(boundBy: slot)
            var gap: CGFloat = .greatestFiniteMagnitude
            for a in answers.allElementsBoundByIndex {
                let d: CGFloat = abs(a.frame.midY - rowY)
                if d < gap { gap = d; send = a }
            }
            if !send.isHittable { bringNear(send, at: 0.5) } // the keyboard can cover it
            send.tap()
            var waited = 0
            while boxes.count >= before && waited < 15 {
                sleep(1); waited += 1
                // the first tap can land while the keyboard is still moving: tap Answer again if it is still on
                if waited % 5 == 0 && boxes.count >= before && send.exists && send.isEnabled {
                    if !send.isHittable { bringNear(send, at: 0.5) }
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
        inside = "project-log"
        if phone { let filter = el("log-filter"); bringNear(filter, at: 0.4); reveal(filter); filter.tap() }
        let pages = app.buttons["Engineering notebook"].firstMatch
        if phone { _ = pages.waitForExistence(timeout: 5) } else { bringNear(pages, at: 0.4); reveal(pages) }
        XCTAssertTrue(pages.exists, "no Engineering notebook tab")
        pages.tap()
        let newEntry = el("project-notebook-new")
        _ = newEntry.waitForExistence(timeout: 5)
        // the page's own scroll (whole-app swipes don't scroll the landscape iPad's page), then swipes as before
        bringNear(newEntry, at: 0.4)
        reveal(newEntry)
        guard newEntry.exists else { return }
        newEntry.tap()
        let goal = el("notebook-goal")
        XCTAssertTrue(goal.waitForExistence(timeout: 8), "the notebook entry sheet")
        writeWords("Mount the intake on the new plate", in: "notebook-goal", app)
        shot("project-notebook-entry")
        el("notebook-save").tap()
        let added = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "project-log-entry", "Mount the intake")).firstMatch
        reveal(added)
        XCTAssertTrue(added.waitForExistence(timeout: 10), "the new notebook entry in the log")
        XCTAssertTrue(added.label.contains("engineering notebook"), "the entry's kind says Engineering notebook: \(added.label)")
        shot("project-notebook-added")
    }

    /// Every day of the iPhone's log open (the iPad's don't fold).
    func openDays() {
        guard phone else { return }
        let days = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'fold-log-'"))
        for id in days.allElementsBoundByIndex.map(\.identifier) { app.unfold(id) }
    }

    private func openPage(_ more: [String]) {
        app.launchArguments = ["-NexusTestProject", "-NexusTestSlowToast", "-NexusTestFresh", UUID().uuidString] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
        app.open(URL(string: "nexus://project/nexus")!)
        XCTAssertTrue(el(phone ? "line-stage" : "project-stage").waitForExistence(timeout: 30), "nexus://project/nexus didn't open the project's page")
        sleep(1)
    }

    /// The redrawn page (Dec 28 2026) in dark: a stage moved and put back, the brief opened and closed, a tab of the log.
    func testTheRedrawnPage() {
        openPage(["-NexusTestDark"])
        shot("project-normal-dark")
        XCTAssertTrue(app.unfold("line-stage"), "the stage line didn't open")
        // the line keeps the day each stage began
        XCTAssertTrue(el("project-stage").label.hasPrefix("Building, since "), "the stage and its day: \(el("project-stage").label)")
        let testing = el("project-step-testing")
        XCTAssertTrue(testing.isHittable, "the next stage isn't in sight")
        testing.tap()
        let moved = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Testing, since "), evaluatedWith: el("project-stage"))
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 10), .completed, "it didn't move to Testing: \(el("project-stage").label)")
        app.buttons["Undo"].firstMatch.tap()
        let back = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Building, since "), evaluatedWith: el("project-stage"))
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 10), .completed, "Undo didn't put the stage back: \(el("project-stage").label)")
        XCTAssertFalse(el("project-step-testing").label.contains(","), "Testing kept a day after Undo")

        el("project-brief-open").tap()
        XCTAssertTrue(el("detail-close").waitForExistence(timeout: 8), "the brief didn't open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "one calm place for them")).firstMatch.waitForExistence(timeout: 5), "the brief's words")
        sleep(1)
        shot("project-brief-dark")
        el("detail-close").tap()
        XCTAssertTrue(el("detail-close").waitForNonExistence(timeout: 8), "the brief didn't close")

        logShows("Problems")
        let entries = app.descendants(matching: .any).matching(identifier: "project-log-entry")
        let only = expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: entries)
        XCTAssertEqual(XCTWaiter().wait(for: [only], timeout: 8), .completed, "Problems shows \(entries.count) entries")
        XCTAssertFalse(el("decision").exists, "a decision under Problems")
        logShows("Everything")
        openDays()
        XCTAssertTrue(el("decision").waitForExistence(timeout: 8), "the brief's decision isn't in the stream")
        reveal(el("project-photo"))
        shot("project-log-dark")
    }

    /// The log's kind: a tab on the iPad, in the heading's menu on the iPhone.
    private func logShows(_ kind: String) {
        if phone {
            let filter = el("log-filter")
            reveal(filter)
            filter.tap()
        }
        let b = app.buttons[kind].firstMatch
        if phone { XCTAssertTrue(b.waitForExistence(timeout: 5), "no \(kind) in the menu") } else { reveal(b) }
        b.tap()
    }

    func testCompact() {
        openPage(["-NexusTestDark", "-NexusTestLayoutCompact"])
        shot("project-compact-dark")
    }

    func testLight() {
        openPage([])
        shot("project-normal-light")
    }

    /// A course with a goal (Dec 21: his Coursera courses moved from Projects to Courses) shows a project's stage, goal and log on
    /// its page, above its own course parts (SubjectPage.swift keepsLog; -NexusTestProject writes classes/plc-course).
    func testCourseKeepsALog() {
        app.launchArguments = ["-NexusTestProject"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            let row = el("subject-plc-course")
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 8 { app.collectionViews.firstMatch.swipeUp(velocity: .slow); swipes += 1 }
            XCTAssertTrue(row.exists, "no PLC course in Subjects")
            row.tap()
        } else {
            let sidebar = app.collectionViews.firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 30), "no sidebar")
            let row = sidebar.staticTexts["PLC course"].firstMatch
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 12 { sidebar.swipeUp(velocity: .slow); swipes += 1 }
            XCTAssertTrue(row.exists, "no PLC course in the sidebar")
            row.tap()
        }
        let standing = el("project-standing")
        XCTAssertTrue(standing.waitForExistence(timeout: 15), "the course's page has no stage")
        XCTAssertTrue(standing.label.contains("A PLC course on Coursera"), "the goal: \(standing.label)")
        XCTAssertTrue(app.unfold("fold-log"), "the course's log didn't open")
        let entry = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Week 1")).firstMatch
        reveal(entry)
        XCTAssertTrue(entry.exists, "the log's entry")
        shot("course-with-log")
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
            if sample.offered(timeout: 8) { sample.tap() }
            let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            ask.answerIfAsked()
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
