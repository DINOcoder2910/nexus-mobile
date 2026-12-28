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
        el("idea.i5k9m2aa").tap()
        XCTAssertTrue(words("an app that reminds me to stretch every hour when im at the desk").waitForExistence(timeout: 8), "his own words aren't beside the list")
        shot("ideas-ipad-list-light")
        writeWords("Make a playlist for the long drive", in: "ideas.input", app)
        app.buttons["ideas.add"].tap()
        // every add's bar (Added.swift): where it went, with Undo that takes just it out (one line through ideaAdd, Dec 10).
        // Looked for first: the bar lasts seconds, and on a slow simulator finding "New · 3" first took 16 s (train 13 run 1)
        XCTAssertTrue(app.staticTexts["Added “Make a playlist for the long drive” to Roadmap"].firstMatch.waitForExistence(timeout: 15), "the bar doesn't say where it went")
        let undoAdd = app.buttons["toast-added-undo"].firstMatch
        XCTAssertTrue(undoAdd.exists, "no Undo on the bar")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'idea.' AND label CONTAINS %@", "Make a playlist for the long drive")).firstMatch.exists, "the idea wasn't added")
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
        let find = app.searchFields["Find an ask"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10), "the Roadmap has no Find an ask field")
        find.tap()
        find.typeText("stretch desk")
        XCTAssertTrue(el("idea.i7h1c8zz").waitForNonExistence(timeout: 5), "Find left another idea in the list")
        XCTAssertTrue(el("idea.i5k9m2aa").exists, "the idea with those words isn't found")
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

    /// Anything on screen with these words in it (a row's words are its button's label).
    private func words(_ w: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", w)).firstMatch }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The Roadmap with its seeded asks (-NexusTestRoadmap: IdeasModel.roadmapAsks): what waits on him answered beside the list, one
    /// moved from its state's menu, and one that nobody knows whose it is given to Claude. How it is laid out: RoadmapLayoutTests.
    func testRoadmapIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap"])
        openIdeasFromSidebar(waitFor: "roadmap.ask.rq1")
        el("roadmap.ask.rq1").tap()
        let box = app.buttons["roadmap.answer"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 8), "no answer box beside the list")
        XCTAssertTrue(el("roadmap.waits").label.contains("Should WhatsApp sheets go"), "the question isn't there")
        box.tap()
        writeWords("Yes, both", in: "roadmap.answer", app, tap: false)
        app.buttons["roadmap.answer.send"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You answered' AND label ENDSWITH ': Yes, both'")).firstMatch.waitForExistence(timeout: 10), "the answer isn't on the ask")
        XCTAssertTrue(el("roadmap.state").label.contains("Being built"), "answered, it didn't go back to its thread")
        if app.keyboards.count > 0 { let hide = app.keyboards.buttons["Hide keyboard"]; if hide.exists { hide.tap() } }
        // another, moved from the menu of its state
        el("roadmap.ask.rq2").tap()
        let state = app.buttons["roadmap.state"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 5))
        state.tap()
        let built = app.buttons["Built, ships by itself"].firstMatch
        XCTAssertTrue(built.waitForExistence(timeout: 5), "no Built in the menu")
        built.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'roadmap.state' AND label CONTAINS 'Built'")).firstMatch.waitForExistence(timeout: 8), "it didn't move")
        // nobody knows whose it is: it asks, until he says
        el("roadmap.ask.rq5").tap()
        let who = el("roadmap.who")
        XCTAssertTrue(who.waitForExistence(timeout: 5), "no Who does it")
        who.buttons["Unclear"].tap()
        XCTAssertTrue(words("Whose is it, Claude").waitForExistence(timeout: 8), "an unclear ask doesn't ask whose it is")
        who.buttons["Claude"].tap()
        XCTAssertTrue(words("Whose is it, Claude").waitForNonExistence(timeout: 8), "Claude didn't take it")
    }

    /// Suggested (Dec 10, -NexusTestRoadmap -NexusTestSuggest): the daily run's suggestions at the top of Ideas, each with why and
    /// where a rule change goes; Accept takes one off (an ask now), Not now parks the other and the section goes.
    func testSuggestionsIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap", "-NexusTestSuggest"])
        openIdeasFromSidebar(waitFor: "roadmap.ask.rq1")
        tab("Suggestions").tap()
        XCTAssertTrue(app.staticTexts["suggestions.head"].firstMatch.waitForExistence(timeout: 10), "no suggestions in their tab")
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
        XCTAssertTrue(app.staticTexts["brain.item.title"].firstMatch.waitForExistence(timeout: 10), "the item didn't open")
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
        // where each fact came from (Dec 14 2026): a quiet line under it says how often it was seen and opens its sources. The topic's Section
        // carries `mem-topic`, which every row inside it takes as its id, so the lines and sources are found by their words.
        let seen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Seen 3 times, last")).firstMatch
        XCTAssertTrue(seen.waitForExistence(timeout: 5), "no Seen 3 times line under the fact")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "From a Claude chat")).firstMatch.exists, "the one-source line names where")
        seen.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Seen 3 times, first")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "the line didn't open its sources")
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

    /// a segment of the Roadmap's Asks | Suggestions | Brain | Map switch
    func tab(_ name: String) -> XCUIElement {
        let seg = app.segmentedControls["ideas.tabs"]
        return seg.exists ? seg.buttons[name] : app.buttons[name].firstMatch
    }

    func openAtlas() {
        let atlasTab = tab("Map")
        XCTAssertTrue(atlasTab.waitForExistence(timeout: 10), "no Map in the switch")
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
        XCTAssertTrue(add.waitForExistence(timeout: 5) && add.isHittable, "no Add to Roadmap on screen")
        add.tap()
        XCTAssertTrue(app.descendants(matching: .any)["atlas.inIdeas"].firstMatch.waitForExistence(timeout: 10), "the row didn't say On Roadmap")
        tab("Asks").tap()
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

    /// Project status, from ⋯: the asks as a status reply, the line and every section in its order (the queued one with its run and
    /// landing time, waiting on you last); a row opens its ask.
    func testRoadmapStatusIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-NexusTestRoadmap", "-NexusTestDark"])
        openIdeasFromSidebar(waitFor: "roadmap.ask.rq1")
        app.buttons["ideas.more"].firstMatch.tap()
        let open = app.buttons["Project status"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "no Project status under ⋯")
        open.tap()
        let line = app.staticTexts["roadmap.status.line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "Project status didn't open")
        XCTAssertEqual(line.label, "1 in the ship queue · next lands about today 6:20 PM · 1 landed today · 1 still building · 1 needs you")
        let queued = app.buttons["roadmap.status.row.rq3"].firstMatch
        XCTAssertTrue(queued.exists && queued.label.contains("run 1 of 2 · lands about today 6:20 PM"), "the queued ask's place and time: \(queued.label)")
        shot("roadmap-status-ipad-dark")
        queued.tap()
        XCTAssertTrue(app.buttons["roadmap.state"].firstMatch.waitForExistence(timeout: 8), "the row didn't open its ask")
        XCTAssertTrue(el("roadmap.ask.rq3").waitForExistence(timeout: 5), "the ask isn't in the list: its group stayed shut")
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
        // one quiet line under the ask box says how many, and the state of the project is under ⋯
        let line = app.descendants(matching: .any)["roadmap.line"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no line of counts over the asks")
        XCTAssertEqual(line.label, "6 open asks: 1 waits on you, 2 with nobody on them, 1 built, shipping by itself")
        app.buttons["ideas.more"].firstMatch.tap()
        let status = app.buttons["Project status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5), "no Project status under ⋯")
        status.tap()
        XCTAssertTrue(app.descendants(matching: .any)["roadmap.status.sec.queued"].firstMatch.waitForExistence(timeout: 8), "Project status didn't open")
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
        let atlas = app.segmentedControls["ideas.tabs"].buttons["Map"].firstMatch
        XCTAssertTrue(atlas.waitForExistence(timeout: 10), "no Map in the switch on the iPhone")
        atlas.tap()
        XCTAssertTrue(app.staticTexts["atlas.findings"].firstMatch.waitForExistence(timeout: 15), "the seeded Atlas didn't show")
        shot("ideas-phone-atlas")
    }
}
