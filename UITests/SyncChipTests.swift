// covers: Sources/Sync/**, Sources/Screens/{SyncSettings,ActionsView}.swift, NC/Sync*.swift, Sources/Boards/BoardController+Live.swift, NC/{LiveBoard,HandwritingShare}.swift
import XCTest

/// The sync chip (the Nexus repo's docs/sync.md "The sync chip"): at the foot of the iPad's sidebar and on top of the iPhone's More,
/// in the laptop's words, opening the sync view (what's moving; Sync settings from there). `-NexusTestSyncChip <state>` shows the chip as it would be with no hub; without it (every
/// other test: sync is off) there is no chip. Screenshots "sync-chip-…".
class SyncChipChecks: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = false }

    var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func launch(_ state: String?) {
        app = XCUIApplication()
        app.launchArguments = state.map { ["-NexusTestSyncChip", $0] } ?? []
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 20) { sample.tap() }
        if pad {
            XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        } else {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
    }

    func shot(_ name: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    var chip: XCUIElement { app.descendants(matching: .any)["sync-chip"].firstMatch }

    func checkTheChip() {
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let device = pad ? "ipad" : "iphone"
        for (state, words) in [("offline", "Offline · 3 waiting"), ("insync", "In sync"), ("syncing", "Syncing 3"), ("conflicts", "2 conflicts")] {
            launch(state)
            XCTAssertTrue(chip.waitForExistence(timeout: 15), "no sync chip for \(state)")
            XCTAssertEqual(chip.label, words)
            shot("sync-chip-\(device)-\(state)")
            app.terminate()
        }
        // a tap opens the sync view, which links to Sync settings
        launch("problem")
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        XCTAssertEqual(chip.label, "Sync problem")
        chip.tap()
        XCTAssertTrue(app.staticTexts["xfer-head"].waitForExistence(timeout: 15), "the chip didn't open the sync view")
        let settings = app.buttons["Sync settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no link to Sync settings")
        settings.tap()
        XCTAssertTrue(app.staticTexts["Hub address"].firstMatch.waitForExistence(timeout: 15), "Sync settings didn't open")
        shot("sync-chip-\(device)-opens-settings")
        app.terminate()
    }

    /// A text found by its words (the file names carry an id of their own).
    func named(_ words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", words)).firstMatch
    }

    /// Drags the sync view's list up from its middle (held, so it stops where the finger does) until `target` is on screen.
    func bring(_ target: XCUIElement) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<6 where !(target.exists && target.isHittable) {
            let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.2)
        }
    }

    /// The sync view a minute into a busy cycle (`-NexusTestSyncChip syncing`: a film coming from Duo at 5 MB/s, a photo from the
    /// other phone or iPad, a deletion, a board tile going up; two done before): what goes each way, who sends, sizes, the bar,
    /// the speed and time left, today, the last transfers. Screenshots "sync-view-…".
    func checkWhatsMoving() {
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let device = pad ? "ipad" : "iphone"
        for dark in [false, true] {
            app = XCUIApplication()
            app.launchArguments = ["-NexusTestSyncChip", "syncing"] + (dark ? ["-NexusTestDark"] : [])
            app.launch()
            let sample = app.buttons["Try with sample data"]
            if sample.offered(timeout: 20) { sample.tap() }
            if !pad {
                // train 12: the iPhone's More tab is Go now; its status block carries the sync chip
                let go = app.tabBars.buttons["Go"]
                XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
                go.tap()
            }
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "no sync chip")
            chip.tap()
            let head = app.staticTexts["xfer-head"]
            XCTAssertTrue(head.waitForExistence(timeout: 15), "the sync view didn't open")
            let headWords = head.label
            XCTAssertTrue(headWords.hasPrefix("4 files, "), "the total left: \(headWords)")
            XCTAssertTrue(headWords.contains("MB/s"), "the speed: \(headWords)")
            // the demo film keeps coming at 5 MB/s, so a slow simulator reaches the view with under a minute left (train 12 run 9)
            XCTAssertTrue(headWords.contains("min left") || headWords.contains("minute left"), "the time left: \(headWords)")
            let inWords = app.staticTexts["xfer-lane-in"].label
            let outWords = app.staticTexts["xfer-lane-out"].label
            XCTAssertTrue(inWords.hasPrefix("3 files"), "three coming down: \(inWords)")
            XCTAssertTrue(outWords.hasPrefix("1 file"), "one going up: \(outWords)")
            let peers = app.staticTexts.matching(identifier: "xfer-peer").allElementsBoundByIndex.map { $0.label }
            XCTAssertTrue(peers.contains("sending 2 files"), "Duo sends two: \(peers)")
            XCTAssertTrue(peers.contains("sending 1 file"), "the other phone or iPad sends one: \(peers)")
            XCTAssertTrue(named("video.mov").waitForExistence(timeout: 5), "the film on its way")
            let details = app.staticTexts.matching(identifier: "xfer-detail").allElementsBoundByIndex.map { $0.label }
            XCTAssertTrue(details.contains { $0.hasPrefix("from Duo · ") && $0.contains(" of 612 MB") }, "the film's share, from Duo: \(details)")
            shot("sync-view-\(device)-\(dark ? "dark" : "light")")
            if !dark {
                // further down: today's totals and the last transfers
                let today = app.staticTexts["xfer-today-in"]
                bring(today)
                XCTAssertTrue(today.waitForExistence(timeout: 5), "today's totals")
                XCTAssertEqual(today.label, "1 file, 2.2 KB")
                XCTAssertEqual(app.staticTexts["xfer-today-out"].label, "1 file, 30 MB")
                let last = named("reading-list.md")
                bring(last)
                XCTAssertTrue(last.exists, "the last transfers")
                shot("sync-view-\(device)-lower")
            }
            app.terminate()
        }
    }

    /// Settings › Sync when a file is over the hub's 8 GB: it is listed under "Not synced" with why (`-NexusTestSyncChip toobig`).
    /// Screenshots "sync-toobig-…".
    func checkTooBig() {
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let device = pad ? "ipad" : "iphone"
        for dark in [false, true] {
            app = XCUIApplication()
            app.launchArguments = ["-NexusTestSyncChip", "toobig"] + (dark ? ["-NexusTestDark"] : [])
            app.launch()
            let sample = app.buttons["Try with sample data"]
            if sample.offered(timeout: 20) { sample.tap() }
            if !pad {
                let more = app.tabBars.buttons["Go"]
                XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
                more.tap()
            }
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "no sync chip")
            chip.tap()
            let file = app.staticTexts["Drop/Boards backup.zip"].firstMatch
            XCTAssertTrue(app.staticTexts["xfer-head"].waitForExistence(timeout: 15), "the chip didn't open the sync view")
            bring(file)
            XCTAssertTrue(file.waitForExistence(timeout: 10), "the file over the limit isn't under Not synced")
            let why = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Over 8 GB, too big for the hub'")).firstMatch
            XCTAssertTrue(why.exists, "no words saying why")
            shot("sync-toobig-\(device)-\(dark ? "dark" : "light")")
            app.terminate()
        }
    }

    /// Settings › Sync's "Fixed by itself" (`-NexusTestSyncChip fixed`): the conflicts the laptop and the hub fixed by themselves,
    /// newest first, in words. Screenshots "sync-fixed-…".
    func checkFixedByItself() {
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let device = pad ? "ipad" : "iphone"
        for dark in [false, true] {
            app = XCUIApplication()
            app.launchArguments = ["-NexusTestSyncChip", "fixed"] + (dark ? ["-NexusTestDark"] : [])
            app.launch()
            let sample = app.buttons["Try with sample data"]
            if sample.offered(timeout: 20) { sample.tap() }
            if !pad {
                let go = app.tabBars.buttons["Go"]
                XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
                go.tap()
            }
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "no sync chip")
            // the chip opens the sync view (what's moving), which lists Fixed by itself under it
            chip.tap()
            XCTAssertTrue(app.staticTexts["xfer-head"].waitForExistence(timeout: 15), "the chip didn't open the sync view")
            let fix = app.descendants(matching: .any)["sync-fix"].firstMatch
            bring(fix)
            XCTAssertTrue(fix.waitForExistence(timeout: 10), "no Fixed by itself rows")
            XCTAssertTrue(fix.label.contains("item by item"), "the newest fix first, in words: \(fix.label)")
            shot("sync-fixed-\(device)-\(dark ? "dark" : "light")")
            app.terminate()
        }
    }

    func checkNoChipWhileOff() {
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        launch(nil)
        sleep(2)
        XCTAssertFalse(chip.exists, "sync is off in the sample: no chip")
    }
}

