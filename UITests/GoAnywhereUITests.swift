// covers: Sources/Search/GoAnywhereSheet.swift, Sources/Screens/FeaturesView.swift, Sources/Screens/GuideView.swift, Sources/Claude/ClaudeChatView.swift, NC/LaptopChats.swift, Sources/Search/BoardSearchView.swift, Sources/Shell/Sidebar.swift, Sources/Calendar/CalendarView.swift, Sources/Common/CaptureSheet.swift, Sources/Shortcuts/ShortcutRegistry.swift, Sources/Common/SayItSheet.swift, Sources/Study/ExamsView.swift, Sources/Time/TimeViews.swift, Sources/Screens/YourDay.swift, NC/{GoAnywhere,SayIt,SearchTypes,LensCards}.swift, Sources/Search/MeaningSearch.swift, Sources/Search/FoundPicture.swift, NC/PictureFound.swift, Sources/Search/GoPreview.swift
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
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the sample data")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        ask.answerIfAsked()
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
        // the box already open (after Clear): type into it; a tap on the button behind it would close it (train 12, Dec 11)
        if field.exists {
            if !words.isEmpty {
                field.tap()
                field.typeText(words)
                sleep(1)
            }
            return
        }
        if phone {
            // the iPhone's one box is Go's Find (Dec 10 2026; it was a row on Subjects)
            let tab = app.tabBars.buttons["Go"].firstMatch
            if tab.waitForExistence(timeout: 5) { tab.tap() }
            let row = app.buttons["launch-search"].firstMatch
            // a page the last pick pushed covers the tab's list: back to it
            var backs = 0
            while !row.waitForExistence(timeout: 2) && backs < 3 {
                let back = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
                if back.exists { back.tap() }
                backs += 1
            }
            XCTAssertTrue(row.waitForExistence(timeout: 8), "no Find on Go")
            row.tap()
        } else if key {
            app.typeKey("k", modifierFlags: .command)
            // ⌘K reaches the app only once a window holds the keys again (just after a pick closed the box it can miss, train 12
            // run 4): the button then opens the same box
            if !field.waitForExistence(timeout: 4) {
                let button = app.buttons["go-anywhere"].firstMatch
                if button.waitForExistence(timeout: 4) { button.tap() }
            }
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
        XCTAssertTrue(boxHolds("enthalpy", in: "claude-input", app), "Claude's box doesn't hold the question")
        shot("ask-opened")
        // the iPhone's Claude is a sheet: closed before the next step
        let close = app.buttons["Close"].firstMatch
        if phone && close.exists { close.tap() }
        sleep(1)

        // how Nexus works: the guide's paragraphs answer
        // (each device has its own words: the iPhone's boards paragraph doesn't speak of searching)
        let asked = phone ? "fingers scroll" : "search boards"
        open(asked)
        XCTAssertTrue(app.buttons["go-guide"].firstMatch.waitForExistence(timeout: 5), "no guide paragraph for “\(asked)”")
        XCTAssertTrue(app.buttons["go-search-boards"].firstMatch.exists, "no Search boards for … at the foot")
        shot("guide")
    }
}

extension GoAnywherePadTests {
    /// Into a feature: its name, then Tab (the iPad's keyboard) or a tap on its row (the iPhone), and the box does it right there.
    func into(_ name: String) {
        open(name)
        if !phone {
            XCTAssertTrue(app.descendants(matching: .any)["go-tabto"].firstMatch.waitForExistence(timeout: 5), "“\(name)” isn't lit for Tab")
            field.typeKey(.tab, modifierFlags: [])
            sleep(1)
        }
        // (a tap on its row goes in too: the iPhone's way, and the iPad's if the keyboard's Tab didn't reach the field)
        if !app.buttons["go-feature"].firstMatch.exists {
            let row = app.buttons["go-tab-" + name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "no row to go into " + name)
            row.tap()
        }
        XCTAssertTrue(app.buttons["go-feature"].firstMatch.waitForExistence(timeout: 5), "not inside " + name)
    }

