// covers: Sources/Search/GoTools.swift, Sources/Search/SpeedTest.swift, Sources/Search/GoAnywhereSheet.swift, NC/SmallTools.swift
import XCTest
import UIKit

/// Go anywhere's small tools (Dec 24 2026, the laptop's Alt+Space): a tool's word and then words answers at the top, a tap copies.
/// The answers themselves are NexusCore's SmallToolsTests; here the rows, the QR code, a long answer whole, the Paste button on
/// what was copied, and the speed test on made-up numbers (-NexusTestSpeed: nothing reaches Cloudflare). Screenshots are "tool-…"
/// (iPad) and "tool-phone-…" (iPhone).
class GoToolsPadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusClaudeDemo", "-NexusTestSpeed"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "tool-phone-" : "tool-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    var field: XCUIElement { app.textFields["go-field"].firstMatch }
    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Types the words in the box, opened first (the iPad's magnifier, Find on the iPhone's Go), what was there cleared.
    func type(_ words: String) {
        if !field.exists {
            if phone {
                let tab = app.tabBars.buttons["Go"].firstMatch
                if tab.waitForExistence(timeout: 5) { tab.tap() }
                let row = button("launch-search")
                XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
                row.tap()
            } else {
                XCTAssertTrue(button("go-anywhere").waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
                button("go-anywhere").tap()
            }
            XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        }
        let clear = app.buttons["Clear"].firstMatch
        if clear.exists { clear.tap() }
        field.tap()
        field.typeText(words)
    }

    func waitLabel(_ e: XCUIElement, has words: String, _ why: String, timeout: TimeInterval = 8) {
        let p = expectation(for: NSPredicate(format: "exists == true AND label CONTAINS %@", words), evaluatedWith: e)
        XCTAssertEqual(XCTWaiter().wait(for: [p], timeout: timeout), .completed, why)
    }

    func testAnswersAndACode() {
        // an answer on its row; a tap copies it and the box closes
        type("title the end of the day")
        waitLabel(button("go-tool-title-title"), has: "The End of the Day", "no Title Case")
        shot("title")
        button("go-tool-title-title").tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 8), "the box stays open after a copy")
        XCTAssertTrue(app.staticTexts["Copied"].firstMatch.waitForExistence(timeout: 5), "nothing says it was copied")

        // a long one whole, beside the list or under it
        type("json {\"b\":[1,2],\"a\":true}")
        XCTAssertTrue(button("go-tool-json-tidy").waitForExistence(timeout: 8), "typed JSON isn't read (the keyboard's curly quotes?)")
        XCTAssertTrue(any("go-tool-text").waitForExistence(timeout: 5), "the tidied JSON isn't shown whole")
        shot("json")

        type("qr https://example.com")
        XCTAssertTrue(any("go-tool-code").waitForExistence(timeout: 8), "no QR code")
        XCTAssertTrue(button("go-tool-share").exists, "no Share by the code")
        shot("qr")
        button("go-tool-copy").tap()
        waitLabel(button("go-tool-copy"), has: "Copied", "Copy picture doesn't say so")

        type("pick tea, coffee, juice")
        waitLabel(button("go-tool-pick-pick"), has: "one of 3", "nothing was picked")
        button("go-tool-pick-pick").tap()
        waitLabel(button("go-tool-pick-pick"), has: "Go 2", "a tap doesn't pick again")
        shot("pick")
    }

    func testFoundByNameAndNotInTheWay() {
        // half its name, or "tools", finds it; its row puts the word in the field
        type("speed t")
        XCTAssertTrue(button("go-tool-speed").waitForExistence(timeout: 8), "a half typed name doesn't find the speed test")
        type("tools")
        XCTAssertTrue(button("go-tool-qr").waitForExistence(timeout: 8), "“tools” doesn't list them")
        shot("names")
        button("go-tool-qr").tap()
        XCTAssertTrue(any("go-tool-paste-row").waitForExistence(timeout: 8), "nothing typed: no way to use what was copied")
        // an ordinary search that starts like a tool's word still has its own rows under the answer
        type("words of advice")
        XCTAssertTrue(button("go-tool-words-words").waitForExistence(timeout: 8), "no count")
        let capture = button("go-capture")
        for _ in 0..<4 where !capture.exists { any("go-list").swipeUp() }
        XCTAssertTrue(capture.exists, "Capture went missing under a tool's row")
    }

    func testUseWhatWasCopied() {
        UIPasteboard.general.string = "  milk \n\neggs\nmilk\n"
        type("clean lines")
        let paste = any("go-tool-paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 8), "no Paste button")
        shot("paste")
        paste.tap()
        waitLabel(button("go-tool-lines-lines"), has: "2 lines, from 4", "the copied lines weren't cleaned")
        XCTAssertTrue(any("go-tool-text").waitForExistence(timeout: 5), "the lines aren't shown whole")
        shot("clean-lines")
    }

    func testSpeedTest() {
        type("speed test")
        let go = button("go-tool-speed-go")
        waitLabel(go, has: "starts it", "the test started by itself, or has no row")
        go.tap()
        let stop = button("go-speed-stop")
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "no Stop while it runs")
        shot("speed-running")
        if stop.exists { stop.tap() }
        waitLabel(go, has: "starts it", "Stop didn't stop it")
        go.tap()
        waitLabel(go, has: "245 Mbps down", "the test didn't end with its numbers", timeout: 25)
        XCTAssertTrue(any("go-speed-ping").exists, "no numbers beside it")
        shot("speed")
    }
}

final class GoToolsPhoneTests: GoToolsPadTests {
    override class var forPhone: Bool { true }
}
