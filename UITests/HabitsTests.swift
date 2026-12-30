// covers: Sources/Habits/*.swift, Sources/Common/CaptureSheet.swift, Sources/Screens/PhoneLauncher.swift, Sources/Intents/*.swift, Sources/Store/NexusStore.swift, NC/HabitBoard.swift, Sources/Screens/{ShutdownSheet,WeeklyReviewSheet,WeekReviewCard,PlanTools}.swift, Sources/Time/TimeViews.swift, Sources/Common/SayItSheet.swift
import XCTest
import UIKit

/// Habits and Capture anything (Dec 7 2026, the laptop's Habits screen and Capture › Sort it brought over), on sample data: a
/// starter habit added and pressed twice (2 of 8 glasses), last night's sleep logged beside the day's study, and a typed thing
/// sorted into a task and taken back with one Undo (-NexusClaudeDemo: a made-up plan, Claude never called). Screenshots are
/// "habits-…" (iPad) and "phone-habits-…" (iPhone) in the ui-check log.
class HabitsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        // the starter's test needs its habit not taken yet, also on its second try; the check-in's Claude ticks the newest habit, which has to
        // be the one the test adds, not one HabitsLookTests left in the folder
        app.launchArguments = ["-NexusClaudeDemo"] + (name.contains("testHabitsStarter") || name.contains("testCheckIn") ? ["-NexusTestNoHabits"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-habits-" : "habits-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    var field: XCUIElement { app.textFields["go-field"].firstMatch }

    /// Go anywhere (the iPhone's Find on Go, the iPad's button over the sidebar), the words typed, one row picked.
    func go(_ words: String, _ id: String) {
        app.openGoAnywhere()
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        field.tap()
        field.typeText(words)
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + words)
        b.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "the box stayed open")
        sleep(1)
    }

    /// Swipes the page up until `e` can be tapped.
    func reachDown(_ e: XCUIElement, _ why: String) {
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 10 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func waitLabel(_ e: XCUIElement, _ words: String, _ why: String) {
        let has = NSPredicate(format: "label CONTAINS %@", words)
        let x = expectation(for: has, evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 10), .completed, why + " (\(e.exists ? e.label : "not there"))")
    }

    func testHabitsStarterPressesAndSleep() {
        go("habits", "go-p-habits")
        // the first start: four rings already chosen, Drink water one of them
        let add = app.buttons["habit-starters-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "no Start with a few on an empty Habits")
        XCTAssertEqual(add.label, "Add 4")
        XCTAssertTrue(app.buttons["habit-starter-1"].firstMatch.isSelected, "Drink water isn't chosen")
        shot("start")
        add.tap()
        let press = app.buttons["habit-press-drink-water"].firstMatch
        XCTAssertTrue(press.waitForExistence(timeout: 10), "Drink water didn't become a habit")
        press.tap()
        sleep(1)
        press.tap()
        waitLabel(el("habit-sub-drink-water"), "2 of 8", "two presses are 2 of 8 glasses")
        shot("pressed")
        let log = el("habit-sleep-log")
        reachDown(log, "no Log last night")
        log.tap()
        let save = app.buttons["habit-sleep-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Log last night didn't open")
        save.tap()
        let night = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'habit-day-' AND label CONTAINS 'slept 11pm to 7am, 8h'")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: 10), "last night isn't on the clock from 11pm to 7am")
        waitLabel(log, "Change last night", "the button still says Log")
        shot("sleep")
    }

    /// The Claude field (Dec 15, the laptop's): "claude" at the end of the line, then its chip (or Tab), opens a field for Claude;
    /// only the line is sorted, and Claude gets those words with the task it made
    func testCaptureClaudeField() {
        if phone {
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), "no + on Today")
            add.tap()
        } else {
            go("capture", "go-new-task")
        }
        let words = el("capture-field")
        XCTAssertTrue(words.waitForExistence(timeout: 8), "the Capture box didn't open")
        words.tap()
        words.typeText("physics summie tomo claude")
        let chip = app.buttons["capture-claude-tab"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "“claude” at the end doesn't offer the Claude field")
        chip.tap()
        let ask = el("capture-ask-field")
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "no Claude field")
        XCTAssertFalse(((words.value as? String) ?? "").lowercased().contains("claude"), "the word stayed in the line")
        ask.tap()
        ask.typeText("add a subtask check doppler effect with Khan Academy links")
        shot("capture-claude-field")
        app.buttons["Add it"].firstMatch.tap()
        let task = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Task: ")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 15), "the line wasn't sorted into a task")
        let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "check doppler effect")).firstMatch
        XCTAssertTrue(told.waitForExistence(timeout: 10), "Claude wasn't given the words")
        shot("capture-claude-sent")
    }

    func testCaptureAnythingSortsAndUndoes() {
        // one Capture box (Dec 10 2026): the iPhone's + opens it; on the iPad, Go anywhere's Capture
        if phone {
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), "no + on Today")
            add.tap()
        } else {
            go("capture", "go-new-task")
        }
        let words = el("capture-field")
        XCTAssertTrue(words.waitForExistence(timeout: 8), "the Capture box didn't open")
        XCTAssertTrue(app.buttons["capture-photo-pick"].firstMatch.exists, "the Capture box has no photo button")
        words.tap()
        words.typeText("physics sheet by friday")
        XCTAssertTrue(el("capture-sort").waitForExistence(timeout: 5), "the line isn't sorted by Claude by default")
        shot("sortit")
        app.buttons["Add it"].firstMatch.tap()
        let task = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Task: ")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 15), "Claude's sort didn't become a task")
        shot("sortit-filed")
        // Move it (Dec 11 2026): an idea instead, with no new call to Claude
        let move = app.buttons["capture-move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5), "no Move beside the filed task")
        move.tap()
        let toIdea = app.buttons["An idea on Roadmap"].firstMatch
        XCTAssertTrue(toIdea.waitForExistence(timeout: 5), "Move has no idea choice")
        shot("sortit-move")
        toIdea.tap()
        let idea = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Idea: physics sheet")).firstMatch
        XCTAssertTrue(idea.waitForExistence(timeout: 10), "Move didn't make it an idea")
        // Not what I meant: taken back, then sorted again with what was said (the demo files those words as an idea)
        let fixIt = app.buttons["capture-fix"].firstMatch
        XCTAssertTrue(fixIt.waitForExistence(timeout: 5), "no Not what I meant")
        fixIt.tap()
        let fix = el("capture-fix-field")
        XCTAssertTrue(fix.waitForExistence(timeout: 5), "no field to say what it should do")
        writeWords("remember the physics sheet", in: "capture-fix-field", app)
        shot("sortit-fix")
        app.buttons["capture-fix-go"].firstMatch.tap()
        let again = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Idea: remember the physics sheet")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "it wasn't sorted again")
        shot("sortit-refiled")
        let undo = app.buttons["capture-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo in the Capture box")
        undo.tap()
        sleep(1)
        XCTAssertFalse(undo.exists, "Undo didn't go after taking it back")
        shot("sortit-undone")
        if phone {
            // the +'s hold menu: Photo opens the same box (on the camera, which the simulator lacks: the box opens as it is)
            app.buttons["Close"].firstMatch.tap()
            sleep(1)
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), "no + after closing the box")
            add.press(forDuration: 1.2)
            let photo = app.buttons["phone-sortit"].firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 8), "no Photo in the +'s hold menu")
            photo.tap()
            XCTAssertTrue(el("capture-field").waitForExistence(timeout: 8), "Photo didn't open the Capture box")
        }
    }
}