    /// The laptop launcher's way (Dec 10): capture adds the task as the capture box reads it, a timer starts on a class by a few
    /// letters and its minutes, today's list ticks off one after another without the box closing.
    func testFeaturesRightInTheBox() {
        open("capture")
        if !phone { shot("tab-capture") }
        app.buttons["Clear"].firstMatch.tap()
        into("capture")
        field.typeText("read chapter 7 tomorrow 30m")
        sleep(1)
        XCTAssertTrue(app.buttons["go-fx-task"].firstMatch.waitForExistence(timeout: 5), "no Add the task in Capture")
        XCTAssertTrue(app.buttons["go-fx-idea"].firstMatch.exists, "no Add to Ideas in Capture")
        // (Dec 15) the line's day and length lit under the field as it is typed, the capture box's reading
        XCTAssertTrue(app.descendants(matching: .any)["go-lit"].firstMatch.waitForExistence(timeout: 5), "the line's day and length aren't lit")
        shot("fx-capture")
        pick("go-fx-task", "Add the task")

        // a line that starts with a place goes there (the laptop's captureAim, Dec 16): Columbia's first prompt, kept in the Brain
        into("capture")
        field.typeText("columbia P1 idea the core seminar I sat in on")
        sleep(2)
        let aim = app.buttons["go-fx-aim"].firstMatch
        XCTAssertTrue(aim.waitForExistence(timeout: 5), "“columbia P1 idea” isn't read as a place")
        XCTAssertTrue(aim.label.contains("Columbia › P1 Why Columbia"), "the place isn't Columbia's first prompt: " + aim.label)
        XCTAssertFalse(app.buttons["go-fx-task"].firstMatch.exists, "a place line still offers a task")
        shot("fx-capture-aim")
        pick("go-fx-aim", "File it in Columbia")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Kept in Columbia")).firstMatch.waitForExistence(timeout: 5),
                      "no bar saying where it was kept")
        shot("fx-capture-aim-kept")

