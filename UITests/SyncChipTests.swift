// covers: Sources/Sync/**, Sources/Screens/SyncSettings.swift, NC/Sync*.swift, Sources/Boards/BoardController+Live.swift, NC/{LiveBoard,HandwritingShare}.swift
import XCTest

/// The sync chip (the Nexus repo's docs/sync.md "The sync chip"): at the foot of the iPad's sidebar and on top of the iPhone's More,
/// in the laptop's words, opening Settings. `-NexusTestSyncChip <state>` shows the chip as it would be with no hub; without it (every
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
        if sample.waitForExistence(timeout: 20) { sample.tap() }
        if pad {
            XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20), "the sidebar isn't up")
        } else {
            let more = app.tabBars.buttons["More"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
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
        // a tap opens Settings, where Sync says more
        launch("problem")
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        XCTAssertEqual(chip.label, "Sync problem")
        chip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Sync"].firstMatch.waitForExistence(timeout: 15) || app.staticTexts["Settings"].firstMatch.waitForExistence(timeout: 5),
                      "the chip didn't open Settings")
        shot("sync-chip-\(device)-opens-settings")
        app.terminate()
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
            if sample.waitForExistence(timeout: 20) { sample.tap() }
            if !pad {
                let more = app.tabBars.buttons["More"]
                XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
                more.tap()
            }
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "no sync chip")
            chip.tap()
            let file = app.staticTexts["Drop/Boards backup.zip"].firstMatch
            for _ in 0..<8 where !(file.exists && file.isHittable) { app.swipeUp() }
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
            if sample.waitForExistence(timeout: 20) { sample.tap() }
            if !pad {
                let more = app.tabBars.buttons["More"]
                XCTAssertTrue(more.waitForExistence(timeout: 20), "no More tab")
                more.tap()
            }
            XCTAssertTrue(chip.waitForExistence(timeout: 20), "no sync chip")
            chip.tap()
            let fix = app.descendants(matching: .any)["sync-fix"].firstMatch
            for _ in 0..<8 where !(fix.exists && fix.isHittable) { app.swipeUp() }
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
}
