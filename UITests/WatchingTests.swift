// covers: Sources/Web/WatchTab.swift, Sources/Web/WatchViews.swift, Sources/Web/WatchTestSite.swift, Sources/Web/BrowserView.swift, Sources/Shell/NexusTabs.swift, NC/Watching.swift, Resources/Watch/**
import XCTest
import UIKit

/// Watching mode in the Browser (Dec 24 2026), on the iPad (this class) and the iPhone (WatchingPhoneTests), on a made-up show site
/// whose every tap asks for an advert (-NexusTestWatch, WatchTestSite): turned on for the open page it goes on where he was, an
/// advert is stopped and counted while the page's own button works and no tab opens, a stopped page opens in one tap, Next, the
/// episode's end, Done, and Continue watching on the start page. "watching-…" screenshots are in ui-check's log.
class WatchingTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func testWatching() { flow(dark: false) }
    func testWatchingDark() { flow(dark: true) }

    func flow(dark: Bool) {
        let tag = dark ? "dark" : "light"
        launch(dark: dark)
        openBrowser()

        // the show's page, as any page: no mode until he turns it on
        let address = el("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        app.typeAddress("https://shows.test/watch/sky-harbour-2/episode-3/\n")
        let server = app.webViews.buttons["Server 2"].firstMatch
        XCTAssertTrue(server.waitForExistence(timeout: 20), "the show's page didn't open")
        XCTAssertFalse(el("watch-show").exists, "the mode is on without being asked for")
        if phone {
            el("browser-menu").tap()
            press(el("browser-watch-menu"), "no Watching mode in the menu")
        } else {
            press(el("browser-watch"), "no Watching mode button in the bar")
        }

        // one bar: the show, and where he was in it (the saved place, 12:40)
        XCTAssertTrue(waitLabel(el("watch-show"), "Sky Harbour Season 2", 20), "the bar doesn't say the show")
        XCTAssertTrue(waitLabel(el("watch-line"), "Episode 3 · 12:40 of 24:00", 20), "the episode didn't go on where he was: \(el("watch-line").label)")
        XCTAssertFalse(el("browser-address").exists, "the address bar is still there: two bars")
        shot("watching-bar-\(tag)")

        // a tap that asks for an advert: the page's own button works, the advert is stopped, nothing opens
        let tabs = tabCount
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        server.tap()
        XCTAssertTrue(waitLabel(el("watch-just-stopped"), "ads.test", 5), "the bar doesn't say what was stopped")
        shot("watching-stopped-\(tag)")
        XCTAssertTrue(app.webViews.buttons["Server 2 on"].firstMatch.waitForExistence(timeout: 5), "the page's own button did nothing")
        XCTAssertEqual(tabCount, tabs, "a tab opened")

        // the page itself trying to turn into another: it stays
        app.webViews.buttons["Leave the show"].firstMatch.tap()
        XCTAssertTrue(waitLabel(el("watch-just-stopped"), "moved.test", 5), "leaving the show wasn't stopped")
        XCTAssertTrue(waitLabel(el("watch-line"), "Episode 3", 10), "the show's page went")
        XCTAssertTrue(app.webViews.buttons["Leave the show"].firstMatch.exists, "the show's page went")

        if !phone {
            // a stopped page he wants: a new tab, and the show still in its own
            let stopped = el("watch-stopped")
            XCTAssertTrue(waitLabel(stopped, "stopped", 10), "no counter")
            stopped.tap()
            press(app.buttons["Open moved.test"].firstMatch, "the stopped page isn't in the list")
            XCTAssertTrue(app.webViews.staticTexts["A page on moved.test"].firstMatch.waitForExistence(timeout: 15), "the stopped page didn't open")
            XCTAssertEqual(tabCount, tabs + 1, "it opened in a tab of its own")
            // (the show is the last tab there was: the Browser opens beside the screen he was on)
            press(el("tab-\(tabs - 1)"), "no tab to go back to")
            XCTAssertTrue(waitLabel(el("watch-line"), "Episode 3", 15), "the show isn't where it was")
        }

        // the next episode, the player alone, and the end of an episode
        press(el("watch-next"), "no Next episode")
        XCTAssertTrue(waitLabel(el("watch-line"), "Episode 4 · 0:00 of 24:00", 20), "Next didn't go to episode 4: \(el("watch-line").label)")
        el("watch-big").tap()
        XCTAssertTrue(waitLabel(el("watch-big"), "Whole page", 5), "Big player isn't on")
        sleep(1)
        shot("watching-big-\(tag)")
        el("watch-big").tap()
        press(app.webViews.buttons["To the end"].firstMatch, "the page didn't come back from Big player")
        XCTAssertTrue(waitLabel(el("watch-next-in"), "Episode 5 in", 5), "nothing says the next episode starts")
        // nothing of the app's own lies over Stay (the + on the iPhone, the feedback button on the iPad: Dec 26 2026)
        for id in ["phone-add", "feedback-button"] {
            let over = app.buttons[id].firstMatch
            if over.exists { XCTAssertFalse(over.frame.intersects(el("watch-stay").frame), "\(id) covers Stay") }
        }
        shot("watching-next-\(tag)")
        press(el("watch-play-now"), "no Play now")
        XCTAssertTrue(waitLabel(el("watch-line"), "Episode 5", 20), "Play now didn't go to episode 5")
        press(app.webViews.buttons["To the end"].firstMatch, "episode 5 has no page")
        press(el("watch-stay"), "no Stay")
        XCTAssertTrue(gone(el("watch-next-in")), "Stay didn't put the card away")

        // Done: the page stays, in an ordinary tab
        if phone {
            el("watch-more").tap()
            press(app.buttons["Done watching"].firstMatch, "no Done in the menu")
        } else {
            el("watch-done").tap()
        }
        XCTAssertTrue(el("browser-address").waitForExistence(timeout: 10), "Done didn't bring the address bar back")
        XCTAssertTrue(app.webViews.buttons["Server 2"].firstMatch.waitForExistence(timeout: 15), "the page went with the mode")

        // the start page: Continue watching, where he is now (episode 5 is over, so 6)
        app.browserTool("browser-start").tap()
        let card = app.buttons.matching(identifier: "browser-watching-card").firstMatch
        find(card)
        XCTAssertTrue(waitLabel(card, "Sky Harbour Season 2, Episode 6 next", 10), "the show isn't first, at its next episode: \(card.label)")
        shot("watching-continue-\(tag)")
        card.tap()
        XCTAssertTrue(waitLabel(el("watch-line"), "Episode 6", 20), "the card didn't open the next episode with the mode on")

        if phone {
            // a stopped page opens in a tab of its own, in one tap, from the bar; the show is where it was in its tab
            app.webViews.buttons["Leave the show"].firstMatch.tap()
            XCTAssertTrue(waitLabel(el("watch-just-stopped"), "moved.test", 5), "leaving the show wasn't stopped")
            el("watch-just-stopped").tap()
            XCTAssertTrue(app.webViews.staticTexts["A page on moved.test"].firstMatch.waitForExistence(timeout: 15), "the stopped page didn't open")
            el("browser-tabs").tap()
            press(el("browser-tab-1-close"), "the stopped page has no card")
            press(el("browser-tab-0"), "the show has no card")
            XCTAssertTrue(waitLabel(el("watch-line"), "Episode 6", 15), "the show isn't where it was")
        }

        // Back from the first page is the start page; a show can be taken away, and put back
        el("watch-back").tap()
        find(card)
        card.press(forDuration: 1.2)
        press(app.buttons["Remove"].firstMatch, "no Remove on the card's hold menu")
        XCTAssertTrue(waitLabel(card, "The Long Rain", 10), "the show wasn't removed")
        press(el("toast-undo-action"), "no Undo")
        XCTAssertTrue(waitLabel(card, "Sky Harbour Season 2", 10), "Undo didn't put the show back")
    }

    // MARK: helpers

    func launch(dark: Bool) {
        app.launchArguments = ["-NexusTestBrowser", "-NexusTestWatch", "-NexusTestMail", "-NexusTestMotion"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func openBrowser() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        let row = el("sidebar-browser")
        _ = row.waitForExistence(timeout: phone ? 4 : 15)
        find(row)
        row.tap()
    }

    /// swipes the page up until `e` can be tapped
    func find(_ e: XCUIElement) {
        _ = e.waitForExistence(timeout: 4)
        var swipes = 0
        while !(e.exists && e.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(e.exists, "not on the page: \(e)")
    }

    func press(_ e: XCUIElement, _ missing: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 10), missing)
        e.tap()
    }

    /// the tabs in the iPad's row (tab-0, tab-1 …)
    var tabCount: Int { (0..<8).filter { el("tab-\($0)").exists }.count }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func waitLabel(_ e: XCUIElement, _ text: String, _ timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if e.exists && e.label.contains(text) { return true }
            usleep(200_000)
        }
        return false
    }

    func gone(_ e: XCUIElement) -> Bool {
        let end = Date().addingTimeInterval(5)
        while Date() < end {
            if !e.exists { return true }
            usleep(200_000)
        }
        return false
    }
}

final class WatchingPhoneTests: WatchingTests {
    override class var forPhone: Bool { true }
}
