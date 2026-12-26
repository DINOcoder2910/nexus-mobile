// covers: Sources/Writing/**, NC/WritingLayout.swift
import XCTest

/// The Writing view on the iPhone: the page has the whole width, the outline is shut until asked for, floats over the page and closes.
/// The screenshots ("phone-writing-…") are kept in the result bundle. Skips itself on the iPad.
final class WritingPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testWritingViewOnThePhone() {
        app.launchArguments = ["-NexusTestPdfBoard", "-board.dark", "never", "-notes.richEditor", "YES", "-writing.outline.open", "YES"]
        app.launch()
        let text = app.buttons["phone-tool-text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 30), "the board didn't open with its tools")
        sleep(3)
        text.tap()
        let page = app.webViews.firstMatch
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        XCTAssertTrue(page.waitForExistence(timeout: 15), "the block didn't open in the rich-text editor")
        // the format bar comes with the keyboard: until it is there the block isn't being typed in
        let more = app.buttons["More"].firstMatch
        var taps = 0
        while !more.waitForExistence(timeout: 6) && taps < 5 { page.tap(); taps += 1 }
        app.typeText("# Why chemistry\nBonds are strong and fast to form.\n## Lists\nWhat to revise first.\n## Redox\nLoss and gain.")
        shot("phone-writing-block")
        more.tap()
        let item = app.buttons["Writing view"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no Writing view in More")
        item.tap()
        let toggle = app.buttons["writing-outline-toggle"].firstMatch
        let close = app.buttons["writing-outline-close"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "the Writing view didn't open")
        sleep(2)
        shot("phone-writing")
        XCTAssertFalse(close.exists, "the outline is open on a phone")
        let alone = page.frame
        XCTAssertGreaterThan(alone.width, app.windows.firstMatch.frame.width * 0.9, "the page doesn't have the phone's width")
        toggle.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the outline didn't open")
        sleep(1)
        XCTAssertEqual(page.frame.width, alone.width, accuracy: 1, "the outline took the page's room")
        XCTAssertTrue(app.tables["writing-outline"].staticTexts["Lists"].firstMatch.exists, "the outline has no row for the heading Lists")
        shot("phone-writing-outline")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "the × didn't close the outline")
        app.buttons["writing-back"].firstMatch.tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5), "back didn't close the Writing view")
    }
}
