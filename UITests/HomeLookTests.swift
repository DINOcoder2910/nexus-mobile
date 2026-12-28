// covers: Sources/Screens/{HomeView,HomeNeedsYou}.swift, Sources/Screens/ClaudeAsksCard.swift, Packages/NexusCore/Sources/NexusCore/ClaudeAsks.swift, Sources/Claude/DayBriefCard.swift, Sources/Screens/RadarCard.swift
import XCTest

/// Home's look on the iPad (Dec 1 2026, "Make the Nexus UI wow"): the sky (HomeSkyTests), the day brief its two lines open,
/// a Claude's question and To confirm opened under their rows of Needs you. The screenshots ("home-look-…") are printed in the UI check log, light and dark. Skips itself on the iPhone.
final class HomeLookTests: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func run(dark: Bool) {
        let mode = dark ? "dark" : "light"
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestFresh", UUID().uuidString, "-NexusTestSchoolWeek", "-NexusTestNestedNotebooks", "-NexusTestProject", "-NexusTestRadar"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 30), "the sidebar isn't up")
        let home = app.buttons["Home"].firstMatch.exists ? app.buttons["Home"].firstMatch : app.staticTexts["Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "the sidebar has no Home")
        home.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home-sky"].firstMatch.waitForExistence(timeout: 15), "Home has no sky")
        sleep(2)
        shot("home-look-\(mode)")
        // the two lines under the greeting are the brief: pressed, the whole of it opens there
        let brief = app.descendants(matching: .any)["day-brief"].firstMatch
        XCTAssertFalse(brief.exists, "the day brief is open before it is asked for")
        app.descendants(matching: .any)["home-sum"].firstMatch.tap()
        XCTAssertTrue(brief.waitForExistence(timeout: 5), "Home has no day brief")
        sleep(1)
        shot("home-look-brief-\(mode)")
        app.descendants(matching: .any)["home-sum"].firstMatch.tap()
        XCTAssertTrue(brief.waitForNonExistence(timeout: 5), "a second press doesn't close the day brief")
        // the sample's Nexus project asked a question (-NexusTestProject adds an open one each launch, so an earlier test that
        // answered or ticked the sample's own can't hide it): it waits on Home with a field to answer it (projects.rs projAnswer)
        // its line says who asks; a tap opens what it is about and the answer field (ClaudeAsksCard.swift)
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'claude-ask-open-'")).firstMatch
        XCTAssertTrue(app.openNeed("projects", until: first), "Home shows no question from a Claude")
        let qid = String(first.identifier.dropFirst("claude-ask-open-".count))
        for _ in 0..<6 where !first.isHittable { app.swipeUp(); sleep(1) }
        for _ in 0..<6 where !first.isHittable { app.swipeDown(); sleep(1) }
        let field = app.descendants(matching: .any)["claude-ask-box-\(qid)"].firstMatch
        first.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the question didn't open")
        shot("claude-asks-\(mode)")
        for _ in 0..<6 where !field.isHittable { app.swipeUp(); sleep(1) }
        for _ in 0..<6 where !field.isHittable { app.swipeDown(); sleep(1) }
        if dark { return }
        writeWords("Yes, keep it", in: "claude-ask-box-\(qid)", app)
        shot("claude-asks-typed-\(mode)")
        app.buttons["claude-ask-send-\(qid)"].firstMatch.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "the answered question stays on Home")
        radar()
    }

    /// The homework radar's To confirm (RadarCard.swift; -NexusTestRadar leaves a teacher's mail and a class group's test as
    /// suggest.rs does): Add makes the worksheet a task, Dismiss lets the test go, and the card leaves when nothing waits
    func radar() {
        let card = app.descendants(matching: .any)["home-radar"].firstMatch
        XCTAssertTrue(app.openNeed("confirm", until: card), "Home has no To confirm")
        // one thing, one task: the mail's chemistry final is the starred task he has, so it is linked (said once) and not asked;
        // the worksheet may be the sample's Redox worksheet, so it offers Link to
        let linked = app.descendants(matching: .any)["home-radar-linked"].firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 30), "the linked final isn't said on Home")
        XCTAssertFalse(app.descendants(matching: .any)["home-radar-mail|radar2|s1"].exists, "the final is asked although it is a task he has")
        XCTAssertTrue(app.buttons["home-radar-link-mail|radar1|s1"].firstMatch.exists, "no Link to on the worksheet")
        // a step of the lab report he has: Add puts it inside that task (Dec 17)
        XCTAssertTrue(app.descendants(matching: .any)["home-radar-under-mail|radar2|s2"].firstMatch.exists, "no Goes inside on the lab report's graphs")
        let add = app.buttons["home-radar-add-mail|radar1|s1"].firstMatch
        for _ in 0..<6 where !add.isHittable { app.swipeUp(); sleep(1) }
        for _ in 0..<6 where !add.isHittable { app.swipeDown(); sleep(1) }
        XCTAssertTrue(app.descendants(matching: .any)["home-radar-whatsapp|maths|w1"].exists, "the class group's test isn't in To confirm")
        sleep(1)
        shot("home-radar-light")
        for _ in 0..<6 where !linked.isHittable { app.swipeDown(); sleep(1) }
        shot("home-radar-linked")
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 10), "the added worksheet stays in To confirm")
        let dismiss = app.buttons["home-radar-dismiss-whatsapp|maths|w1"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5), "no Dismiss on the test")
        dismiss.tap()
        // the lab report's graphs (Goes inside, Dec 17) are the card's last item: it goes when that one is let go too
        let lastOne = app.buttons["home-radar-dismiss-mail|radar2|s2"].firstMatch
        if lastOne.waitForExistence(timeout: 5) { lastOne.tap() }
        XCTAssertTrue(card.waitForNonExistence(timeout: 10), "To confirm stays with nothing in it")
    }

    func testHomeLight() { run(dark: false) }
    func testHomeDark() { run(dark: true) }
}
