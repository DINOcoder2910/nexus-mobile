// covers: Sources/Claude/EnginePicks.swift, Sources/Common/CleanWords.swift, Sources/Claude/ClaudeSettings.swift, Sources/Claude/ClaudeClient.swift, Sources/Common/SayItSheet.swift, NC/Engines.swift, NC/SettingsFind.swift
import XCTest

/// What runs where (Settings › Claude) and clean dictation (Dec 2026), on a made-up hub and microphone (-NexusEnginesDemo): no network,
/// no real Claude. Screenshots are "engines-…" (iPad) and "phone-engines-…" (iPhone) in the ui-check log.
class WhatRunsWherePadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusClaudeDemo", "-NexusEnginesDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.answerIfAsked()
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-engines-" : "engines-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func item(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// Drags the page up by its left margin until the element can be tapped.
    func reach(_ e: XCUIElement, _ why: String) {
        for _ in 0..<8 where !(e.exists && e.isHittable) {
            let page = app.collectionViews.containing(.any, identifier: "set-claude-memory-row").firstMatch
            let on = page.exists ? page : app.windows.firstMatch
            let from = on.coordinate(withNormalizedOffset: CGVector(dx: 0.055, dy: 0.7))
            let to = on.coordinate(withNormalizedOffset: CGVector(dx: 0.055, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    func openClaudeSettings() {
        if phone {
            app.tabBars.buttons["Go"].tap()
            let row = app.buttons["Settings"].firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.exists, "no Settings on Go")
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        let part = app.buttons["settings-part-Claude"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 10), "Settings has no Claude part")
        // (asking a chip past the edge whether it can be tapped stops the test: its place says it, and the strip is dragged by a point)
        let window = app.windows.firstMatch.frame
        let y = app.buttons["settings-part-Devices"].firstMatch.frame.midY
        for _ in 0..<4 where !window.insetBy(dx: 12, dy: 0).contains(part.frame) || part.frame.isEmpty {
            let on = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            on.withOffset(CGVector(dx: window.width * 0.8, dy: y - window.minY))
                .press(forDuration: 0.05, thenDragTo: on.withOffset(CGVector(dx: window.width * 0.3, dy: y - window.minY)), withVelocity: .default, thenHoldForDuration: 0.1)
        }
        part.tap()
    }

    func testEachPartPicksItsEngine() {
        openClaudeSettings()
        let words = app.buttons["engine-dictation"].firstMatch
        reach(words, "no Clean dictation row under What runs where")
        XCTAssertTrue(words.label.contains("Same as above"), "a part starts as the switch above has it: \(words.label)")
        shot("section")
        words.tap()
        let model = item("qwen3.5:4b")
        XCTAssertTrue(model.waitForExistence(timeout: 8), "the menu doesn't list the G14's models")
        XCTAssertTrue(item("Plan").exists, "the menu has no Plan")
        shot("menu")
        model.tap()
        let picked = NSPredicate(format: "label CONTAINS %@", "G14 · qwen3.5:4b")
        wait(for: [expectation(for: picked, evaluatedWith: words)], timeout: 8)
        XCTAssertTrue(app.buttons["engine-ask"].firstMatch.label.contains("Same as above"), "another part changed too")
        shot("picked")
        // and back
        words.tap()
        let same = item("Same as above")
        XCTAssertTrue(same.waitForExistence(timeout: 5), "the menu has no Same as above")
        same.tap()
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", "Same as above"), evaluatedWith: words)], timeout: 8)
    }

    func testCleanWordsAndTheWayBack() {
        openSayIt()
        let field = app.descendants(matching: .any)["sayit-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Say it didn't open")
        let mic = app.buttons["sayit-mic"].firstMatch

        // Plain, as it starts: the words stay as they were said
        mic.tap()
        value(field, contains: "um so I think", "what was said isn't in the field")
        mic.tap()
        sleep(2)
        value(field, contains: "um so I think", "plain dictation changed the words")
        XCTAssertFalse(app.buttons["dictation-said"].firstMatch.exists, "plain dictation offers the exact words")

        // Clean, from the menu under the mic (a hold on the mic has the same one)
        // (on its words: a List can give the whole row to its one button, whose middle is empty)
        let kind = app.buttons["dictation-kind"].firstMatch
        kind.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 45, dy: 0)).tap()
        let clean = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label BEGINSWITH %@", "Clean", "Clean words")).firstMatch
        XCTAssertTrue(clean.waitForExistence(timeout: 5), "no Clean in the menu")
        shot("kinds")
        clean.tap()
        mic.tap()
        sleep(1)
        mic.tap()
        let said = app.buttons["dictation-said"].firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "no Show what I said after a tidy")
        value(field, contains: "do the call at 4 because", "the tidied words aren't in the field")
        value(field, contains: "um so I think", "the tidy took what the field had before")
        shot("tidied")
        said.tap()
        value(field, contains: "actually 4 because uh I have a class until 3:30", "the exact words didn't come back")
        XCTAssertTrue(said.waitForNonExistence(timeout: 5), "Show what I said stayed")
        shot("said")
    }

    private func value(_ e: XCUIElement, contains words: String, _ why: String) {
        let p = NSPredicate(format: "value CONTAINS %@", words)
        let r = XCTWaiter().wait(for: [expectation(for: p, evaluatedWith: e)], timeout: 6)
        XCTAssertEqual(r, .completed, "\(why): \(e.value as? String ?? "")")
    }

    private func openSayIt() {
        if phone {
            app.tabBars.buttons["Go"].tap()
            let say = app.buttons["launch-sayit"].firstMatch
            XCTAssertTrue(say.waitForExistence(timeout: 8), "no Say it on Go")
            say.tap()
        } else {
            let box = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(box.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            box.tap()
            let mic = app.buttons["go-mic"].firstMatch
            XCTAssertTrue(mic.waitForExistence(timeout: 5), "no mic in the box")
            mic.tap()
        }
    }
}

final class WhatRunsWherePhoneTests: WhatRunsWherePadTests {
    override class var forPhone: Bool { true }
}
