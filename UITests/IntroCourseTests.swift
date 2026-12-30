// covers: Sources/Learn/LearnWeb.swift, NC/IntroCourse.swift, Resources/Tools/learn.html
import XCTest

/// The 10-hour intro to physics (its folder made by -NexusTestIntro on the sample data): its row in the sidebar (iPad) or tile on Go
/// (iPhone), its page with the topics, a topic a step at a time, a question, a test, back; and no way to it where the folder isn't. Screenshots are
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

    /// anything on the page whose name holds the words: a menu's row and a tab are no buttons to XCTest
    func webAny(_ words: String) -> XCUIElement {
        app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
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

    /// how light the page is, 0 to 1: the whole of it drawn into one point
    func light() -> CGFloat {
        guard let cg = app.webViews.firstMatch.screenshot().image.cgImage else { return -1 }
        var px: [UInt8] = [0, 0, 0, 0]
        guard let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (CGFloat(px[0]) + CGFloat(px[1]) + CGFloat(px[2])) / 765
    }

    /// Continue, or Skip for now on a question
    func onward() {
        let next = app.webViews.buttons["Continue"].firstMatch
        if next.exists { next.tap() } else { app.webViews.buttons["Skip for now"].firstMatch.tap() }
        usleep(400_000)
    }

    /// in the dark, as most people have it; the test below is the light one
    func testCourse() {
        launch(["-NexusTestIntro", "-NexusClaudeDemo", "-NexusTestDark"])
        openCourse()
        // (a second try finds the course where the first left it: Carry on)
        let start = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Start' OR label CONTAINS[c] 'Carry on'")).firstMatch
        // (the first web page on a cold simulator: XCTest took over 40 s to see what was on the screen, run 52398828081)
        XCTAssertTrue(start.waitForExistence(timeout: 90), "the course has nothing to start")
        XCTAssertTrue(webText("How things move").exists, "the topics are not there")
        // the app has the one bar: the page's menu is its button
        XCTAssertTrue(el("tool-more").waitForExistence(timeout: 10), "no menu in the app's bar")
        sleep(1)
        shot("top")
        // (on the iPhone the page stood white in a dark app: it was told of the dark before it could listen)
        XCTAssertLessThan(light(), 0.4, "the course is light in a dark app")
        start.tap()

        // a step at a time; the way back is the app's
        XCTAssertTrue(app.webViews.buttons["Continue"].firstMatch.waitForExistence(timeout: 20), "the topic didn't open on a step")
        XCTAssertTrue(el("tool-up").waitForExistence(timeout: 10), "no way back to the course in the app's bar")
        XCTAssertFalse(webText("A suggested week").exists)
        // the topic's name has room beside a short way back, and the iPhone's + is not over Continue
        XCTAssertEqual(el("tool-up").label, "Course")
        XCTAssertTrue(app.navigationBars["Describing motion"].exists || app.navigationBars.staticTexts["Describing motion"].exists, "the bar doesn't say which topic this is")
        XCTAssertFalse(app.buttons["phone-add"].firstMatch.exists, "the + is over Continue")
        sleep(1)
        shot("step")
        el("tool-more").tap()
        XCTAssertTrue(webAny("Everything on one page").waitForExistence(timeout: 10), "the step's menu didn't open")
        shot("menu")
        app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.75)).tap()
        sleep(1)

        // on to the car's simulation: what moves it is under its picture on the iPhone
        let play = app.webViews.buttons["Play"].firstMatch, page = app.webViews.firstMatch
        var n = 0
        while !play.exists && n < 30 { onward(); n += 1 }
        XCTAssertTrue(play.exists, "no simulation in the topic")
        // a finger on the picture itself scrolls the page
        // (on the iPhone the picture is above Play and the slider beside it, which keeps a finger that starts on it)
        let was = play.frame.minY
        let from = phone ? play.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 180, dy: -150))
            : page.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.62))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)))
        sleep(1)
        XCTAssertLessThan(play.frame.minY, was - 40, "a swipe on the simulation doesn't scroll")
        shot("simulation")

        // a question, answered by touch
        let first = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Question 1")).firstMatch
        n = 0
        while !first.exists && n < 8 { onward(); n += 1 }
        XCTAssertTrue(first.exists, "no questions after the simulation")
        shot("question")
        webAny("11 m and 5 m").tap()
        XCTAssertTrue(app.webViews.buttons["Continue"].firstMatch.waitForExistence(timeout: 10), "an answer isn't taken")
        sleep(1)
        shot("answered")

        // back to the course, which goes on from here
        el("tool-up").tap()
        XCTAssertTrue(webButton("Carry on").waitForExistence(timeout: 15), "the course doesn't carry on where it was left")
        XCTAssertFalse(el("tool-up").exists, "the course's page has a way back to itself")
        sleep(1)
        shot("carry-on")
        webAny("My record").tap()
        sleep(1)
        shot("record")
    }

    /// a test: the clock, Pause and Hand it in are all in the window
    func testATest() {
        launch(["-NexusTestIntro", "-NexusClaudeDemo"])
        openCourse()
        let row = webButton("Test 1"), page = app.webViews.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 90), "no first test")
        sleep(1)
        shot("top-light")
        var n = 0
        while !row.isHittable && n < 6 { page.swipeUp(); n += 1 }
        row.tap()
        let start = webButton("Start")
        XCTAssertTrue(start.waitForExistence(timeout: 20), "the test didn't open")
        start.tap()
        let hand = webButton("Hand it in")
        XCTAssertTrue(hand.waitForExistence(timeout: 20), "the test didn't start")
        XCTAssertLessThanOrEqual(hand.frame.maxX, app.frame.maxX, "Hand it in runs off the side")
        sleep(1)
        shot("test")
    }

    /// (after the others, by name: it also leaves the sample data as the other tests know it)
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