/// The iPad's chip, at the foot of the sidebar.
final class SyncChipTests: SyncChipChecks {
    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        try super.setUpWithError()
    }

    func testTheChipSaysWhereSyncStands() { checkTheChip() }
    func testNoChipWhileSyncIsOff() { checkNoChipWhileOff() }
    func testAFileTooBigForTheHub() { checkTooBig() }
    func testConflictsFixedByThemselves() { checkFixedByItself() }
    func testTheSyncViewShowsWhatsMoving() { checkWhatsMoving() }

    /// History (the sidebar foot's clock) has what sync put right by itself too, under All alone. Screenshot "sync-fixed-history".
    func testHistoryHasSyncsOwnFixes() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch("fixed")
        let history = app.buttons["sidebar-history"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 20), "no History icon at the sidebar's foot")
        history.tap()
        let fix = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'item by item'")).firstMatch
        XCTAssertTrue(fix.waitForExistence(timeout: 15), "History doesn't list what sync fixed by itself")
        shot("sync-fixed-history")
        // (the bar has a Claude button too)
        app.segmentedControls.buttons["Claude"].firstMatch.tap()
        XCTAssertTrue(fix.waitForNonExistence(timeout: 10), "sync's fixes are nobody's: none under Claude")
    }
}

/// The iPhone's chip, on top of More.
final class SyncChipPhoneTests: SyncChipChecks {
    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        try super.setUpWithError()
    }

    func testTheChipSaysWhereSyncStands() { checkTheChip() }
    func testNoChipWhileSyncIsOff() { checkNoChipWhileOff() }
    func testAFileTooBigForTheHub() { checkTooBig() }
    func testConflictsFixedByThemselves() { checkFixedByItself() }
    func testTheSyncViewShowsWhatsMoving() { checkWhatsMoving() }
}
