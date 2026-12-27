// covers: Sources/Ideas/**, NC/{Ideas,UsageShare,AtlasDoc,Roadmap,AskStatus,BrainShelf,BrainBand,ClaudeMemory}.swift, Sources/Claude/ClaudeMemoryView.swift, Sources/Claude/ClaudeSettings.swift, Sources/Claude/UsageSettings.swift, Sources/Common/Added.swift
import XCTest

/// Ideas (Sources/Ideas/): the screen from the sidebar on the iPad and from More on the iPhone, on the UI check's ideas
/// (-NexusTestIdeas: IdeasModel.seed), adding one, and Settings › Usage. Screenshots named "ideas-…" are printed in the ui-check log.
final class IdeasTests: XCTestCase {
    var app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas"] + extra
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

    func openIdeasFromSidebar(waitFor: String = "New · 2") {
        // the iPad has Ideas as an icon at the sidebar's foot (the new look)
        let row = app.buttons["sidebar-Ideas"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no Ideas row in the sidebar")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)[waitFor].firstMatch.waitForExistence(timeout: 15), "the seeded ideas didn't show")
    }

    func testIdeasIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        openIdeasFromSidebar()
        XCTAssertTrue(app.staticTexts["You wrote: “an app that reminds me to stretch every hour when im at the desk”"].firstMatch.exists)
        shot("ideas-ipad-list-light")
        writeWords("Make a playlist for the long drive", in: "ideas.input", app)
        app.buttons["ideas.add"].tap()
        // every add's bar (Added.swift): where it went, with Undo that takes just it out (one line through ideaAdd, Dec 10).
        // Looked for first: the bar lasts seconds, and on a slow simulator finding "New · 3" first took 16 s (train 13 run 1)
        XCTAssertTrue(app.staticTexts["Added “Make a playlist for the long drive” to Ideas"].firstMatch.waitForExistence(timeout: 15), "the bar doesn't say where it went")
        let undoAdd = app.buttons["toast-added-undo"].firstMatch
        XCTAssertTrue(undoAdd.exists, "no Undo on the bar")
        XCTAssertTrue(app.staticTexts["Make a playlist for the long drive"].firstMatch.exists, "the idea wasn't added")
        shot("ideas-ipad-added-light")
        undoAdd.tap()
        XCTAssertTrue(app.buttons["New · 2"].firstMatch.waitForExistence(timeout: 10), "Undo didn't take the idea out")
        // Settings › Usage
        // the keyboard stays up after Add (for the next idea) and covers the sidebar's lower half: put it away
        if app.keyboards.count > 0 {
            let hide = app.keyboards.buttons["Hide keyboard"]
            if hide.exists { hide.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.12)).tap() }
        }
        // Settings is an icon at the sidebar's foot (the new look)
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10) && settings.isHittable, "no Settings icon at the sidebar's foot")
        settings.tap()
        app.openSettingsSection("usage")
        let credits = app.staticTexts["Anthropic API credits"].firstMatch
        _ = credits.waitForExistence(timeout: 10)
        for _ in 0..<12 where !(credits.exists && credits.isHittable) { app.swipeUp() }
        // bring the Usage section up to the top of the screen (a full swipe here could carry it past the top, out of the list)
        if credits.isHittable {
            credits.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.18)))
            sleep(1)
        }
        // the picture first, so a failure below still shows what Settings held
        shot("ideas-ipad-settings-usage-light")
        XCTAssertTrue(credits.exists, "no Usage section in Settings")
        XCTAssertTrue(app.staticTexts["usage.api.parts"].waitForExistence(timeout: 5), "the laptop's spending wasn't added")
        XCTAssertTrue(app.staticTexts["Claude plan (Max)"].exists, "the laptop's plan reading didn't show")
        XCTAssertTrue(app.staticTexts["Current session (5 hours)"].exists)
    }

    func testIdeasFindIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        openIdeasFromSidebar()
        let find = app.searchFields["Find an idea"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10), "Ideas has no Find an idea field")
        find.tap()
        find.typeText("stretch desk")
        XCTAssertTrue(app.staticTexts["You wrote: “an app that reminds me to stretch every hour when im at the desk”"].firstMatch.waitForExistence(timeout: 5), "the idea with those words isn't found")
        shot("ideas-ipad-find")
        find.typeText(" zebra")
        XCTAssertTrue(app.descendants(matching: .any)["table-none"].firstMatch.waitForExistence(timeout: 5), "no word for none found")
    }

    func testIdeasIPadDark() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestDark"])
        openIdeasFromSidebar()
        shot("ideas-ipad-list-dark")
        openAtlas()
        shot("ideas-ipad-atlas-dark")
    }

    /// Roadmap's line of counts, back at the top of the list: a row scrolled away is not built, so it can't be read from further down.
    private func roadmapLine(says words: String, _ why: String, file: StaticString = #filePath, at row: UInt = #line) {
        let line = app.staticTexts["roadmap.line"].firstMatch
        for _ in 0..<6 where !(line.exists && line.isHittable) { app.swipeDown() }
        let right = app.staticTexts[words].firstMatch.waitForExistence(timeout: 10)
        XCTAssertTrue(right, "\(why): \(line.exists ? line.label : "the line isn't on screen")", file: file, line: row)
    }

    private func scrollDown(to thing: XCUIElement) {
        for _ in 0..<8 where !(thing.exists && thing.isHittable) { app.swipeUp(velocity: .slow) }
    }

    /// Roadmap at the top of Ideas (-NexusTestRoadmap: IdeasModel.roadmapAsks): his asks by where they stand, the question waiting
    /// on him answered in its box, and one moved from its menu (Undo on the bar).
    func testRoadmapIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap"])
        openIdeasFromSidebar(waitFor: "roadmap.line")
        let line = app.staticTexts["roadmap.line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no Roadmap at the top")
        XCTAssertEqual(line.label, "6 open asks: 1 waits on you, 2 with nobody on them, 1 built, shipping by itself")
        XCTAssertTrue(app.staticTexts["Asks you: Should WhatsApp sheets go in the subject's Sheets too?"].firstMatch.exists, "the question waiting on him")
        // each row says whether he or a Claude added it (Dec 12, Roadmap irmr59cr)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Added by'")).firstMatch.exists, "no Added by on the rows")
        shot("roadmap-ipad-light")
        // a wide iPad: a column beside the list says where the asks stand and what waits on him (Dec 10)
        let side = app.descendants(matching: .any)["roadmap.side"].firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 5), "no column beside Roadmap on a wide iPad")
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.side.waiting"].firstMatch.exists, "where it stands: Waits on you")
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.side.wait"].firstMatch.exists, "the question waiting on him")
        shot("roadmap-ipad-side-light")
        // his answer stays on the ask
        let ask = app.descendants(matching: .any)["roadmap.ask.rq1"].firstMatch
        let box = ask.buttons["roadmap.answer"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5), "no answer box")
        box.tap()
        writeWords("Yes, both", in: "roadmap.answer", app, tap: false)
        ask.buttons["roadmap.answer.send"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You answered' AND label ENDSWITH ': Yes, both'")).firstMatch.waitForExistence(timeout: 10), "the answer isn't on the ask")
        if app.keyboards.count > 0 { let hide = app.keyboards.buttons["Hide keyboard"]; if hide.exists { hide.tap() } }
        shot("roadmap-ipad-answered-light")
        // its menu: built, so it ships by itself
        let other = app.descendants(matching: .any)["roadmap.ask.rq2"].firstMatch
        other.buttons["roadmap.menu"].tap()
        let built = app.buttons["Built, ships by itself"].firstMatch
        XCTAssertTrue(built.waitForExistence(timeout: 5), "no Built in the menu")
        built.tap()
        roadmapLine(says: "6 open asks: 1 waits on you, 1 with nobody on it, 2 built, shipping by themselves", "the line didn't move")
        shot("roadmap-ipad-moved-light")
        // owner unclear (Dec 8): from the ⋯ menu, it comes first until he picks; one tap on Claude takes it back to Being built
        let rq4 = app.descendants(matching: .any)["roadmap.ask.rq4"].firstMatch
        scrollDown(to: rq4.buttons["roadmap.menu"])
        rq4.buttons["roadmap.menu"].tap()
        let unclearPick = app.buttons["Owner unclear"].firstMatch
        XCTAssertTrue(unclearPick.waitForExistence(timeout: 5), "no Owner unclear in the menu")
        unclearPick.tap()
        roadmapLine(says: "6 open asks: 1 owner unclear, 1 waits on you, 1 with nobody on it, 2 built, shipping by themselves", "the line didn't count it")
        scrollDown(to: rq4.buttons["roadmap.claude"])
        XCTAssertTrue(rq4.buttons["roadmap.claude"].exists, "an unclear ask doesn't ask whose it is")
        shot("roadmap-ipad-owner-unclear-light")
        let takeIt = app.descendants(matching: .any)["roadmap.ask.rq4"].firstMatch.buttons["roadmap.claude"]
        XCTAssertTrue(takeIt.waitForExistence(timeout: 5), "no Claude button on the unclear ask")
        takeIt.tap()
        roadmapLine(says: "6 open asks: 1 waits on you, 1 with nobody on it, 2 built, shipping by themselves", "Claude didn't take it")
        // last, as it scrolls: a later whose day came is with nobody on it, lower in the list (a List row off screen is never built)
        let later = app.staticTexts["University bridge courses"].firstMatch
        for _ in 0..<8 where !(later.exists && later.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(later.exists, "a later whose day came is with nobody on it")
    }

    /// Suggested (Dec 10, -NexusTestRoadmap -NexusTestSuggest): the daily run's suggestions at the top of Ideas, each with why and
    /// where a rule change goes; Accept takes one off (an ask now), Not now parks the other and the section goes.
    func testSuggestionsIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap", "-NexusTestSuggest"])
        openIdeasFromSidebar(waitFor: "suggestions.head")
        XCTAssertEqual(app.staticTexts["suggestions.head"].firstMatch.label, "Suggested · 2")
        let memo = app.descendants(matching: .any)["suggestion.sg1"].firstMatch
        XCTAssertTrue(memo.staticTexts["Project memory"].exists, "a rule change says where it goes")
        XCTAssertTrue(memo.staticTexts["Why: Dec 9-10: two iPad halves were missed until he asked"].exists, "and why")
        shot("suggestions-ipad-light")
        memo.buttons["suggestion.accept"].tap()
        // (Status and Roadmap's count line can sit below the fold, so this reads the section itself; NexusCore RoadmapTests checks a
        // suggestion isn't an ask until it is accepted)
        XCTAssertTrue(memo.waitForNonExistence(timeout: 10), "Accept takes it off Suggested")
        XCTAssertEqual(app.staticTexts["suggestions.head"].firstMatch.label, "Suggested · 1")
        app.descendants(matching: .any)["suggestion.sg2"].firstMatch.buttons["suggestion.reject"].tap()
        XCTAssertTrue(app.staticTexts["suggestions.head"].firstMatch.waitForNonExistence(timeout: 10), "Not now parks it and the section goes")
        shot("suggestions-ipad-decided-light")
    }

    /// Ideas › Brain (-NexusTestBrain: BrainView.seed): what was kept by day, one opened in full, then People and topics and a
    /// topic's page with its notes, Log and the things kept about it (an alias counts).
    func testBrainIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestBrain"])
        openIdeasFromSidebar()
        let brain = tab("Brain")
        XCTAssertTrue(brain.waitForExistence(timeout: 10), "no Brain in Ideas' switch")
        brain.tap()
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms Rao: the mock covers redox")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 15), "the kept note didn't show")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "A video on entropy")).firstMatch.exists, "the video")
        shot("brain-ipad-kept-light")
        kept.tap()
        XCTAssertTrue(app.descendants(matching: .any)["card-title"].firstMatch.waitForExistence(timeout: 10), "the item didn't open")
        shot("brain-ipad-item-light")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let show = app.segmentedControls["brain.show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 10), "no Kept | Linked switch")
        show.buttons["Linked"].tap()
        let chem = app.descendants(matching: .any)["brain.topic.Chemistry"].firstMatch
        // (below the map and the hubs Nexus makes itself)
        _ = chem.waitForExistence(timeout: 6)
        for _ in 0..<6 where !(chem.exists && chem.isHittable) { app.swipeUp() }
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "no Chemistry topic")
        shot("brain-ipad-topics-light")
        chem.tap()
        XCTAssertTrue(app.staticTexts["Filed the redox class and made 6 cards"].firstMatch.waitForExistence(timeout: 10), "the page's Log didn't show")
        for _ in 0..<4 where !app.staticTexts["2 things kept"].firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["2 things kept"].firstMatch.exists, "the note and the video (by its alias chem)")
        shot("brain-ipad-topic-light")
        // tags: "Claude research" lists only its pages, each saying how old its notes are; the old one says check what's new
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let research = app.descendants(matching: .any)["brain.tag.Claude research"].firstMatch
        for _ in 0..<6 where !(research.exists && research.isHittable) { app.swipeDown() }
        XCTAssertTrue(research.waitForExistence(timeout: 10), "no Claude research tag")
        research.tap()
        XCTAssertTrue(app.descendants(matching: .any)["brain.topic.Browser research"].firstMatch.waitForExistence(timeout: 10), "the tagged page")
        XCTAssertFalse(app.descendants(matching: .any)["brain.topic.Chemistry"].firstMatch.exists, "an untagged page is left out")
        let old = app.descendants(matching: .any)["brain.topic.Browser research"].firstMatch
        XCTAssertTrue(old.label.contains("check what's new"), "the old page says to check what's new: \(old.label)")
        shot("brain-ipad-tags-light")
        app.descendants(matching: .any)["brain.topic.Browser research"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["brain.page.asof"].firstMatch.waitForExistence(timeout: 10), "the page says how old its notes are")
        shot("brain-ipad-tagged-page-light")
        // Read later: pages kept with the laptop Browser's Read later; Done reading files one under Web (never deletes), with Undo
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(show.waitForExistence(timeout: 10), "no Brain switch after going back")
        show.buttons["Read later"].tap()
        let later = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Equilibrium explained")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 10), "the page kept to read later isn't listed")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms Rao: the mock covers redox")).firstMatch.exists, "Read later lists a note that isn't to read")
        shot("brain-ipad-read-later-light")
        later.tap()
        let done = app.buttons["brain.done-reading"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "no Done reading on a page to read")
        done.tap()
        let undo = app.buttons["brain.undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "Done reading gave no Undo")
        shot("brain-ipad-done-reading-light")
        undo.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 10), "Undo didn't put it back in Read later")
    }

    /// The band over the list (Dec 23 2026, BrainBandView): clusters from the backend's own graph once the list stands; a press keeps
    /// the list to one, and the line over it gives everything back.
    func brainBand(_ device: String) {
        let kept = { (words: String) in self.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
        XCTAssertTrue(app.descendants(matching: .any)["brain-count"].firstMatch.waitForExistence(timeout: 15), "no count on the band")
        let bed = app.buttons["brain-cluster.Bed alarm"].firstMatch
        XCTAssertTrue(bed.waitForExistence(timeout: 30), "no Bed alarm cluster on the band")
        shot("brain-\(device)-band-light")
        bed.tap()
        let off = app.buttons["brain-lit-off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 10), "a press didn't keep the list to the cluster")
        XCTAssertTrue(kept("Show the bed alarm's wake time").waitForExistence(timeout: 10), "its kept thing isn't listed")
        XCTAssertFalse(kept("the mock covers redox").exists, "something about another topic is still listed")
        shot("brain-\(device)-band-picked-light")
        off.tap()
        XCTAssertTrue(kept("the mock covers redox").waitForExistence(timeout: 10), "everything didn't come back")
        XCTAssertFalse(off.exists, "the line over the list stayed")
        // the band opens the whole map
        app.buttons["brain-open-map"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["brain.map"].firstMatch.waitForExistence(timeout: 20), "Map didn't open the map")
    }

    func testBrainBandIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestBrain"])
        openIdeasFromSidebar()
        XCTAssertTrue(tab("Brain").waitForExistence(timeout: 10), "no Brain in Ideas' switch")
        tab("Brain").tap()
        brainBand("ipad")
        app.terminate()
        launch(["-NexusTestBrain", "-NexusTestDark"])
        openIdeasFromSidebar()
        tab("Brain").tap()
        XCTAssertTrue(app.buttons["brain-cluster.Bed alarm"].firstMatch.waitForExistence(timeout: 30), "no band in dark")
        shot("brain-ipad-band-dark")
    }

    func testBrainBandPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        launch(["-NexusTestBrain"])
        let go = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 15), "no Go tab")
        go.tap()
        let tile = app.descendants(matching: .any)["sidebar-Ideas"].firstMatch
        var drags = 0
        while !(tile.waitForExistence(timeout: 2) && tile.isHittable) && drags < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            drags += 1
        }
        XCTAssertTrue(tile.exists, "no Ideas tile on Go")
        tile.tap()
        XCTAssertTrue(tab("Brain").waitForExistence(timeout: 15), "no Brain in Ideas' switch")
        tab("Brain").tap()
        brainBand("phone")
    }

    /// Brain's find (Dec 16, his "the search is not good"): "chem" lists the Chemistry page first, then what was kept, best match
    /// first: the note and the video (both about chem), not the bed-alarm idea.
    func testBrainFindIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestBrain"])
        openIdeasFromSidebar()
        let brain = tab("Brain")
        XCTAssertTrue(brain.waitForExistence(timeout: 10), "no Brain in Ideas' switch")
        brain.tap()
        let field = app.textFields["brain.find"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no find field")
        field.tap()
        field.typeText("chem")
        XCTAssertTrue(app.descendants(matching: .any)["brain.topic.Chemistry"].firstMatch.waitForExistence(timeout: 10), "the Chemistry page isn't offered")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ms Rao: the mock covers redox")).firstMatch.waitForExistence(timeout: 10), "the note about Chemistry isn't found")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "A video on entropy")).firstMatch.exists, "the video about chem isn't found")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "bed alarm")).firstMatch.exists, "something without the word was found")
        shot("brain-ipad-find-light")
    }

    /// Brain › What Claude knows (Dec 12 2026, the laptop's Brain home section and MemoryCard.tsx): Claude's memory topic
    /// "School" (seeded in claude/memory/) as a Brain page; a fact forgotten with a swipe and put back with Undo.
    func testBrainClaudeMemoryIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestBrain"])
        openIdeasFromSidebar()
        let brain = tab("Brain")
        XCTAssertTrue(brain.waitForExistence(timeout: 10), "no Brain in Ideas' switch")
        brain.tap()
        let show = app.segmentedControls["brain.show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 10), "no Kept | Linked switch")
        show.buttons["Linked"].tap()
        let topic = app.descendants(matching: .any)["brain-memory-topic"].firstMatch
        var n = 0
        while !topic.exists && n < 6 { app.swipeUp(); n += 1 }
        XCTAssertTrue(topic.waitForExistence(timeout: 10), "no What Claude knows topic on the Brain")
        shot("brain-ipad-claude-knows-light")
        topic.tap()
        let fact = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Takes Chemistry HL and Physics HL")).firstMatch
        XCTAssertTrue(fact.waitForExistence(timeout: 10), "the School topic's fact didn't show")
        // where each fact came from (Dec 14 2026): its chip says how often it was seen and opens its sources. The topic's Section
        // carries `mem-topic`, which every row inside it takes as its id, so the chips and sources are found by their words.
        let seen = app.buttons["seen 3 times"].firstMatch
        XCTAssertTrue(seen.waitForExistence(timeout: 5), "no seen 3 times chip beside the fact")
        XCTAssertTrue(app.buttons["from a Claude chat"].firstMatch.exists, "the one-source chip names where")
        seen.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Seen 3 times, first")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "the chip didn't open its sources")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS %@", "first · ")).firstMatch.exists, "no first source")
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS %@", "seen again · ")).firstMatch.exists, "no seen-again source")
        shot("brain-ipad-memory-sources-light")
        seen.tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5), "a second tap closes them")
        shot("brain-ipad-memory-light")
        fact.swipeLeft()
        let forget = app.buttons["Forget"].firstMatch
        XCTAssertTrue(forget.waitForExistence(timeout: 5), "no Forget on a swipe")
        forget.tap()
        let undo = app.buttons["mem-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 6), "forgetting gave no Undo")
        XCTAssertTrue(fact.waitForNonExistence(timeout: 5), "the fact is still there after Forget")
        undo.tap()
        XCTAssertTrue(fact.waitForExistence(timeout: 8), "Undo didn't bring the fact back")
    }

    /// a segment of Ideas' Ideas | Atlas switch (the sidebar also has an "Ideas" button)
    func tab(_ name: String) -> XCUIElement {
        let seg = app.segmentedControls["ideas.tabs"]
        return seg.exists ? seg.buttons[name] : app.buttons[name].firstMatch
    }

    func openAtlas() {
        let atlasTab = tab("Atlas")
        XCTAssertTrue(atlasTab.waitForExistence(timeout: 10), "no Ideas | Atlas switch")
        atlasTab.tap()
        // a tap that lands while the list is still settling can be lost (PR #110's second run): once more if the tab didn't switch
        if !app.staticTexts["atlas.findings"].firstMatch.waitForExistence(timeout: 6) && !atlasTab.isSelected { atlasTab.tap() }
        XCTAssertTrue(app.staticTexts["atlas.findings"].firstMatch.waitForExistence(timeout: 15), "the seeded Atlas didn't show")
    }

    /// Ideas › Atlas: the laptop's copy in atlas/atlas.json (seeded here), the open findings, ways to make it better by kind, and
    /// Add to Ideas putting one in Ideas.
    func testAtlasIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        openIdeasFromSidebar()
        openAtlas()
        XCTAssertEqual(app.staticTexts["atlas.findings"].firstMatch.label, "Needs attention · 2 open, 1 fixed")
        XCTAssertTrue(app.staticTexts["Sync conflicts are listed but can't be resolved"].firstMatch.exists, "an open finding")
        XCTAssertFalse(app.staticTexts["A full disk can empty a task file"].firstMatch.exists, "a fixed finding is left out")
        shot("ideas-ipad-atlas-light")
        let better = app.staticTexts["One chemistry model: a reaction opens in every tool"].firstMatch
        for _ in 0..<6 where !(better.exists && better.isHittable) { app.swipeUp() }
        XCTAssertTrue(better.isHittable, "no ways to make it better")
        XCTAssertFalse(app.staticTexts["Planner drag"].firstMatch.exists, "a shipped improvement is left out")
        shot("ideas-ipad-atlas-better-light")
        let integrations = app.buttons["Integrations"].firstMatch
        XCTAssertTrue(integrations.exists)
        integrations.tap()
        XCTAssertTrue(app.staticTexts["One mistakes deck across subjects"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["One chemistry model: a reaction opens in every tool"].firstMatch.exists, "only integrations")
        app.swipeDown(); app.swipeDown()
        let add = app.buttons.matching(identifier: "atlas.add").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5) && add.isHittable, "no Add to Ideas on screen")
        add.tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlas.inIdeas"].firstMatch.waitForExistence(timeout: 10), "the row didn't say In Ideas")
        tab("Ideas").tap()
        XCTAssertTrue(app.buttons["New · 3"].firstMatch.waitForExistence(timeout: 10), "the idea wasn't added")
        shot("ideas-ipad-atlas-added-light")
        // Where it runs (atlas.json `runs`): each feature under where it works with the Duo shut, the Duo's with its plan
        openAtlas()
        let duo = app.staticTexts["atlas.runs.duo"].firstMatch
        for _ in 0..<10 where !(duo.exists && duo.isHittable) { app.swipeUp() }
        XCTAssertTrue(duo.exists, "no Where it runs")
        XCTAssertTrue(app.staticTexts["atlas.runs.g14"].firstMatch.exists, "no G14 group")
        shot("ideas-ipad-atlas-runs-light")
    }

    /// Status on a wide iPad (RoadmapStatusCard at the top of the column beside Roadmap, AskStatus): the asks as a status reply, the
    /// line and every section in a status reply's order (the queued one with its run and landing time, waiting on you last), while
    /// the list keeps Roadmap on its first screen; a row goes to its ask in the list.
    func testRoadmapStatusIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap"])
        openIdeasFromSidebar(waitFor: "roadmap.line")
        let line = app.staticTexts["roadmap.status.line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no Status in the column beside Roadmap")
        XCTAssertEqual(line.label, "1 in the ship queue · next lands about today 6:20 PM · 1 landed today · 1 still building · 1 needs you")
        XCTAssertFalse(app.buttons["roadmap.status"].exists, "Status shown twice: in the list too")
        for k in ["queued", "landed", "building", "nobody", "needs"] {
            XCTAssertTrue(app.descendants(matching: .any)["roadmap.status.sec.\(k)"].firstMatch.exists, "no \(k) section")
        }
        // (text inside a Button is the button's label)
        let queued = app.buttons["roadmap.status.row.rq3"].firstMatch
        XCTAssertTrue(queued.label.contains("run 1 of 2 · lands about today 6:20 PM"), "the queued ask's place and time: \(queued.label)")
        shot("roadmap-status-ipad-light")
        queued.tap()
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.ask.rq3"].firstMatch.waitForExistence(timeout: 5), "the ask in the list")
    }

    func testRoadmapStatusIPadDark() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap", "-NexusTestDark"])
        openIdeasFromSidebar(waitFor: "roadmap.line")
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.status.sec.queued"].firstMatch.waitForExistence(timeout: 10), "no Status beside Roadmap")
        shot("roadmap-status-ipad-dark")
    }
}

