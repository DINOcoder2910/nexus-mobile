// covers: Sources/Search/GoAnywhereSheet.swift, Sources/Claude/ClaudeChatView.swift, NC/LaptopChats.swift, Sources/Search/BoardSearchView.swift, Sources/Shell/Sidebar.swift, Sources/Calendar/CalendarView.swift, Sources/Common/CaptureSheet.swift, Sources/Shortcuts/ShortcutRegistry.swift, Sources/Common/SayItSheet.swift, Sources/Study/ExamsView.swift, Sources/Time/TimeViews.swift, Sources/Screens/YourDay.swift, NC/{GoAnywhere,SayIt,SearchTypes}.swift
import XCTest
import UIKit

/// The one box (Dec 5 2026, the laptop's Ctrl K brought over): on the iPad ⌘K or the sidebar's magnifier, on the iPhone the
/// Subjects tab's Go anywhere row. It walks his daily flows through it on sample data: a subject's tab, a school's page, a typed
/// day in the Calendar, Capture "…" with the words already in, Ask Claude "…" ready to send (never sent: -NexusClaudeDemo),
/// a guide paragraph. Screenshots are "go-…" (iPad) and "phone-go-…" (iPhone) in the ui-check log.
class GoAnywherePadTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
        app.launchArguments = ["-NexusClaudeDemo"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 3) { ask.buttons.element(boundBy: 0).tap() }
    }

    func shot(_ name: String) {
        let full = (phone ? "phone-go-" : "go-") + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    var field: XCUIElement { app.textFields["go-field"].firstMatch }

    /// Opens the box (the iPad's magnifier or ⌘K; the iPhone's row on Subjects) and types the words.
    func open(_ words: String, key: Bool = false) {
        if phone {
            let tab = app.tabBars.buttons["Subjects"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["go-anywhere-row"].firstMatch
            // a page the last pick pushed covers the tab's list: back to it
            var backs = 0
            while !row.waitForExistence(timeout: 2) && backs < 3 {
                let back = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
                if back.exists { back.tap() }
                backs += 1
            }
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Go anywhere row on Subjects")
            row.tap()
        } else if key {
            app.typeKey("k", modifierFlags: .command)
        } else {
            let button = app.buttons["go-anywhere"].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8), "no Go anywhere button over the sidebar")
            button.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the box didn't open")
        if !words.isEmpty {
            field.tap()
            field.typeText(words)
            sleep(1)
        }
    }

    func pick(_ id: String, _ what: String) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "the box doesn't list " + what)
        if b.exists { b.tap() }
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "the box stayed open after " + what)
        sleep(2)
    }

    func testGoAnywhereWalksTheDay() {
        // nothing typed: every place, with its key on the iPad
        open("")
        XCTAssertTrue(app.buttons["go-p-today"].waitForExistence(timeout: 5), "no Today in the empty box")
        shot("empty")

        // a subject's tab, by a few letters of its name
        if field.exists { field.tap(); field.typeText("chem study") }
        sleep(1)
        shot("chem-study")
        pick("go-t-chemistry-hl-study", "Chemistry HL › Study")
        shot("chem-study-opened")

        // a school opens its own page
        open("northwestern", key: true)
        shot("school")
        pick("go-s-northwestern", "Northwestern")
        shot("school-opened")

        // a typed day opens the Calendar on it
        open("fri")
        XCTAssertTrue(app.buttons["go-day"].waitForExistence(timeout: 5), "“fri” isn't read as a day")
        shot("day")
        pick("go-day", "Fri in the Calendar")
        shot("day-opened")

        // + captures: the capture sheet opens with the words in it
        open("+ read chapter 5 by fri")
        XCTAssertFalse(app.buttons["go-p-today"].exists, "a + line should list only Capture and Ask")
        shot("capture")
        pick("go-capture", "Capture")
        let line = app.descendants(matching: .any)["capture-field"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "no capture sheet after Capture")
        XCTAssertTrue(((line.value as? String) ?? "").contains("read chapter 5"), "the capture line doesn't hold the words")
        shot("capture-opened")
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() }
        sleep(1)

        // ? asks Claude: Claude opens with the question ready to send
        open("? what is enthalpy")
        shot("ask")
        pick("go-ask", "Ask Claude")
        let input = app.descendants(matching: .any)["claude-input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 8), "Claude didn't open after Ask")
        XCTAssertTrue(((input.value as? String) ?? "").contains("enthalpy"), "Claude's box doesn't hold the question")
        shot("ask-opened")
        // the iPhone's Claude is a sheet: closed before the next step
        let close = app.buttons["Close"].firstMatch
        if phone && close.exists { close.tap() }
        sleep(1)

        // how Nexus works: the guide's paragraphs answer
        open("search boards")
        XCTAssertTrue(app.buttons["go-guide"].firstMatch.waitForExistence(timeout: 5), "no guide paragraph for “search boards”")
        XCTAssertTrue(app.buttons["go-search-boards"].firstMatch.exists, "no Search boards for … at the foot")
        shot("guide")
    }
}

