// covers: Sources/Screens/{YourDay,ShutdownSheet,HomeNeedsYou,RadarCard}.swift, Sources/Screens/InviteWait.swift, @today, NC/{SharedBackend,ShutdownCarry,ExamRoom}.swift, @rustcore, NC/PlaceLink.swift
import XCTest

/// Your day on the iPad (Dec 4 2026): the morning plan, the evening shutdown and the finals' countdown on Today and Home, Needs
/// you on Home with To confirm, the shutdown and Exam dates sheets, then the morning plan kept and To confirm's Add, Undo and
/// Dismiss. `-NexusTestYourDay` (two exams, a drafted morning plan, the backend's clock at 21:30, a Schoology assignment and a WhatsApp
/// group's deadline to confirm). Light and dark; screenshots "your-day-…". Skips itself on the iPhone.
final class YourDayTests: XCTestCase {
    var app = XCUIApplication()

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

    /// Scrolls Today until `e` is on screen, down first, then back up (the finals stand under the list since Dec 23 2026).
    func bring(_ e: XCUIElement) {
        let page = app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch
        for down in [true, false] {
            var n = 0
            while !(e.exists && e.isHittable) && n < 12 {
                if down { page.swipeUp(velocity: .slow) } else { page.swipeDown(velocity: .slow) }
                n += 1
            }
        }
    }

