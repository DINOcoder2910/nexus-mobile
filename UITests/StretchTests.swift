// covers: Sources/Calendar/{Stretches,StretchTouch,CalendarGrids,CalendarView}.swift, Sources/Screens/{PlannerView,TodayView}.swift, Sources/Common/CaptureSheet.swift, NC/{Stretches,PlannerShow}.swift
import XCTest

/// "Working on" (Dec 22 2026, the laptop's Stretches.tsx): a bar across the days he works on something. On `-NexusTestStretches` (Math
/// IA from yesterday for five days, Physics IA from in two days for eight) it plans one by tapping a day, moves one, makes one longer by
/// its end, takes that back, marks one done, takes one off and brings it back, sees them in the Calendar and on Today, and plans one
/// from the Capture box. What is saved is read from the bars' own names ("Math IA, 21 Dec to 25 Dec"). Screenshots "working-on-…".
class StretchTests: XCTestCase {
    var app = XCUIApplication()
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

    func all(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }
    func el(_ id: String) -> XCUIElement { all(id).firstMatch }

    func launch(dark: Bool) {
        app = XCUIApplication()
        // (a folder of its own: LibraryTests leaves a project called Chemistry IA in the shared one, a better match for those words)
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString] + (dark ? ["-NexusTestDark"] : []) + ["-NexusTestStretches", "-NexusTestSlowToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 8) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.element(boundBy: 0).tap() }
    }