extension HabitsPadTests {
    /// Scrolls the scroll view that holds `inside` (a sheet's, or Today's) until `e` can be tapped.
    func reach(_ e: XCUIElement, inside: String, _ why: String) {
        let sv = app.scrollViews.containing(.any, identifier: inside).firstMatch
        var swipes = 0
        while !(e.waitForExistence(timeout: 2) && e.isHittable) && swipes < 10 {
            (sv.exists ? sv : app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch).swipeUp(velocity: .slow)
            swipes += 1
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// The evening check-in on Close the day (typed here; Talk is the microphone) writes the day up, ticks the habit Claude
    /// heard and takes it all back with Undo; the week's report card in Close the week shows the habit (-NexusClaudeDemo).
    /// It adds Stretch, not Drink water: the simulator keeps the folder between tests, and testHabitsStarterPressesAndSleep needs
    /// Drink water still a starter.
    func testCheckInAndReportCard() {
        go("habits", "go-p-habits")
        // the sample's folder has habits (More to try, under them); an emptied one has the first start's rings
        let first = app.buttons["habit-starter-7"].firstMatch
        if first.waitForExistence(timeout: 6) {
            reachDown(first, "Stretch isn't among the first start's rings")
            first.tap()
            app.buttons["habit-starters-add"].firstMatch.tap()
        } else if !app.buttons["habit-press-stretch"].firstMatch.exists {
            let starter = app.buttons.matching(identifier: "habit-starter").matching(NSPredicate(format: "label CONTAINS %@", "Stretch")).firstMatch
            reachDown(starter, "no Stretch under More to try")
            starter.tap()
        }
        XCTAssertTrue(app.buttons["habit-press-stretch"].firstMatch.waitForExistence(timeout: 10), "Stretch didn't become a habit")
        go("today", "go-p-today")
        let open = el("shutdown-open")
        // (the iPhone folds Tomorrow)
        app.unfold("fold-tomorrow")
        reach(open, inside: "today-list", "the Tomorrow card has no Close the day")
        open.tap()
        XCTAssertTrue(el("shutdown-intro").waitForExistence(timeout: 8), "Close the day didn't open")
        let start = app.buttons["checkin-start"].firstMatch
        reach(start, inside: "shutdown-intro", "no Talk it through on Close the day")
        shot("checkin-start")
        start.tap()
        let answer = el("checkin-a")
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "Check in didn't ask its first question")
        writeWords("Did the redox questions and stretched", in: "checkin-a", app)
        shot("checkin-question")
        for _ in 0..<3 {
            let next = app.buttons["checkin-next"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 5), "no Next or Skip")
            next.tap()
        }
        let finish = app.buttons["checkin-finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "no Write up my day on the last question")
        finish.tap()
        let summary = el("checkin-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "the day wasn't written up")
        let ticked = el("checkin-done").staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Stretch")).firstMatch
        XCTAssertTrue(ticked.waitForExistence(timeout: 5), "the check-in didn't tick the habit Claude heard")
        shot("checkin-done")

        // the report card, in Close the week
        app.buttons["shutdown-review"].firstMatch.tap()
        let cardTab = el("review-tab-card")
        XCTAssertTrue(cardTab.waitForExistence(timeout: 20), "Close the week didn't open")
        XCTAssertTrue(el("review-skies").waitForExistence(timeout: 20), "the week isn't read")
        cardTab.tap()
        XCTAssertTrue(el("review-sum").waitForExistence(timeout: 10), "the Report card didn't open")
        let card = el("rc-habits")
        reach(card, inside: "review-sum", "the report card has no Habits and sleep")
        XCTAssertTrue(card.staticTexts["Stretch"].firstMatch.waitForExistence(timeout: 5), "the report card doesn't list the habit")
        shot("report-card")
        // Time and grade: study time over 4 weeks beside each grade forecast (weekCard payoff, the laptop's 7oijl0)
        // (it shows once a subject has a forecast: sample data whose mastery gives none leaves it out, so a shot only when there)
        let pay = el("rc-payoff")
        if pay.waitForExistence(timeout: 8) {
            reach(pay, inside: "review-sum", "Time and grade isn't on screen")
            XCTAssertTrue(pay.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Forecast")).firstMatch.waitForExistence(timeout: 5), "Time and grade shows no forecast")
            shot("report-card-payoff")
        } else {
            print("UINOTE the report card has no Time and grade on this sample data (no forecast)")
        }
        el("review-done-button").tap()

        let undo = app.buttons["checkin-undo"].firstMatch
        reach(undo, inside: "shutdown-intro", "no Undo on the written-up day")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 8), "Undo didn't take the check-in back")
        XCTAssertTrue(app.buttons["checkin-start"].firstMatch.exists, "Talk it through is gone after Undo")
        app.buttons["Not yet"].firstMatch.tap()
    }

    /// Start studying on the Time screen: a class chip and a few words start a timer on that class
    func testStartStudyingByWords() {
        go("time", "go-p-time")
        app.skipFocusQuestion()
        let words = el("time-study-words")
        XCTAssertTrue(words.waitForExistence(timeout: 10), "nowhere to say what you are working on, on the Time screen")
        app.buttons["time-study-class"].firstMatch.tap()
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "time-study-chip-")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "no classes in the field's menu")
        chip.tap()
        words.tap()
        words.typeText("Redox past paper\n")
        let stop = app.buttons["time-stop"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 8), "Start studying didn't start a timer")
        // (the Study row under the timer, 443c25b, can fold the words into a longer label: any element that holds them stands for the timer)
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", "Redox past paper", "Redox past paper")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "the running timer isn't the words typed")
        XCTAssertFalse(app.staticTexts["not in the folder any more"].exists, "study time reads as a task that is gone")
        shot("time-study-running")
        stop.tap()
    }
}

final class HabitsPhoneTests: HabitsPadTests {
    override class var forPhone: Bool { true }
}