        // "read later" is a place too (the Brain's and the Browser's Read later)
        into("capture")
        field.typeText("read later https://example.com/long-read")
        sleep(2)
        let later = app.buttons["go-fx-aim"].firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5) && later.label.contains("Read later"), "“read later” isn't read as Read later")
        shot("fx-capture-later")
        // file it (closes the box): left open, the next into() types into the Capture feature still on, so "timer" isn't lit for Tab
        pick("go-fx-aim", "File it in Read later")

        into("timer")
        field.typeText("chem 25m")
        sleep(1)
        XCTAssertTrue(app.buttons["go-fx-start"].firstMatch.waitForExistence(timeout: 5), "no Start a timer")
        XCTAssertTrue(app.buttons["go-fx-start"].firstMatch.label.contains("25 min"), "the timer's minutes aren't read: " + app.buttons["go-fx-start"].firstMatch.label)
        shot("fx-timer")
        pick("go-fx-start", "Start a timer")
        into("timer")
        XCTAssertTrue(app.buttons["go-fx-stop"].firstMatch.waitForExistence(timeout: 5), "no Stop the timer while one runs")
        shot("fx-timer-stop")
        pick("go-fx-stop", "Stop the timer")

        into("today")
        let tick = app.buttons.matching(identifier: "go-fx-tick").firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 5), "today's list isn't in the box")
        let n = app.buttons.matching(identifier: "go-fx-tick").count
        shot("fx-today")
        tick.tap()
        sleep(1)
        XCTAssertTrue(field.exists, "the box closed after a tick")
        XCTAssertEqual(app.buttons.matching(identifier: "go-fx-tick").count, n - 1, "the ticked task is still on the list")
        shot("fx-today-ticked")

        // Capture's Claude chip (Dec 15, as the laptop's Alt+Space): "claude" at the end of the line, then its chip (Tab with a
        // keyboard). Only its words go to Claude, after the task the line makes; nothing is sent here (tests never call Claude)
        app.buttons["go-feature"].firstMatch.tap() // out of Today
        sleep(1)
        into("capture")
        field.typeText("physics summie tomorrow claude")
        let offer = app.buttons["go-claude-tab"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "no Claude chip offered after “claude”")
        offer.tap()
        let words = app.textFields["go-claude-field"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5), "no field for Claude's words")
        XCTAssertEqual(field.value as? String, "physics summie tomorrow", "the word claude stayed in the line")
        words.tap()
        words.typeText("add a subtask check doppler effect with Khan Academy links")
        sleep(1)
        let task = app.buttons["go-fx-task"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5) && task.label.contains("then Claude"), "the task row doesn't say Claude comes after: " + task.label)
        XCTAssertTrue(app.descendants(matching: .any)["go-lit"].firstMatch.exists, "the line isn't lit with the chip")
        // the line goes on after the chip (Dec 16): those words are the task's too
        let after = app.textFields["go-claude-after"].firstMatch
        XCTAssertTrue(after.waitForExistence(timeout: 5), "no field after the chip")
        after.tap()
        after.typeText("revision 30m")
        var joined = false
        for _ in 0..<10 where !joined { joined = app.buttons["go-fx-task"].firstMatch.label.contains("revision"); if !joined { usleep(500_000) } }
        XCTAssertTrue(joined, "the words after the chip aren't in the task: " + app.buttons["go-fx-task"].firstMatch.label)
        shot("fx-capture-claude")
        XCTAssertTrue(app.buttons["go-claude-chip"].firstMatch.exists, "no Claude chip")
        app.buttons["go-claude-chip"].firstMatch.tap()
        // waitForNonExistence: waitForExistence answers at once while the field is still fading out (train 16+17 run 3)
        XCTAssertTrue(words.waitForNonExistence(timeout: 5), "a tap on the chip doesn't take it off")
        XCTAssertEqual(field.value as? String, "physics summie tomorrow revision 30m", "the words after the chip didn't join the line")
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
        // the last switch of a strip that scrolls sideways: past an iPhone's right edge
        let strip = app.scrollViews.containing(.button, identifier: "go-type-do").firstMatch
        // (by its frame: isHittable fails the test for a button that is wholly off the screen)
        for _ in 0..<5 where capture.frame.maxX > app.frame.maxX { strip.swipeLeft() }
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
        if all.waitForExistence(timeout: 3) {
            for _ in 0..<5 where all.frame.maxX > app.frame.maxX { strip.swipeLeft() }
            all.tap()
        }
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
        // the iPad reads the row the arrows are on beside the list (Dec 16 2026): down to the note, its lines with the words
        guard !phone else { return }
        let preview = app.descendants(matching: .any)["go-preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "no preview beside the box's list")
        let lines = app.descendants(matching: .any)["go-preview-lines"].firstMatch
        var downs = 0
        while !lines.waitForExistence(timeout: 1) && downs < 12 { app.typeKey(.downArrow, modifierFlags: []); downs += 1 }
        XCTAssertTrue(lines.exists, "the note's lines with the words aren't read beside the list")
        shot("preview-note")
    }

    /// Lens's iPad half (Dec 15 2026): the flashcards that say the words (the shared backend's `lens`), here the sample Chemistry
    /// HL deck's "hydrofluoric acid, HF" card, under Flashcards; a pick opens the subject's Study page.
    func testLensFlashcards() {
        open("hydrofluoric")
        let card = app.buttons["go-fc-acids-hf"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no Flashcards row for the sample deck's HF card (a core without `lens`?)")
        let named = phone ? "phone-lens-go-cards" : "lens-go-cards"
        print("UISTEP \(Date().timeIntervalSince1970) \(named)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = named
        a.lifetime = .keepAlways
        add(a)
    }

    /// Search by meaning (Dec 16 2026, as the laptop's Ctrl K): a question in his own words that no note holds every word of
    /// finds Physics HL's notes through the G14 (`-NexusTestMeaning`: a made-up hub answers /v1/search), the row saying
    /// "by meaning"; the G14's loose one-word hit (Money ideas) is left out.
    func testFoundByMeaning() {
        app.terminate()
        app.launchArguments = ["-NexusClaudeDemo", "-NexusTestMeaning"]
        app.launch()
        let sampleAgain = app.buttons["Try with sample data"]
        if sampleAgain.offered(timeout: 10) { sampleAgain.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the relaunch")
        open("when should i practise exam questions")
        let byMeaning = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "by meaning")).firstMatch
        XCTAssertTrue(byMeaning.waitForExistence(timeout: 10), "the notes found by meaning, said so on the row")
        XCTAssertTrue(byMeaning.label.contains("Physics HL"), "Physics HL's notes: \(byMeaning.label)")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Money ideas · by meaning")).firstMatch.exists, "a loose one-word hit from the G14 is not added")
        shot("found-by-meaning")
    }

    /// Pictures found by what is in them (Dec 17 2026, Roadmap i6517sg3): the made-up G14 finds a photo taken in Chemistry and a
    /// slide a class recording took; each row shows the picture, small, and says the class it was taken in or where it is in the
    /// recording.
    func testFindsPicturesByWhatIsInThem() {
        app.terminate()
        app.launchArguments = ["-NexusClaudeDemo", "-NexusTestMeaning"]
        app.launch()
        let sampleAgain = app.buttons["Try with sample data"]
        if sampleAgain.offered(timeout: 10) { sampleAgain.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["today-list"].firstMatch.waitForExistence(timeout: 20), "Today isn't up after the relaunch")
        open("pink flask")
        let photo = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Taken in Chemistry HL, 16 Dec 2026, 10:20")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "the photo, with the class it was taken in")
        let slide = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "At 12:34 in the recording")).firstMatch
        XCTAssertTrue(slide.exists, "the recording's slide, with where it is in the recording")
        XCTAssertTrue(app.descendants(matching: .any)["found-pic"].firstMatch.exists, "each shows its picture")
        shot("found-pictures")
    }

    /// Through the Brain's links and dates (Dec 14 2026, the laptop's Ctrl K "Linked to …"): "what did I decide about physics this
    /// week" lists this week's Physics HL decision (the sample's, dated today), and the row opens Physics HL.
    func testLinkedDecisionsThisWeek() {
        open("what did I decide about physics this week")
        let row = app.buttons.matching(identifier: "go-linked").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no linked rows for a subject and a week")
        XCTAssertTrue(app.staticTexts["Linked to Physics HL · this week"].firstMatch.exists, "the group doesn't say what it walked")
        XCTAssertTrue(app.staticTexts["Do the waves questions before the mock."].firstMatch.exists, "this week's decision isn't listed")
        shot("linked-decisions")
        row.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "the box stayed open after the linked row")
        sleep(2)
        shot("linked-opened")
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

    /// Exams, from the box: the road, with each class subject to place or its day (ExamRoadTests places one).
    func testExamsFromTheBox() {
        open("exams")
        shot("exams-find")
        pick("go-p-exams", "Exams")
        XCTAssertTrue(app.buttons["road-paper"].firstMatch.waitForExistence(timeout: 8), "Exams shows no subject on the road")
        shot("exams")
    }

    /// settings + Tab (Dec 19 2026, as the laptop's Ctrl K and Alt+Space): Settings' sections by the find field's words, a typo
    /// forgiven; a pick opens Settings with those words in its find field, showing only what has them
    func testSettingsFromTheBox() {
        into("settings")
        XCTAssertTrue(app.buttons.matching(identifier: "go-fx-setting").count > 5, "every section with nothing typed")
        field.typeText("widgets")
        sleep(1)
        let hit = app.buttons.matching(identifier: "go-fx-setting").firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5) && hit.label.contains("Widgets"), "“widgets” doesn't find Widgets")
        XCTAssertEqual(app.buttons.matching(identifier: "go-fx-setting").count, 1, "only the section that has it")
        shot("fx-settings")
        pick("go-fx-setting", "Widgets in Settings")
        let widgets = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "home screen widgets")).firstMatch
        XCTAssertTrue(widgets.waitForExistence(timeout: 8), "Settings didn't open on Widgets")
        XCTAssertFalse(app.buttons["settings-smarthome"].firstMatch.exists, "Settings still shows sections without “widgets”")
        shot("fx-settings-opened")
    }

    /// a setting by its words with no settings + Tab (Dec 24 2026, as the laptop's Ctrl K)
    func testASettingByItsWords() {
        open("day starts")
        let hit = app.buttons.matching(identifier: "go-fx-setting").firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 8) && hit.label.contains("About"), "“day starts” doesn't find About")
        shot("setting-by-words")
        pick("go-fx-setting", "About in Settings")
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "day starts")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Settings didn't open on where the day starts")
        shot("setting-by-words-opened")
    }

    /// a feature by its name: its card, already found in Features (Dec 27 2026, as the laptop's Ctrl K)
    func testAFeatureByItsName() {
        open("smart home")
        let hit = app.buttons.matching(identifier: "go-feature").firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 8), "“smart home” doesn't find the feature")
        shot("feature-by-name")
        pick("go-feature", "the Smart home feature")
        XCTAssertTrue(app.descendants(matching: .any)["feat-card"].firstMatch.waitForExistence(timeout: 8), "Features didn't open on its card")
        shot("feature-by-name-opened")
    }
}

final class GoAnywherePhoneTests: GoAnywherePadTests {
    override class var forPhone: Bool { true }
}
