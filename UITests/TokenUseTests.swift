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
        if sample.offered(timeout: 10) { sample.tap() }
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "no Settings icon at the sidebar's foot")
        settings.tap()
        app.openSettingsSection("usage")
        let link = app.buttons["usage.tokens"].firstMatch
        _ = link.waitForExistence(timeout: 10)
        // clear of the foot: a drag that starts on the screen's bottom edge leaves the app for the app switcher
        for _ in 0..<14 where !(link.exists && link.isHittable && link.frame.maxY < app.frame.height - 80) { app.swipeUp() }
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
        // the live view on top (live.json, seeded as the G14 writes it): % now, burn, when it runs out
        XCTAssertTrue(any.matching(NSPredicate(format: "identifier == 'tokens.live.pct' OR label BEGINSWITH 'Plan this week, 30.0%'")).firstMatch.exists, "the live view's plan %")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Burning now'")).firstMatch.exists, "how fast it burns")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Runs out'")).firstMatch.exists, "when it runs out")
        shot("tokens-ipad-overview-light")
        // an area opens its jobs, a job its runs, a run its models (a LabeledContent row is one element, "Branch, claude/…": match by
        // what the label holds)
        // the breakdown comes under the live view and the totals (Where it comes from is below it): up a little until its areas show
        let area = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Building Nexus'")).firstMatch
        for _ in 0..<3 where !(area.waitForExistence(timeout: 2) && area.isHittable) { app.swipeUp() }
        XCTAssertTrue(area.waitForExistence(timeout: 5), "no Building Nexus area")
        tapUp(area, bar: "Token use")
        let job = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fix Safari export'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 5), "the area's job isn't listed")
        tapUp(job, bar: "Token use")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'claude/project-thread-abc123'")).firstMatch.waitForExistence(timeout: 10), "the job's branch")
        let run = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fix the Safari export button'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5), "the job's run")
        shot("tokens-ipad-job-light")
        tapUp(run, bar: "Fix Safari export")
        XCTAssertTrue(any.matching(NSPredicate(format: "label BEGINSWITH 'opus-5-5'")).firstMatch.waitForExistence(timeout: 10), "the run's model")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS '212'")).firstMatch.exists, "the run's turns")
        shot("tokens-ipad-run-light")
    }
}