/// The iPhone: Ideas is in More (the sidebar as a list).
final class IdeasPhoneTests: XCTestCase {
    /// Roadmap on the iPhone: the asks at the top of Ideas, the question waiting on him with its box.
    func testRoadmapPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas", "-NexusTestRoadmap"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let more = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        // Go's grid makes its tiles as they scroll near: drag up until the Ideas tile is there
        let row = app.descendants(matching: .any)["sidebar-Ideas"].firstMatch
        var drags = 0
        while !(row.waitForExistence(timeout: 2) && row.isHittable) && drags < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            drags += 1
        }
        XCTAssertTrue(row.exists, "no Ideas tile on Go")
        row.tap()
        // Roadmap heads the asks, below the add box, the sort row and Suggested: on the iPhone that can be just past the first
        // screen, where a List makes no rows (train 12 run 4), so drag the list a little at a time until its line is there
        let line = app.staticTexts["roadmap.line"].firstMatch
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "Ideas didn't open")
        var pulls = 0
        while !line.waitForExistence(timeout: pulls == 0 ? 8 : 2) && pulls < 5 {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            pulls += 1
        }
        XCTAssertTrue(line.exists, "no Roadmap at the top")
        XCTAssertEqual(line.label, "6 open asks: 1 waits on you, 2 with nobody on them, 1 built, shipping by itself")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "roadmap-phone"; a.lifetime = .keepAlways; add(a)
        print("UISTEP \(Date().timeIntervalSince1970) roadmap-phone")
        // Status under Roadmap's line, folded, then opened: the same sections as the laptop's (under, not above: a Status row
        // above the line pushed the line off the iPhone's first screen, train 12 run 3)
        let status = app.buttons["roadmap.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5), "no Status under Roadmap's line")
        if !status.isHittable { app.collectionViews.firstMatch.swipeUp() }
        status.tap()
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.status.sec.queued"].firstMatch.waitForExistence(timeout: 5), "Status didn't open")
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "roadmap-status-phone"; s.lifetime = .keepAlways; add(s)
        print("UISTEP \(Date().timeIntervalSince1970) roadmap-status-phone")
    }

    func testIdeasPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-NexusTestIdeas"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let more = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        more.tap()
        // Go's grid makes its tiles as they scroll near: drag up until the Ideas tile is there
        let row = app.descendants(matching: .any)["sidebar-Ideas"].firstMatch
        var drags = 0
        while !(row.waitForExistence(timeout: 2) && row.isHittable) && drags < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            drags += 1
        }
        XCTAssertTrue(row.exists, "no Ideas tile on Go")
        row.tap()
        XCTAssertTrue(app.buttons["New · 2"].firstMatch.waitForExistence(timeout: 15), "the seeded ideas didn't show")
        let shot = { (name: String) in
            print("UISTEP \(Date().timeIntervalSince1970) \(name)")
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; self.add(a)
        }
        shot("ideas-phone-list")
        app.swipeUp()
        shot("ideas-phone-list-lower")
        let atlas = app.buttons["Atlas"].firstMatch
        XCTAssertTrue(atlas.waitForExistence(timeout: 10), "no Ideas | Atlas switch on the iPhone")
        atlas.tap()
        XCTAssertTrue(app.staticTexts["atlas.findings"].firstMatch.waitForExistence(timeout: 15), "the seeded Atlas didn't show")
        shot("ideas-phone-atlas")
    }
}
