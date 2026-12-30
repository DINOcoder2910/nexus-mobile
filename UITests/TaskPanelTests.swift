// covers: Sources/Common/{TaskDetailView,TaskFactLines,TaskOpen}.swift, NC/TaskFacts.swift
import XCTest

/// The opened task as redrawn (Dec 28 2026, the laptop's TaskPanel): facts as quiet lines with one editor open at a time, the empty
/// rare ones under More about it, and ⋯ with Open as, Delete and the file. Screenshots "panel-…" ("phone-panel-…" on the iPhone).
class TaskPanelTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The Columbia task, beside the screen on the iPad and over the page on the iPhone.
    func open(_ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-taskOpen", phone ? "overlay" : "side"] + more
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
        XCTAssertTrue(app.goStraight(to: "nexus://task/smap6", until: el("panel-title")), "the task didn't open")
        sleep(1)
    }

    func testOneEditorAtATime() {
        open()
        for f in ["plan", "due", "est", "every"] { XCTAssertTrue(app.buttons["fact-" + f].firstMatch.exists, "no line for \(f)") }
        XCTAssertFalse(el("panel-due-in").exists, "an editor is open before anything was pressed")
        shot("panel-lines-light")
        openFact("due", in: app)
        XCTAssertTrue(el("panel-due-in").waitForExistence(timeout: 4), "Due didn't open its editor")
        shot("panel-editor-light")
        openFact("est", in: app)
        XCTAssertTrue(el("panel-est").waitForExistence(timeout: 4), "Takes didn't open its editor")
        XCTAssertTrue(el("panel-due-in").waitForNonExistence(timeout: 4), "two editors are open")
        factLine("est", in: app).tap()
        XCTAssertTrue(el("panel-est").waitForNonExistence(timeout: 4), "a second press didn't shut it")
    }

    /// Who he waits on, typed and left without Return by opening another fact: kept, and a line of its own from then on.
    func testMoreAboutItAndHalfTypedWords() {
        open()
        XCTAssertFalse(app.buttons["fact-wait"].firstMatch.exists, "an empty Waiting on stands among the lines")
        moreAboutIt(in: app)
        XCTAssertTrue(app.buttons["fact-tags"].firstMatch.waitForExistence(timeout: 4), "More about it has no Tags")
        shot("panel-more-light")
        openFact("wait", in: app)
        let box = app.textFields["panel-wait"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 4), "no box for a name")
        box.tap()
        box.typeText("Ms Vance")
        openFact("est", in: app)
        XCTAssertTrue((factLine("wait", in: app).value as? String ?? "").contains("Ms Vance"), "the half-typed name was lost")
        let more = app.buttons["panel-more"].firstMatch
        if more.isSelected { more.tap(); sleep(1) }
        XCTAssertTrue(app.buttons["fact-wait"].firstMatch.exists, "a filled-in Waiting on went back under More about it")
        // as it was (the sample folder is shared by the tests on one simulator)
        openFact("wait", in: app)
        box.tap()
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "\n")
        XCTAssertTrue(app.buttons["fact-wait"].firstMatch.waitForNonExistence(timeout: 6), "emptied, Waiting on stayed a line")
    }

    func testTheMenu() {
        open(["-NexusTestDark"])
        shot("panel-lines-dark")
        let first = panelMenu(phone ? "open-as-inline" : "open-as-side", in: app)
        XCTAssertTrue(first.exists, "⋯ has no Open as")
        for words in ["Over the page", "Full screen", "Delete…"] { XCTAssertTrue(app.buttons[words].firstMatch.exists, "⋯ has no \(words)") }
        if phone { XCTAssertFalse(app.buttons["Side panel"].firstMatch.exists, "the iPhone offers a side panel") }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'applications/columbia/tasks.yaml'")).firstMatch.exists, "⋯ doesn't say its file")
        shot("panel-menu-dark")
        app.buttons["Delete…"].firstMatch.tap()
        XCTAssertTrue(app.buttons["panel-delete-yes"].firstMatch.waitForExistence(timeout: 5), "Delete didn't ask first")
        shot("panel-delete-dark")
        app.buttons["panel-delete-no"].firstMatch.tap()
        XCTAssertTrue(app.buttons["panel-delete-yes"].firstMatch.waitForNonExistence(timeout: 5), "Keep left the question open")
        XCTAssertTrue(el("panel-title").exists, "Keep closed the task")
        closePanel(in: app)
        XCTAssertTrue(el("panel-title").waitForNonExistence(timeout: 6), "Close didn't close it")
    }

    func testDoneTicksItAndBack() {
        open(["-NexusTestLayoutCompact"])
        shot("panel-compact-light")
        let done = app.buttons["panel-tick"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "no Done")
        XCTAssertTrue(app.buttons["task-timer"].firstMatch.exists, "no Start")
        done.tap()
        XCTAssertTrue(app.buttons["task-timer"].firstMatch.waitForNonExistence(timeout: 6), "a done task still offers Start")
        done.tap()
        XCTAssertTrue(app.buttons["task-timer"].firstMatch.waitForExistence(timeout: 6), "not done after all, and no Start")
    }
}

final class TaskPanelPhoneTests: TaskPanelTests {
    override class var forPhone: Bool { true }
}