    func sidebar(_ name: String) {
        let b = app.buttons[name].firstMatch.exists ? app.buttons[name].firstMatch : app.staticTexts[name].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10), "the sidebar has no \(name)")
        b.tap()
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        // (a class before this one can leave the simulator on its side, where the strip is under the first screen)
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolWeek", "-NexusTestYourDay", "-NexusTestLongToast"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sidebar("Today")
        XCTAssertTrue(el("morning-plan").waitForExistence(timeout: 20), "Today has no morning plan")
        XCTAssertTrue(el("morning-again").exists, "the morning plan has no Draft again")
        XCTAssertTrue(el("finals-exam").waitForExistence(timeout: 5), "Today has no finals")
        XCTAssertTrue(el("shutdown-strip").exists, "Today has no shutdown strip at 21:30")
        sleep(1)
        shot("your-day-today-\(mode)")
        // Plan revision on an exam (the laptop's): one revision block a day on its free days, then Undo
        let plan = el("final-plan")
        XCTAssertTrue(plan.exists, "the exam has no Plan revision")
        if !dark && plan.isEnabled {
            bring(plan)
            shot("your-day-finals")
            plan.tap()
            XCTAssertTrue(el("final-unplan").waitForExistence(timeout: 10), "Plan revision planned nothing (no Undo)")
            shot("your-day-plan-revision")
            el("final-unplan").tap()
            XCTAssertTrue(el("final-plan").waitForExistence(timeout: 10), "Undo lost the exam card")
        }

        sidebar("Home")
        XCTAssertTrue(el("needs-you").waitForExistence(timeout: 15), "Home has no Needs you")
        XCTAssertTrue(app.openNeed("morning", until: el("morning-plan")), "Home has no morning plan")
        sleep(1)
        shot("your-day-home-morning-\(mode)")
        // Dec 7: To confirm in Needs you, the Schoology assignment and the WhatsApp group's deadline (the hook's toConfirm)
        XCTAssertTrue(app.openNeed("confirm", until: el(addSchoology)), "Needs you has no To confirm row for Schoology's assignment")
        XCTAssertTrue(el(dismissWhatsApp).exists, "Needs you has no To confirm row for the WhatsApp group's deadline")
        XCTAssertTrue(app.staticTexts["R3.4 Redox worksheet"].firstMatch.exists, "the Schoology row doesn't show its title")
        sleep(1)
        shot("your-day-home-\(mode)")

        // in the evening the sky's first button closes the day
        app.slide(to: el("home-close-day"))
        el("home-close-day").tap()
        XCTAssertTrue(app.staticTexts["Evening shutdown"].firstMatch.waitForExistence(timeout: 10), "the shutdown didn't open")
        XCTAssertTrue(el("shutdown-done").exists, "the shutdown's sky doesn't say what was done")
        // Dec 7: a still-open row says when it is due today or tomorrow, and the one due today comes first (the hook's deadlines)
        let dueToday = el("shutdown-due-smpb")
        let dueTomorrow = el("shutdown-due-smp8")
        XCTAssertTrue(dueToday.waitForExistence(timeout: 5), "the shutdown's row due today doesn't say so")
        XCTAssertTrue(dueTomorrow.exists, "the shutdown's row due tomorrow doesn't say so")
        if dueToday.exists && dueTomorrow.exists {
            XCTAssertLessThan(dueToday.frame.minY, dueTomorrow.frame.minY, "the row due today isn't first")
        }
        sleep(1)
        shot("your-day-shutdown-\(mode)")
        app.buttons["Not yet"].firstMatch.tap()
        sleep(1)

        XCTAssertTrue(el("finals-dates").waitForExistence(timeout: 5), "the finals have no Exam dates")
        app.slide(to: el("finals-dates"))
        el("finals-dates").tap()
        let chem = el("exam-subject-chemistry-hl")
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "Exam dates has no Chemistry")
        chem.tap()
        XCTAssertTrue(el("exam-save").waitForExistence(timeout: 5), "Chemistry's exam has no Save")
        sleep(1)
        shot("your-day-exams-\(mode)")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)

        if !dark {
            let keep = el("morning-keep")
            XCTAssertTrue(app.openNeed("morning", until: keep), "the morning plan has no Keep")
            app.slide(to: keep)
            keep.tap()
            XCTAssertTrue(el("morning-kept").waitForExistence(timeout: 15), "keeping the morning plan didn't show it kept")
            XCTAssertEqual(app.buttons["needs-go-morning"].firstMatch.label, "Undo", "the kept plan's row has no Undo")
            sleep(1)
            shot("your-day-kept-\(mode)")
            let okay = el("exam-felt-okay")
            XCTAssertTrue(okay.waitForExistence(timeout: 5), "the finals don't ask how yesterday's paper went")
            app.slide(to: okay)
            okay.tap()
            let ask = el("finals-ask")
            let gone = NSPredicate(format: "exists == false")
            expectation(for: gone, evaluatedWith: ask)
            waitForExpectations(timeout: 15)

            // To confirm: Add makes the task (the row goes, Undo is offered), Undo brings the row back, Dismiss lets one go
            let add = el(addSchoology)
            XCTAssertTrue(app.openNeed("confirm", until: add), "To confirm's Add is gone")
            app.slide(to: add)
            add.tap()
            let undo = el("radar-undo")
            XCTAssertTrue(undo.waitForExistence(timeout: 15), "Add on To confirm offers no Undo")
            // (-NexusTestLongToast keeps its bar 30 s: a slow simulator used up 15 in trains 8 and 12)
            XCTAssertTrue(el(addSchoology).waitForNonExistence(timeout: 5), "Add left the Schoology row in To confirm")
            shot("your-day-confirm-added-\(mode)")
            undo.tap()
            XCTAssertTrue(el(addSchoology).waitForExistence(timeout: 15), "Undo didn't bring the Schoology row back")
            let notNow = el(dismissWhatsApp)
            XCTAssertTrue(notNow.waitForExistence(timeout: 5), "the WhatsApp row has no Dismiss")
            app.slide(to: notNow)
            notNow.tap()
            expectation(for: gone, evaluatedWith: el(dismissWhatsApp))
            waitForExpectations(timeout: 15)
        }
    }

    let addSchoology = "home-radar-add-schoology|chemistry-hl|801"
    let dismissWhatsApp = "home-radar-dismiss-whatsapp|chemclass|w1"

    /// Paper day (Dec 5 2026): Chemistry's paper today at 23:00 in Hall B leads the finals on Today with its countdown and what to
    /// bring; yesterday's paper asks how it went with a line to type. Screenshots "paper-day-…".
    func testPaperDay() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolWeek", "-NexusTestYourDay", "-NexusTestPaperDay"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        sidebar("Today")
        XCTAssertTrue(el("paper-day").waitForExistence(timeout: 20), "Today has no paper day card")
        XCTAssertTrue(el("paper-day-count").exists, "the paper day card has no countdown")
        // a school invite on it still waits on his answer (the laptop's invites.rs): said on the card, with Open in Outlook
        XCTAssertTrue(el("paper-day-invite").waitForExistence(timeout: 5), "the paper day card doesn't say the invite waits")
        XCTAssertTrue(el("exam-note").waitForExistence(timeout: 5), "the ask has no line to type")
        bring(el("exam-note"))
        writeWords("Ran out of time on 1B.", in: "exam-note", app)
        sleep(1)
        shot("paper-day-today")
        bring(el("exam-felt-okay"))
        el("exam-felt-okay").tap()
        let ask = el("finals-ask")
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: ask)
        // 30: on train 12 run 8's slow simulator each check took ~4 s and the core's examSat queued behind Today's reads
        waitForExpectations(timeout: 30)
        sidebar("Home")
        XCTAssertTrue(el("paper-day").waitForExistence(timeout: 15), "Home has no paper day card")
        sleep(1)
        shot("paper-day-home")
        // the card opens the exam's task, its room at the top (Dec 11 2026)
        el("paper-day").tap()
        XCTAssertTrue(el("panel-exam-room").waitForExistence(timeout: 8), "the exam's task has no room at the top")
        XCTAssertEqual(el("panel-exam-room").value as? String, "Hall B", "the room on the task")
        XCTAssertTrue(el("panel-exam-when").exists, "the exam's time on the task")
        sleep(1)
        shot("paper-day-task-room")
    }

    func testYourDayLight() { run(dark: false) }
    func testYourDayDark() { run(dark: true) }
}