extension GoAnywherePadTests {
    /// Say it from the box's mic: the words are filed by Claude (the demo's two tasks and an idea), what wasn't filed shown back.
    /// Show (Dec 11, as the laptop's Ctrl K): each type of result switches off and on, kept; "ship que" finds Roadmap (Ideas)
    func testShowSwitchesTypesOff() {
        open("")
        let show = app.buttons["go-types"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5), "no Show button in the box")
        show.tap()
        let capture = app.buttons["go-type-do"].firstMatch
        XCTAssertTrue(capture.waitForExistence(timeout: 5), "Show didn't open its switches")
        XCTAssertEqual(capture.value as? String, "on")
        shot("types")
        capture.tap()
        XCTAssertEqual(app.buttons["go-type-do"].firstMatch.value as? String, "off")
        field.tap()
        field.typeText("ship que")
        sleep(1)
        XCTAssertTrue(app.buttons["go-p-ideas"].firstMatch.waitForExistence(timeout: 5), "ship queue words don't find Roadmap")
        XCTAssertFalse(app.buttons["go-capture"].firstMatch.exists, "Capture and Ask is off but Capture still shows")
        XCTAssertTrue(app.buttons["go-types"].firstMatch.label.contains("1 off"), "the button says one type is off")
        shot("types-off")
        let all = app.buttons["go-types-all"].firstMatch
        if all.waitForExistence(timeout: 3) { all.tap() }
        XCTAssertTrue(app.buttons["go-capture"].firstMatch.waitForExistence(timeout: 5), "All on brings Capture back")
    }

    func testSayItFilesTasksAndIdeas() {
        open("")
        let mic = app.buttons["go-mic"].firstMatch
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "no mic in the box")
        mic.tap()
        let words = app.descendants(matching: .any)["sayit-field"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8), "Say it didn't open from the box's mic")
        words.tap()
        words.typeText("physics sheet by friday, call the dentist, maybe a CAD app")
        shot("sayit")
        app.buttons["sayit-file"].firstMatch.tap()
        let filed = app.descendants(matching: .any)["sayit-added"].firstMatch
        XCTAssertTrue(filed.waitForExistence(timeout: 10), "nothing was filed")
        XCTAssertGreaterThanOrEqual(app.descendants(matching: .any).matching(identifier: "sayit-added").count, 3, "two tasks and an idea")
        shot("sayit-filed")
        // one tap takes it all back
        let undo = app.buttons["sayit-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no Undo after filing")
        undo.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sayit-undone"].firstMatch.waitForExistence(timeout: 5), "Undo said nothing")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "sayit-added").count, 0, "the filed list stayed after Undo")
        shot("sayit-undone")
    }

    /// Words inside a note (Physics HL's notes.md: "Do past papers on Sundays") are found, as the laptop's Ctrl K finds them.
    func testFoundInsideNotes() {
        open("papers on sundays")
        let hit = app.buttons["go-file"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "the box didn't find the words inside Physics HL's notes")
        shot("found-inside")
    }

    /// A weekly goal set on the iPad: Time › Weekly goals › Chemistry HL › 5 h shows that subject as 0m / 5h this week.
    func testWeeklyGoalFromTime() {
        open("time")
        pick("go-p-time", "Time")
        let menu = app.buttons["time-goal-set"].firstMatch
        for _ in 0..<4 where !(menu.exists && menu.isHittable) { app.swipeUp() }
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "Time has no Weekly goals")
        menu.tap()
        let chem = app.buttons["goal-chemistry-hl"].firstMatch
        XCTAssertTrue(chem.waitForExistence(timeout: 5), "Weekly goals doesn't list Chemistry HL")
        shot("time-goals")
        chem.tap()
        let five = app.buttons["5 h"].firstMatch
        XCTAssertTrue(five.waitForExistence(timeout: 5), "no 5 h goal")
        five.tap()
        let picked = expectation(for: NSPredicate(format: "label CONTAINS '5h'"), evaluatedWith: chem)
        wait(for: [picked], timeout: 5)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["time-ws-goal"].firstMatch.waitForExistence(timeout: 5), "the goal didn't show")
        shot("time-goal")
    }

    /// The laptop's commands in the box: Shut down the day opens the Evening shutdown (its title since the improvement rounds, as on the laptop).
    func testCommandsInTheBox() {
        open("shut down")
        shot("commands")
        pick("go-cmd-shutdown", "Shut down the day")
        XCTAssertTrue(app.navigationBars["Evening shutdown"].firstMatch.waitForExistence(timeout: 8), "Shut down the day didn't open")
        shot("command-shutdown")
    }

    /// An earlier Claude chat by its words (the laptop's Ctrl K since round 5): the sample's laptop chat, found by what Claude
    /// said in it, opens to read over the Claude screen.
    func testEarlierClaudeChatsFromTheBox() {
        open("45 minutes each")
        let found = app.buttons["go-claude-chat"].firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 8), "the box doesn't find the laptop's Claude chat by its words")
        XCTAssertTrue(app.staticTexts["Plan the physics homework"].firstMatch.exists, "the chat's title")
        shot("claude-chat-find")
        pick("go-claude-chat", "the laptop's Claude chat")
        let read = app.descendants(matching: .any)["laptop-chat-text"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 8), "the chat didn't open to read")
        shot("claude-chat-opened")
        let done = app.buttons["Done"].firstMatch
        if done.exists { done.tap() }
    }

    /// Exams, from the box: each class subject with its exam or Set the day.
    func testExamsFromTheBox() {
        open("exams")
        shot("exams-find")
        pick("go-p-exams", "Exams")
        let row = app.descendants(matching: .any)["exam-set"].firstMatch
        let set = app.descendants(matching: .any)["exam-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8) || set.exists, "Exams shows no subject")
        // a subject with an exam has a row per paper and + Paper for another
        if set.exists { XCTAssertTrue(app.descendants(matching: .any)["exam-add-paper"].firstMatch.exists, "no + Paper under a subject's exam") }
        shot("exams")
    }
}

final class GoAnywherePhoneTests: GoAnywherePadTests {
    override class var forPhone: Bool { true }
}
