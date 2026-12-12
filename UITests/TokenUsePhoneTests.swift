// covers: Sources/Claude/TokenUse*.swift, Sources/Claude/UsageSettings.swift, NC/TokenUse.swift
import XCTest

/// Token use on the iPhone (TokenUseTests' twin, which the iPhone run picks by its name): More › Settings › Usage › Where every
/// token went on the UI check's layer files (-NexusTestIdeas: TokenUseView.seed).
final class TokenUsePhoneTests: XCTestCase {
    var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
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
        XCTAssertTrue(link.exists, "Settings › Usage has no Where every token went")
        // (a row cut by the screen's foot is "hittable" but a tap at its middle misses: drag it up under the bar first)
        let bar = app.navigationBars.firstMatch
        if bar.exists {
            link.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4)))
            sleep(1)
        }
        link.tap()
        XCTAssertTrue(app.navigationBars["Token use"].firstMatch.waitForExistence(timeout: 10), "Where every token went didn't open Token use")
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'tokens.fig.today' OR label BEGINSWITH 'Today,'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "Token use didn't show its totals")
        shot("tokens-iphone-overview-light")
    }
}