    func go(_ place: String) {
        if phone && (place == "Calendar" || place == "Today") {
            app.footBack()
            let tab = app.tabBars.buttons[place].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "no \(place) tab")
            tab.tap()
        } else if phone {
            app.footBack()
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
            more.tap()
            let row = app.buttons[place].firstMatch
            var tries = 0
            while !row.waitForExistence(timeout: 2) && tries < 6 { app.swipeUp(); tries += 1 }
            row.tap()
        } else {
            let row = app.staticTexts[place].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
            row.tap()
        }
        sleep(2)
    }

    func view(_ name: String) {
        let menu = el("calendar-view")
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "the Calendar didn't open")
        let pick = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'calendar-view'", name)).firstMatch
        menu.tap()
        if !pick.waitForExistence(timeout: 4) { menu.tap() }
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "no \(name) in the view menu")
        pick.tap()
        sleep(2)
    }

    func span(_ name: String) {
        app.planSpan(name)
        sleep(1)
        // the iPhone has the bars behind the week's one line
        if phone && name != "Month" { app.openPlanLine() }
    }

    // MARK: the days as the app says them

    /// (its day starts at 4 in the morning: a run past midnight is still on the day before)
    let now = Date().addingTimeInterval(-4 * 3600)

    /// "25 Dec": the day `n` days from today.
    func day(_ n: Int) -> String {
        let c = Calendar(identifier: .gregorian)
        let d = c.date(byAdding: .day, value: n, to: now) ?? now
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM"
        return f.string(from: d)
    }

    /// The end of the week of the day `n` days from today, or the week after's when that day is a Sunday.
    func weekEnd(_ n: Int) -> Int {
        let c = Calendar(identifier: .gregorian)
        let d = c.date(byAdding: .day, value: n, to: now) ?? now
        let sinceSunday: Int = c.component(.weekday, from: d) - 1
        return sinceSunday == 0 ? n + 6 : n + 7 - sinceSunday
    }

    func name(_ title: String, _ from: Int, _ to: Int) -> String { "\(title), \(day(from)) to \(day(to))" }

    func bar(_ label: String) -> XCUIElement { all("stretch").matching(NSPredicate(format: "label == %@", label)).firstMatch }

    func see(_ label: String, _ why: String, _ wait: TimeInterval = 12) {
        if bar(label).waitForExistence(timeout: wait) { return }
        let there: [String] = all("stretch").allElementsBoundByIndex.map(\.label)
        // what the last fingers did, as the app heard it (StretchTouch.swift)
        let heard: String = el("stretch-days").value as? String ?? ""
        XCTFail("\(why): no “\(label)” among \(there); heard:\(heard)")
    }

    /// A place on the row of days: the column's middle, near its top.
    /// On the iPad each class has its own row of days (Dec 28's lanes): this is the one with Math IA in it, which it leaves free later on.
    func column(_ n: Int) -> XCUICoordinate {
        let math = all("stretch").matching(NSPredicate(format: "label BEGINSWITH 'Math IA,'")).firstMatch
        bring(math)
        let y: CGFloat = math.frame.midY
        let days = all("stretch-days").allElementsBoundByIndex.first { $0.frame.minY <= y && $0.frame.maxY >= y } ?? el("stretch-days")
        let each: CGFloat = days.frame.width / 7
        let x: CGFloat = each * (CGFloat(n) + 0.5)
        return days.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y - days.frame.minY))
    }

    /// Scrolls the days until a bar is clear of the heads over them and the line at their foot.
    func bring(_ bar: XCUIElement) {
        let page = app.windows.firstMatch.frame
        for _ in 0..<8 {
            guard !phone, bar.exists else { return }
            let y = bar.frame.midY
            let low = y > page.maxY - 130, high = y < 320
            if !low && !high { return }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: low ? 0.8 : 0.55))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: low ? 0.55 : 0.8)))
            sleep(1)
        }
    }

    func tapBar(_ label: String) {
        bring(bar(label))
        bar(label).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(el("stretch-title").waitForExistence(timeout: 6), "a tap on “\(label)” didn't open it")
    }

    func undo() {
        // the bar moves at once and is saved after: the message there can still be the change before's
        sleep(2)
        let b = el("toast-undo-action")
        // (its Undo comes once the change is written, behind whatever the backend is reading: seconds on CI's Macs)
        XCTAssertTrue(b.waitForExistence(timeout: 30), "no Undo on the bar")
        // the closing editor has a copy of the bar
        sleep(1)
        b.tap()
        sleep(1)
    }

    // MARK: the walk

    func planner(_ mode: String) {
        go("Planner")
        XCTAssertTrue(el("planner").waitForExistence(timeout: 15), "the Planner isn't up")
        if el("show-all").exists { el("show-all").tap(); sleep(1) }
        // (on the iPad the open bank stands over the last days, and a press on them ticks its task)
        if !phone && el("bank").exists { el("bank-toggle").tap(); sleep(1) }
        defer { if !phone && !el("bank").exists { el("bank-toggle").tap() } }
        span("Week")
        see(name("Math IA", -1, 3), "the Planner doesn't show the bar that began yesterday")
        see(name("Physics IA", 2, 9), "the Planner doesn't show the bar that runs past the week")
        shot("working-on-planner-\(mode)")

        // tap an empty day: from it to the end of its week
        column(5).tap()
        let title = el("stretch-title")
        XCTAssertTrue(title.waitForExistence(timeout: 6), "a tap on an empty day didn't open the editor")
        title.tap()
        title.typeText("Chemistry IA")
        sleep(1)
        XCTAssertEqual(el("stretch-place").label, "Chemistry HL", "its class wasn't found from the words")
        shot("working-on-editor-\(mode)")
        el("stretch-plan").tap()
        let made: String = name("Chemistry IA", 5, weekEnd(5))
        see(made, "the new one isn't planned from the day tapped to its week's end")

        // hold it and drag it a day on
        let math = bar(name("Math IA", -1, 3))
        bring(math)
        let middle = math.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let each: CGFloat = el("stretch-days").frame.width / 7
        middle.press(forDuration: 0.7, thenDragTo: middle.withOffset(CGVector(dx: each, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.4)
        see(name("Math IA", 0, 4), "a hold and a drag didn't move it a day")

        // drag its end a day on: no hold needed
        let end = column(4).withOffset(CGVector(dx: each / 2 - 10, dy: 0))
        end.press(forDuration: 0.05, thenDragTo: end.withOffset(CGVector(dx: each, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.4)
        see(name("Math IA", 0, 5), "dragging its end didn't make it a day longer")
        undo()
        see(name("Math IA", 0, 4), "Undo didn't put its end back", 30)

        // done, from its editor
        tapBar(name("Math IA", 0, 4))
        XCTAssertTrue(el("stretch-due").waitForExistence(timeout: 5), "what is due before it ends isn't said")
        el("stretch-done").tap()
        let ticked = all("stretch").matching(NSPredicate(format: "label == %@ AND value == 'done'", name("Math IA", 0, 4))).firstMatch
        XCTAssertTrue(ticked.waitForExistence(timeout: 12), "it isn't marked done")
        undo()
        XCTAssertTrue(ticked.waitForNonExistence(timeout: 30), "Undo left it done")

        // taken off, and back with Undo
        tapBar(made)
        el("stretch-remove").tap()
        XCTAssertTrue(bar(made).waitForNonExistence(timeout: 12), "it wasn't taken off")
        undo()
        see(made, "Undo didn't bring it back", 30)

        span("Month")
        see(name("Math IA", 0, 4), "the Planner's Month has no bar")
        shot("working-on-planner-month-\(mode)")
        span("Week")
    }

    func calendar(_ mode: String) {
        go("Calendar")
        view("Week")
        app.openAllDayBars()
        see(name("Math IA", 0, 4), "the Calendar's Week has no bar")
        shot("working-on-calendar-week-\(mode)")
        view("Month")
        see(name("Math IA", 0, 4), "the Calendar's Month has no bar")
        shot("working-on-calendar-month-\(mode)")
    }

    func todayAndCapture(_ mode: String) {
        go("Today")
        openAlso("working", in: app)
        // (by its days: the ids of the list and of its one row are lost under also-open, which holds nothing else)
        let row = el("working-on-when")
        XCTAssertTrue(row.waitForExistence(timeout: 12), "Today doesn't say what he is working on")
        XCTAssertTrue(el("working-on-when").label.hasPrefix("day 1 of 5, until "), "Today says “\(el("working-on-when").label)”")
        // in Also today since Dec 28 2026
        let page = app.scrollViews.matching(NSPredicate(format: "identifier != 'tabs-row'")).firstMatch
        var down = 0
        while !row.isHittable && down < 14 { page.swipeUp(velocity: .slow); down += 1 }
        XCTAssertTrue(row.isHittable, "can't reach what he is working on")
        shot("working-on-today-\(mode)")
        for _ in 0..<(down + 3) { page.swipeDown() }

        let plus = phone ? app.buttons["phone-add"].firstMatch : el("today-add")
        XCTAssertTrue(plus.waitForExistence(timeout: 8), "no + on Today")
        plus.tap()
        let field = el("capture-field")
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no Capture box")
        field.tap()
        field.typeText("work on physics ia next week")
        let says = el("capture-stretch")
        XCTAssertTrue(says.waitForExistence(timeout: 8), "the Capture box doesn't read it as days to work on something")
        XCTAssertTrue(says.label.hasPrefix("Working on: Physics IA, "), "the Capture box says “\(says.label)”")
        shot("working-on-capture-\(mode)")
        app.buttons["Add it"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Added"].firstMatch.waitForExistence(timeout: 12), "it wasn't planned")
        undo()
        XCTAssertFalse(app.alerts.firstMatch.exists, "something went wrong: \(app.alerts.firstMatch.label)")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(dark: dark)
        planner(mode)
        calendar(mode)
        todayAndCapture(mode)
    }

    func testStretchLight() { run(dark: false) }
    func testStretchDark() { run(dark: true) }
}

final class StretchPhoneTests: StretchTests {
    override class var forPhone: Bool { true }
}
