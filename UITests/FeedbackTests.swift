// covers: Sources/Ideas/FeedbackSheet.swift, Sources/Ideas/IdeasView.swift, Sources/Intents/NexusIntents.swift, NC/Ideas.swift
import XCTest

/// App feedback (Sources/Ideas/FeedbackSheet.swift): the small speech-bubble button over the screens (the iPad's bottom right, above
/// the iPhone's +) opens a sheet; what is typed goes to Ideas under "App feedback" with the screen it was sent from. On the UI check's
/// ideas (-NexusTestIdeas: two waiting). The screen's picture comes with it, and Photos, Camera and Paste add more. Screenshots named "feedback-…" are printed in the ui-check log.
final class FeedbackTests: XCTestCase {
    var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The button, the sheet naming the screen, Send.
    func sendFeedback(_ words: String, from screenName: String) {
        // the iPhone's feedback is in the one +'s hold menu (Dec 10 2026; it was a button above the +)
        if UIDevice.current.userInterfaceIdiom == .phone {
            let add = app.buttons["phone-add"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 15), "no + on this screen")
            add.press(forDuration: 1.2)
        }
        let button = app.buttons["feedback-button"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15) && button.isHittable, "no App feedback button")
        shot("feedback-\(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "phone")-button")
        button.tap()
        let field = wordsBox("feedback-input", app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the feedback sheet didn't open")
        let whereText = app.staticTexts["feedback-where"].firstMatch
        XCTAssertTrue(whereText.waitForExistence(timeout: 5) && whereText.label.contains("from \(screenName)"), "it doesn't name the screen: \(whereText.label)")
        // the screen when the button was pressed comes in by itself; Photos, Camera and Paste add more (Dec 10)
        XCTAssertTrue(app.images["feedback-shot"].firstMatch.waitForExistence(timeout: 5), "the screen's picture isn't in the sheet")
        XCTAssertTrue(app.buttons["feedback-photos"].firstMatch.waitForExistence(timeout: 5), "no Photos button in the feedback sheet")
        XCTAssertTrue(whereText.label.contains("with the picture"), "it doesn't say the picture goes too: \(whereText.label)")
        writeWords(words, in: "feedback-input", app)
        shot("feedback-\(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "phone")-sheet")
        app.buttons["feedback-send"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "the sheet didn't close after Send")
    }

    func testFeedbackIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        sendFeedback("The planner jumps when I drag a task", from: "Today")
        let row = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Ideas icon in the sidebar")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["table-group-area=App feedback"].firstMatch.waitForExistence(timeout: 15), "the feedback didn't go to Ideas")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'The planner jumps when I drag a task'")).firstMatch.exists, "the feedback's words aren't in Ideas")
        shot("feedback-ipad-in-ideas")
    }

    func testFeedbackPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        launch()
        sendFeedback("Ink lags on big boards", from: "Today")
        let more = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        let ideas = app.descendants(matching: .any)["sidebar-Ideas"].firstMatch
        var drags = 0
        while !(ideas.waitForExistence(timeout: 2) && ideas.isHittable) && drags < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            drags += 1
        }
        XCTAssertTrue(ideas.exists, "no Ideas tile on Go")
        ideas.tap()
        XCTAssertTrue(app.descendants(matching: .any)["table-group-area=App feedback"].firstMatch.waitForExistence(timeout: 15), "the feedback didn't go to Ideas")
        shot("feedback-phone-in-ideas")
    }
}
