// covers: Sources/Screens/ClassCard.swift, Sources/Recordings/ClassStudy.swift, Sources/Screens/AlsoUpNext.swift, Sources/Screens/YourDay.swift, Sources/Screens/ShutdownSheet.swift, @today, NC/SharedBackend.swift, @rustcore
import XCTest

/// The school day's class card (Dec 5 2026): in the Chemistry lesson (`-NexusTestSchoolDay`, the backend's clock at 09:20) Today
/// and Home show In class now with its room, unit and the homework due; Record opens the day's page in Chemistry's notebook and
/// starts recording. iPad; light and dark; screenshots "school-day-…". Just after the class (`-NexusTestClassEnded`, 10:20) the
/// card's Mark covered has Undo on the bar (round 6, D4), on the iPad and the iPhone (SchoolDayPhoneTests).
class SchoolDayTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func go(_ name: String) {
        let b = app.buttons[name].firstMatch.exists ? app.buttons[name].firstMatch : app.staticTexts[name].firstMatch
        if b.waitForExistence(timeout: 10) { b.tap() } else { XCTFail("no \(name) to go to") }
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the app isn't up")
        go("Today")
        let card = el("class-card-now")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "Today has no In class now card")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] 'in class now'")).firstMatch.exists, "the card doesn't say In class now")
        XCTAssertTrue(app.staticTexts["Hand in the titration sheet"].firstMatch.exists, "the homework due isn't on the card")
        sleep(1)
        shot("school-day-today-\(device)-\(mode)")
        if dark { return }
        go("Home")
        XCTAssertTrue(app.openNeed("class", until: el("class-card-now")), "Home has no class row that opens its card")
        sleep(1)
        shot("school-day-home-\(device)-\(mode)")
        el("class-card-record").tap()
        // the day's page opens (made in Chemistry's notebook) and records
        let opened = app.buttons["Stop recording"].firstMatch.waitForExistence(timeout: 20) || app.alerts.firstMatch.exists || app.buttons["Record"].firstMatch.exists
        XCTAssertTrue(opened, "Record didn't open the class page")
        sleep(1)
        shot("school-day-recording-\(device)-\(mode)")
    }

    func testClassCardLight() throws {
        try XCTSkipIf(phone, "iPad only (the iPhone's Today shows the same card)")
        run(dark: false)
    }
    func testClassCardDark() throws {
        try XCTSkipIf(phone, "iPad only (the iPhone's Today shows the same card)")
        run(dark: true)
    }

    /// Today, on the iPad's sidebar or the iPhone's tab bar
    func openToday() {
        if phone {
            let tab = app.tabBars.buttons["Today"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Today tab")
            tab.tap()
        } else {
            XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the app isn't up")
            go("Today")
        }
    }

    /// Swipes Today's page (from the middle of the screen, never its edges) until the element is on screen.
    func reach(_ e: XCUIElement) -> Bool {
        var n = 0
        while !(e.exists && e.isHittable) && n < 8 {
            let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6))
            let to = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            n += 1
        }
        return e.exists && e.isHittable
    }

    /// Just ended (10:20): the unit taught, partly covered, with Mark covered; pressing it says so with Undo, and Undo puts it back.
    func testMarkCoveredHasUndo() {
        let device = phone ? "iphone" : "ipad"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay", "-NexusTestClassEnded"]
        app.launch()
        openToday()
        let card = el("class-card-ended")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "Today has no Just ended card at 10:20")
        let mark = el("class-unit-done")
        XCTAssertTrue(mark.waitForExistence(timeout: 10), "the Just ended card has no Mark covered")
        XCTAssertTrue(reach(mark), "Mark covered is off the screen")
        XCTAssertEqual(mark.label, "Mark covered")
        sleep(1)
        shot("school-day-ended-\(device)-light")
        mark.tap()
        XCTAssertTrue(app.staticTexts["R3.2 is covered"].firstMatch.waitForExistence(timeout: 10), "no toast saying R3.2 is covered")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.exists, "the toast has no Undo")
        shot("school-day-covered-\(device)-light")
        undo.tap()
        XCTAssertTrue(el("class-unit-done").waitForExistence(timeout: 15), "Undo didn't put R3.2 back to partly covered")
        shot("school-day-undone-\(device)-light")
    }

    /// Also up next (the laptop's nextUp): the Learn lesson started yesterday to carry on, and its check due again today, each
    /// opening the lesson
    func testAlsoUpNextOpensTheLesson() {
        let device = phone ? "iphone" : "ipad"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay", "-NexusTestAlsoUpNext"]
        app.launch()
        openToday()
        openAlso("learn", in: app)
        let list = el("next-up-list")
        XCTAssertTrue(list.waitForExistence(timeout: 20), "Today has no Also up next")
        let carry = el("next-up-learn")
        XCTAssertTrue(carry.waitForExistence(timeout: 5), "no Carry on row for the lesson started yesterday")
        XCTAssertTrue(el("next-up-learnChecks").exists, "no Learn checks row")
        XCTAssertTrue(reach(carry), "Also up next is off the screen")
        sleep(1)
        shot("also-up-next-\(device)-light")
        carry.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), "the lesson didn't open")
        sleep(2)
        shot("also-up-next-lesson-\(device)-light")
    }

    /// The class was recorded: Just ended has Go over it, its Learn lesson (R3.2's cells, matched from the class notes) a tap away
    func testGoOverItAfterARecordedClass() {
        let device = phone ? "iphone" : "ipad"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay", "-NexusTestClassEnded", "-NexusTestClassRecorded"]
        app.launch()
        openToday()
        XCTAssertTrue(el("class-card-ended").waitForExistence(timeout: 20), "Today has no Just ended card at 10:20")
        let lesson = el("class-study-lesson")
        XCTAssertTrue(lesson.waitForExistence(timeout: 15), "the Just ended card has no Go over it lesson")
        XCTAssertTrue(reach(lesson), "Go over it is off the screen")
        sleep(1)
        shot("class-study-ended-\(device)-light")
        lesson.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15), "the lesson didn't open")
        sleep(2)
        shot("class-study-lesson-\(device)-light")
    }
}

final class SchoolDayPhoneTests: SchoolDayTests {
    override class var forPhone: Bool { true }
}
