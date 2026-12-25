// covers: Sources/Learn/LearnWeb.swift, NC/IntroCourse.swift, Resources/Tools/learn.html
import XCTest

/// The 10-hour intro to physics (its folder made by -NexusTestIntro on the sample data): its row in the sidebar (iPad) or tile on Go
/// (iPhone), its page with the week and the topics, a lesson, back; and no way to it where the folder isn't. Screenshots are
/// "intro-…" (iPad) and "phone-intro-…" (iPhone).
class IntroCoursePadTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-intro-" : "intro-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func webButton(_ words: String) -> XCUIElement {
        app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
    }

    func webText(_ words: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
    }

    func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 30), "Today isn't up")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    /// Go, on the iPhone (the iPad has the sidebar beside every screen)
    func openGo() {
        guard phone else { return }
        app.open(URL(string: "nexus://go")!)
        XCTAssertTrue(el("sidebar-Tasks").waitForExistence(timeout: 15), "nexus://go didn't open Go")
    }

    func openCourse() {
        openGo()
        if phone {
            let tile = el("sidebar-physics10")
            var n = 0
            while !(tile.exists && tile.isHittable) && n < 6 { app.swipeUp(); n += 1 }
            XCTAssertTrue(tile.exists, "Go has no tile for the course")
            sleep(1)
            shot("go")
            tile.tap()
        } else {
            tapSidebarRow("sidebar-physics10", in: app)
        }
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "the course's page didn't open")
    }

    func testCourse() {
        launch(["-NexusTestIntro", "-NexusClaudeDemo"])
        openCourse()
        XCTAssertTrue(webText("A suggested week").waitForExistence(timeout: 40), "the course has no suggested week")
        XCTAssertTrue(webText("topics done").exists, "the page says how far")
        sleep(1)
        shot("top")

        let page = app.webViews.firstMatch
        let topics = app.webViews.staticTexts["Topics"].firstMatch
        var n = 0
        while !topics.isHittable && n < 8 { page.swipeUp(); n += 1 }
        page.swipeUp()
        sleep(1)
        shot("topics")
        n = 0
        let start = webButton("Start")
        while !start.isHittable && n < 12 { page.swipeDown(); n += 1 }
        XCTAssertTrue(start.isHittable, "no Start button")
        start.tap()
        XCTAssertTrue(webButton("notes").waitForExistence(timeout: 20), "the lesson didn't open")
        XCTAssertTrue(webText("By the end of this topic").waitForExistence(timeout: 20), "the lesson doesn't open on its words")
        sleep(2)
        shot("lesson")
        page.swipeUp()
        sleep(1)
        shot("lesson-down")
    }

    /// (after testCourse, by name: it also leaves the sample data as the other tests know it)
    func testNotThereWithoutItsFolder() {
        launch(["-NexusTestNoIntro"])
        openGo()
        sleep(2)
        XCTAssertFalse(el("sidebar-physics10").exists, "the course shows where it isn't in use")
    }
}

final class IntroCoursePhoneTests: IntroCoursePadTests {
    override class var forPhone: Bool { true }
}
