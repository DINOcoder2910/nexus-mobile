// covers: Sources/Common/TaskRow.swift, Sources/Screens/{TasksView,TaskDays,TodayView,DropBand,ShutdownSheet,WeeklyReviewSheet,WeekSkies}.swift, Sources/Study/ExamRoadView.swift, Sources/Habits/{HabitsStage,HabitsView}.swift, Sources/Time/{TimeDial,TimeStarter,TimeViews}.swift, Sources/Applications/SeasonView.swift, Sources/Ideas/BrainRows.swift, Sources/Recordings/RecordingsView.swift, Sources/Kit/{NexusList,KitControls}.swift
import XCTest

/// The compact pass of Dec 27 2026: each place it made lower, opened in the dark with one picture ("compact-ipad-tasks",
/// "compact-phone-tasks", …), how tall its panel may be, and that what is pressed is still a finger tall.
class CompactTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    override func tearDownWithError() throws { XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = (phone ? "compact-phone-" : "compact-ipad-") + name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The app on sample data in the dark, at `place` (its link's name), once `sign` is there.
    func open(_ place: String, _ more: [String] = [], until sign: String) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestDark"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCTAssertTrue(app.goStraight(to: place, until: el(sign)), "\(place) didn't open")
        sleep(2)
    }

    /// The panel's height is at most `most`, and it isn't empty.
    func low(_ id: String, _ most: CGFloat) {
        let h: CGFloat = el(id).frame.height
        print("UISTEP \(Date().timeIntervalSince1970) \(id) is \(h) tall")
        XCTAssertGreaterThan(h, 80, "\(id) is empty")
        XCTAssertLessThan(h, most, "\(id) is as tall as it was")
    }

    func finger(_ id: String) {
        XCTAssertTrue(el(id).exists, "no \(id)")
        XCTAssertGreaterThanOrEqual(el(id).frame.height, 43.5, "\(id) is lower than a finger")
    }

    func testTasksAndToday() {
        open("tasks", until: "task-days")
        shot("tasks")
        low("task-days", 145)
        let title = app.staticTexts.matching(identifier: "Tasks").allElementsBoundByIndex.map(\.frame).filter { $0.height > 20 }.map(\.minY).min() ?? 0
        XCTAssertLessThan(title, el("task-days").frame.minY, "something stands over the title")
        if !phone {
            app.tasksView("view-list")
            let row = el("task-row")
            var tries = 0
            while !(row.exists && row.isHittable) && tries < 6 { app.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(row.exists, "no rows in the list")
            shot("tasks-list")
            let tall: [CGFloat] = app.descendants(matching: .any).matching(identifier: "task-row").allElementsBoundByIndex.map(\.frame.height)
            XCTAssertLessThan(tall.min() ?? 999, 60, "no task is on one line: \(tall)")
            XCTAssertGreaterThanOrEqual(tall.min() ?? 0, 43.5, "a row is lower than a finger: \(tall)")
        }
        XCTAssertTrue(app.goStraight(to: "today", until: el("today-sum")), "Today didn't open")
        sleep(2)
        shot("today")
    }

    func testExamsAndTime() {
        open("exams", ["-NexusTestExams"], until: "road-calendar")
        shot("exams")
        // (the panel's own frame counts the sky behind it, which is far bigger: its months stand for it)
        low("road-calendar", phone ? 365 : 340)
        finger("road-paper")
        finger("road-next")
        XCTAssertTrue(app.goStraight(to: "time", until: el("time-hero")), "Time didn't open")
        // sample data may have a timer going: the dial to set is there once it is stopped
        sleep(2)
        shot("time")
        let dial = el("time-dial")
        if dial.exists {
            XCTAssertLessThan(dial.frame.height, phone ? 215 : 265, "the dial is as big as it was")
            XCTAssertGreaterThan(dial.frame.height, 170, "the dial is too small to turn")
        }
    }

    func testDropAndHabits() {
        open("drop", ["-NexusTestDrop"], until: "drop-choose")
        shot("drop")
        // (the iPhone's counts what of this device runs past the foot: 454 before)
        low("drop-band", phone ? 340 : 215)
        XCTAssertGreaterThanOrEqual(el("drop-place-Laptop").frame.minY, el("drop-band").frame.minY, "a device is cut off at the top")
        finger("drop-choose")
        open("habits", ["-NexusTestHabits"], until: "habits-today")
        shot("habits")
        // (three parts under one another on the iPhone, a hairline between, since the layout of Dec 28)
        low("habits-today", phone ? 660 : 370)
        finger("habit-press-water")
    }

    func testEveningAndWeek() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestEvening", "-NexusTestHomeNow", "21:41", "-NexusTestDark"]
        app.launch()
        XCTAssertTrue(el("shutdown-sky").waitForExistence(timeout: 60), "the evening shutdown isn't open")
        sleep(2)
        shot("shutdown")
        XCTAssertTrue(el("shutdown-title").exists, "no title on the sky")
        app.buttons["shutdown-review"].firstMatch.tap()
        XCTAssertTrue(el("review-tab-week").waitForExistence(timeout: 20), "the Weekly review didn't open")
        sleep(1)
        shot("weekly-review")
    }

    func testSeasonBrainAndRecordings() {
        open("applications", ["-NexusTestSeason"], until: "apps-season")
        shot("season")
        open("recordings", until: "rec-record")
        shot("recordings")
        el("rec-record").tap()
        XCTAssertTrue(app.buttons["rec-start-meeting"].firstMatch.waitForExistence(timeout: 5), "Record doesn't offer a meeting")
    }

    func testBrain() {
        open("ideas", ["-NexusTestBrain"], until: "ideas.input")
        let brain = app.buttons["Brain"].firstMatch
        XCTAssertTrue(brain.waitForExistence(timeout: 10), "no Brain in Ideas' switch")
        brain.tap()
        XCTAssertTrue(el("brain.show").waitForExistence(timeout: 15), "Brain didn't open")
        sleep(1)
        shot("brain")
    }
}

final class CompactPhoneTests: CompactTests {
    override class var forPhone: Bool { true }

    /// The pages whose title stands in the bar start right under it.
    func testPagesStartUnderTheBar() {
        open("guide", until: "guide-tabs")
        shot("guide")
        for place in ["courses", "inbox", "studyPage"] {
            app.navigationBars.firstMatch.buttons.firstMatch.tap()
            XCTAssertTrue(app.goStraight(to: place, until: app.navigationBars.firstMatch), "\(place) didn't open")
            sleep(3)
            shot(place)
            // (Study's first section has a name over it: its picture says it)
            if place == "studyPage" { continue }
            let bar = app.navigationBars.firstMatch.frame
            let first = app.collectionViews.firstMatch.cells.firstMatch.frame
            XCTAssertTrue(bar.height > 0 && first.height > 0, "\(place) has no bar or no list")
            XCTAssertLessThan(first.minY - bar.maxY, 30, "\(place) starts with an empty strip")
        }
    }
}
