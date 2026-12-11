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
        XCTAssertTrue(link.isHittable, "Settings › Usage has no Where every token went")
        link.tap()
        let today = app.descendants(matching: .any)["tokens.fig.today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "Token use didn't show its totals")
        XCTAssertTrue(app.descendants(matching: .any)["tokens.plan"].firstMatch.exists, "the plan's week")
        let chats = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'tokens.source' AND label CONTAINS 'only the plan %'")).firstMatch
        XCTAssertTrue(chats.exists, "claude.ai chats are said to show only the plan %")
        shot("tokens-ipad-overview-light")
        // an area opens its jobs, a job its runs, a run its models
        let area = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Building Nexus'")).firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 5), "no Building Nexus area")
        area.tap()
        let job = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Fix Safari export'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 5), "the area's job isn't listed")
        job.tap()
        XCTAssertTrue(app.staticTexts["claude/project-thread-abc123"].firstMatch.waitForExistence(timeout: 10), "the job's branch")
        let run = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Fix the Safari export button'")).firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5), "the job's run")
        shot("tokens-ipad-job-light")
        run.tap()
        XCTAssertTrue(app.staticTexts["opus-5-5"].firstMatch.waitForExistence(timeout: 10), "the run's model")
        XCTAssertTrue(app.staticTexts["212"].firstMatch.exists, "the run's turns")
        shot("tokens-ipad-run-light")
    }

    func testTokenUsePhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        app.launchArguments = ["-NexusTestIdeas"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        let more = app.tabBars.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no More tab")
        // (the sample data lands on Today a moment after the tap and takes the app back from More: ParityPhoneTests)
        _ = app.descendants(matching: .any)["today-list"].waitForExistence(timeout: 20)
        sleep(1)
        more.tap()
        let settings = app.buttons["Settings"].firstMatch
        var tries = 0
        while !settings.waitForExistence(timeout: 2) && tries < 8 {
            if !more.isSelected { more.tap() } else { app.swipeUp() }
            tries += 1
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings in More")
        settings.tap()
        let link = app.buttons["usage.tokens"].firstMatch
        _ = link.waitForExistence(timeout: 10)
        for _ in 0..<18 where !(link.exists && link.isHittable) { app.swipeUp() }
        XCTAssertTrue(link.isHittable, "Settings › Usage has no Where every token went")
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tokens.fig.today"].firstMatch.waitForExistence(timeout: 10), "Token use didn't show its totals")
        shot("tokens-iphone-overview-light")
    }
}
