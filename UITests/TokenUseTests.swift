// covers: Sources/Claude/TokenUse*.swift, Sources/Claude/UsageSettings.swift, NC/TokenUse.swift
import XCTest

/// Token use (Sources/Claude/TokenUseView.swift): Settings › Usage › Where every token went on the UI check's layer files
/// (-NexusTestIdeas: TokenUseView.seed, made by the laptop's own rollup), then an area, a job and a run. Screenshots "tokens-…".
final class TokenUseTests: XCTestCase {
    var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Taps an element in a list, first dragging it up under the page's bar when it sits low (a row cut by the screen's foot is
    /// "hittable", but a tap at its middle lands off screen).
    func tapUp(_ e: XCUIElement, bar: String) {
        let b = app.navigationBars[bar].firstMatch
        let foot = app.windows.firstMatch.frame.maxY
        if b.exists && e.frame.maxY > foot - 120 {
            e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4)))
            sleep(1)
        }
        e.tap()
    }

    func testTokenUseIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestIdeas"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "no Settings icon at the sidebar's foot")
        settings.tap()
        let link = app.buttons["usage.tokens"].firstMatch
        _ = link.waitForExistence(timeout: 10)
        for _ in 0..<14 where !(link.exists && link.isHittable) { app.swipeUp() }
        XCTAssertTrue(link.exists, "Settings › Usage has no Where every token went")
        // isHittable is true for a row cut by the screen's foot, and a tap at its middle then lands off screen (Dec 11, first run):
        // drag it up under the Settings bar first, taking both points from elements
        let settingsBar = app.navigationBars["Settings"].firstMatch
        if settingsBar.exists {
            link.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: settingsBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4)))
            sleep(1)
        }
        link.tap()
        XCTAssertTrue(app.navigationBars["Token use"].firstMatch.waitForExistence(timeout: 10), "Where every token went didn't open Token use")
        let any = app.descendants(matching: .any)
        let today = any.matching(NSPredicate(format: "identifier == 'tokens.fig.today' OR label BEGINSWITH 'Today,'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "Token use didn't show its totals")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Plan this week'")).firstMatch.exists, "the plan's week")
        let chats = any.matching(NSPredicate(format: "label CONTAINS 'only the plan %'")).firstMatch
        XCTAssertTrue(chats.exists, "claude.ai chats are said to show only the plan %")
        shot("tokens-ipad-overview-light")
        // an area opens its jobs, a job its runs, a run its models
        // the areas sit below the sources, off screen (a List keeps rows off screen out of the tree): drag the sources up under the
        // bar, then the Areas picker, taking both points from elements
        let bar = app.navigationBars["Token use"].firstMatch
        let area = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Building Nexus'")).firstMatch
        for _ in 0..<4 where !(area.exists && area.frame.maxY < app.windows.firstMatch.frame.maxY - 120) {
            let picker = app.buttons["Areas"].firstMatch
            let lastSource: XCUIElement = any.matching(NSPredicate(format: "identifier == 'tokens.source'")).allElementsBoundByIndex.last ?? chats
            let pickerLow: Bool = picker.exists && picker.frame.minY > bar.frame.maxY + 60
            let from: XCUIElement = pickerLow ? picker : lastSource
            from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.5)))
            sleep(1)
        }
        XCTAssertTrue(area.waitForExistence(timeout: 5), "no Building Nexus area")
        tapUp(area, bar: "Token use")
        let job = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fix Safari export'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 5), "the area's job isn't listed")
        tapUp(job, bar: "Token use")
        XCTAssertTrue(app.staticTexts["claude/project-thread-abc123"].firstMatch.waitForExistence(timeout: 10), "the job's branch")
        let run = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fix the Safari export button'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5), "the job's run")
        shot("tokens-ipad-job-light")
        tapUp(run, bar: "Fix Safari export")
        XCTAssertTrue(app.staticTexts["opus-5-5"].firstMatch.waitForExistence(timeout: 10), "the run's model")
        XCTAssertTrue(app.staticTexts["212"].firstMatch.exists, "the run's turns")
        shot("tokens-ipad-run-light")
    }
}