/// The same on the iPhone: Today's morning plan, shutdown strip and finals, then the shutdown, then Home's To confirm.
/// Screenshots "phone-your-day-…".
final class YourDayPhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "iPhone only")
        continueAfterFailure = true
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

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolWeek", "-NexusTestYourDay"] + (dark ? ["-NexusTestDark"] : []) + PhoneFolds.open
        app.launch()
        let today = app.tabBars.buttons["Today"].firstMatch
        if today.waitForExistence(timeout: 30) { today.tap() }
        XCTAssertTrue(el("morning-plan").waitForExistence(timeout: 20), "Today has no morning plan")
        XCTAssertTrue(el("shutdown-strip").waitForExistence(timeout: 5), "Today has no shutdown strip at 21:30")
        sleep(1)
        // one line with Keep, which opens to what is in it
        XCTAssertLessThan(el("morning-plan").frame.height, 70, "the morning plan isn't one line")
        XCTAssertTrue(el("morning-keep").exists, "no Keep on the morning plan's line")
        shot("phone-your-day-today-\(mode)")
        el("morning-open").tap()
        XCTAssertTrue(el("morning-again").waitForExistence(timeout: 5), "the morning plan didn't open")
        shot("phone-your-day-plan-\(mode)")
        el("morning-open").tap()
        XCTAssertTrue(el("finals-exam").waitForExistence(timeout: 5), "Today has no finals")
        let strip = el("shutdown-strip")
        XCTAssertTrue(strip.isHittable, "the shutdown strip is off the screen")
        strip.tap()
        XCTAssertTrue(app.staticTexts["Evening shutdown"].firstMatch.waitForExistence(timeout: 10), "the shutdown didn't open")
        sleep(1)
        shot("phone-your-day-shutdown-\(mode)")

        // Dec 7: Home's Needs you has To confirm on the iPhone too (the hook's Schoology assignment and WhatsApp deadline)
        app.buttons["Not yet"].firstMatch.tap()
        sleep(1)
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "no Go tab")
        more.tap()
        // Go's grid makes its tiles as they scroll near (Home is in its last group): drag up until it is there
        let home = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "sidebar-Home", "Home")).firstMatch
        let row = home
        _ = app.buttons["launch-search"].waitForExistence(timeout: 10)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        XCTAssertTrue(home.waitForExistence(timeout: 5), "Go has no Home tile")
        home.tap()
        let add = el("home-radar-add-schoology|chemistry-hl|801")
        XCTAssertTrue(app.openNeed("confirm", until: add), "the iPhone's Needs you has no To confirm row")
        sleep(1)
        shot("phone-your-day-confirm-\(mode)")
    }

    func testYourDayPhoneLight() { run(dark: false) }
    func testYourDayPhoneDark() { run(dark: true) }
}
