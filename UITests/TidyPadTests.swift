// covers: Sources/Screens/{TidyView,TasksView}.swift, Sources/Ideas/{IdeasView,IdeasModel}.swift
import XCTest

/// Tidy up on the iPad (Dec 10 2026, the laptop's Tidy.tsx; backend tidy.rs): a review, never a sort. On Tasks (-NexusTestTidy:
/// TidyView.write adds the Physics HW sheet a second time and a quiz whose day went by) it suggests the merge and the tick, Merge
/// with Undo on the bar; on Roadmap (with -NexusTestRoadmap, IdeasModel.roadmapAsks adds the phone-remote ask twice) the same ask
/// twice. Screenshots "pad-tidy-…" are printed in the UI check log. Skips itself on the iPhone.
final class TidyPadTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestTidy"] + extra
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) {
            sample.tap()
            if sample.offered(timeout: 3) { sample.tap() }
        }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
    }

    func testTidyUpTasks() {
        launch([])
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "Today isn't up")
        let row = app.staticTexts["Tasks"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the sidebar isn't up")
        row.tap()
        XCTAssertTrue(el("tasks-more").waitForExistence(timeout: 15), "no ⋯ on Tasks")
        el("tasks-more").tap()
        let tidy = app.buttons["Tidy up"].firstMatch
        XCTAssertTrue(tidy.waitForExistence(timeout: 5), "no Tidy up on Tasks")
        tidy.tap()
        let twice = el("tidy-row-duplicate")
        XCTAssertTrue(twice.waitForExistence(timeout: 20), "Tidy up doesn't name the Physics HW sheet twice")
        XCTAssertTrue(el("tidy-row-done").waitForExistence(timeout: 5), "Tidy up doesn't offer to tick off the quiz whose day went by")
        shot("pad-tidy-tasks")
        twice.buttons["tidy-accept"].firstMatch.tap()
        // the Undo bar goes after a few seconds: tap it first, then look (docs/ci-lessons.md, the Look-alikes test)
        // two bars carry the toast: the window's, under the sheet (a tap there lands outside the sheet and closes it), and the
        // sheet's own, later in the tree: take the last one (train 12 runs 5 and 9 tapped the first)
        XCTAssertTrue(el("tidy-undo").waitForExistence(timeout: 4), "no Undo bar after Merge")
        let bars = app.descendants(matching: .any).matching(identifier: "tidy-undo")
        let undo = bars.element(boundBy: max(0, bars.count - 1))
        shot("pad-tidy-merged")
        undo.tap()
        let close = el("tidy-close")
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Undo closed Tidy up (the bar it tapped was under the sheet)")
        close.tap()
    }

    func testTidyUpRoadmap() {
        launch(["-NexusTestIdeas", "-NexusTestRoadmap"])
        let side = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 20), "no Ideas in the sidebar")
        side.tap()
        let more = app.buttons["ideas.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no ⋯ on Roadmap")
        more.tap()
        let tidy = el("ideas-tidy")
        XCTAssertTrue(tidy.waitForExistence(timeout: 5), "no Tidy up under ⋯")
        tidy.tap()
        let twice = el("tidy-row-duplicate")
        XCTAssertTrue(twice.waitForExistence(timeout: 20), "Tidy up doesn't name the phone-remote ask twice")
        shot("pad-tidy-roadmap")
        el("tidy-close").tap()
    }
}
