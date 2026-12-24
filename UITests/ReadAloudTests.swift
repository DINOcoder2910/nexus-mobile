// covers: Sources/Tutor/ReadAloudAnywhere.swift, Sources/Tutor/ReadAloud.swift
import XCTest

/// Read aloud on words selected anywhere in Nexus (Sources/Tutor/ReadAloudAnywhere.swift): the edit menu's row in a plain text box
/// (App feedback's), inside a sheet; the bar over it with Pause and Stop. Screenshots named "readaloud-…".
class ReadAloudTests: XCTestCase {
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf((UIDevice.current.userInterfaceIdiom == .phone) != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
    }

    func testSelectedWordsAreReadWithPauseAndStop() {
        let app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if !pad {
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 15), "no + on this screen")
            add.press(forDuration: 1.2)
        }
        let button = app.buttons["feedback-button"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no App feedback button")
        button.tap()
        let field = app.textFields["feedback-input"].exists ? app.textFields["feedback-input"] : app.textViews["feedback-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the feedback sheet didn't open")
        field.tap()
        // (long enough that it is still being read when Pause is pressed)
        field.typeText("Reading ".appending(String(repeating: "these words aloud takes a good while to finish and ", count: 4)))
        field.press(forDuration: 1.0)
        let all = app.menuItems["Select All"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no Select All")
        all.tap()
        // the row can be on the menu's next page on a narrow screen
        let read = app.menuItems["Read aloud"].firstMatch
        for _ in 0..<4 where !read.waitForExistence(timeout: 2) {
            let next = app.buttons["Show more items"].firstMatch.exists ? app.buttons["Show more items"].firstMatch : app.menuItems["Show more items"].firstMatch
            if next.exists { next.tap() }
        }
        XCTAssertTrue(read.exists, "no Read aloud in the edit menu")
        shot("readaloud-\(pad ? "ipad" : "phone")-menu")
        read.tap()
        let pause = app.buttons["Pause reading"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "no bar over the sheet")
        shot("readaloud-\(pad ? "ipad" : "phone")-bar")
        pause.tap()
        XCTAssertTrue(app.buttons["Go on reading"].firstMatch.waitForExistence(timeout: 5), "it didn't pause")
        app.buttons["Stop reading"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop reading"].firstMatch.waitForNonExistence(timeout: 5), "the bar stayed after Stop")
    }

    private func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

/// The same on the iPhone.
final class ReadAloudPhoneTests: ReadAloudTests {
    override class var forPhone: Bool { true }
}
