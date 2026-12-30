// covers: Sources/Study/CourseraSection.swift, Sources/Web/CourseraBar.swift, NC/Coursera.swift, Resources/Tools/coursebench.html
import XCTest

/// Coursera on a course's page, on the iPad (this class) and the iPhone (CourseraPhoneTests), on sample data with his robotics course
/// (-NexusTestCoursera, TestHooks.swift `courseraCourse`): the outline opens at the module he is on, a tick counts and its Undo takes
/// it back, Watch opens the item in Nexus's Browser (a local page, never Coursera's: -NexusTestBrowser) with the bar over it, whose
/// tick and Next work, and the workbench opens. Needs the core with coursera.rs. Screenshots: "coursera-…", "phone-coursera-…".
class CourseraTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func reveal(_ e: XCUIElement, _ n: Int = 10) {
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < n { app.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(e.exists && e.isHittable, "not on screen: \(e)")
    }

    func value(_ e: XCUIElement, is want: String, _ why: String) {
        let ok = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: e)
        XCTAssertEqual(XCTWaiter().wait(for: [ok], timeout: 12), .completed, "\(why): \(String(describing: e.value))")
    }

    /// The course's page, from the iPad's sidebar or the iPhone's Subjects tab.
    func openCourse() {
        app.launchArguments = ["-NexusTestCoursera", "-NexusTestBrowser", "-NexusTestSlowToast"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        let list: XCUIElement, row: XCUIElement
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Subjects tab")
            tab.tap()
            list = app.collectionViews.firstMatch
            row = el("subject-plc-course")
        } else {
            list = app.collectionViews.firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 30), "no sidebar")
            row = list.staticTexts["PLC course"].firstMatch
        }
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 12 { list.swipeUp(velocity: .slow); swipes += 1 }
        XCTAssertTrue(row.exists, "no PLC course")
        row.tap()
        XCTAssertTrue(el("csr-continue").waitForExistence(timeout: 20), "no Coursera on the course's page: is this app's core built from a nexus with coursera.rs?")
    }

    func testOutlineTickAndBar() {
        openCourse()
        shot("coursera-page")
        let progress = el("csr-progress")
        XCTAssertTrue(progress.label.hasPrefix("0 of "), progress.label)

        // the module he is on is open; a tick counts, and Undo takes it back
        value(el("csr-mod-M1"), is: "open", "the module he is on")
        let first = el("csr-tick-TUDPM")
        reveal(first)
        first.tap()
        value(first, is: "ticked", "the first lecture's tick")
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "no Undo for the tick")
        shot("coursera-ticked")
        undo.tap()
        value(first, is: "not ticked", "after Undo")
        // help on a reading's ⋯
        XCTAssertTrue(el("csr-item-more-htN7x").exists, "a reading has its ⋯")

        // the item in Nexus's Browser, with the bar over it
        el("csr-item-TUDPM").tap()
        let item = el("csr-bar-item")
        XCTAssertTrue(item.waitForExistence(timeout: 20), "no Coursera bar in the Browser")
        XCTAssertTrue(item.label.contains("Welcome and Acknowledgments"), item.label)
        if phone {
            _ = app.browserTool("browser-star")
            XCTAssertFalse(el("browser-reader-btn").exists, "no Reader on a Coursera page")
            app.closeBrowserMenu()
        } else {
            XCTAssertFalse(el("browser-reader-btn").exists, "no Reader on a Coursera page")
        }
        let tick = el("csr-bar-tick")
        tick.tap()
        value(tick, is: "ticked", "the bar's tick")
        shot("coursera-bar")
        el("csr-bar-next").tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Welcome to the Specialization"), object: item)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 15), .completed, "Next opens the next item: \(item.label)")
        value(tick, is: "not ticked", "the next item")
    }

    func testWorkbenchOpens() {
        openCourse()
        // (the open module is long: folded, the rows under the outline are near)
        el("csr-mod-M1").tap()
        let bench = el("csr-bench")
        reveal(bench)
        bench.tap()
        XCTAssertTrue(app.webViews.buttons["Explain it"].firstMatch.waitForExistence(timeout: 25) || app.webViews.staticTexts["Four-bar"].firstMatch.exists, "the workbench's page")
        shot("coursera-bench")
    }
}

final class CourseraPhoneTests: CourseraTests {
    override class var forPhone: Bool { true }
}
