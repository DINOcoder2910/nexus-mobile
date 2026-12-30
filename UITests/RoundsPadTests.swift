// covers: Sources/Screens/SettingsView.swift, NC/SettingsFind.swift, Sources/Time/TimeViews.swift, Sources/Time/TimeTracker.swift, Sources/Recordings/RecordingsView.swift, Sources/Applications/ApplicationsView.swift, Sources/Applications/SeasonView.swift, Sources/Screens/FilesView.swift, Sources/Screens/DropView.swift
import XCTest

/// The Dec 4 2026 improvement rounds on the iPad: Settings has a find field that narrows its sections, the Time screen starts a
/// timer on one of today's tasks when none runs, and the Applications season. The screenshots ("rounds-…")
/// are printed in the ui-check log for the thread to show. Skips itself on the iPhone.
final class RoundsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestRecordings"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        XCTAssertTrue(app.otherElements["today-list"].waitForExistence(timeout: 15), "Today isn't up after the sample data")
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    /// a sidebar row by its title, scrolling the sidebar until it can be tapped
    func sidebarRow(_ title: String) -> XCUIElement {
        let row = app.buttons[title].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeUp(); tries += 1 }
        return row
    }

    func testSettingsFindNarrowsTheSections() {
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
        settings.tap()
        let field = app.searchFields["Find a setting"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Settings has no find field")
        shot("rounds-settings")
        field.tap()
        field.typeText("calendar")
        sleep(1)
        XCTAssertFalse(app.staticTexts["Data folder"].firstMatch.exists, "the data folder section still shows for \"calendar\"")
        shot("rounds-settings-find")
        field.typeText("zzz")
        XCTAssertTrue(app.staticTexts["settings-none"].firstMatch.waitForExistence(timeout: 5), "no \"No setting has that.\" for a word no section has")
        // a typo is forgiven when nothing matches as written (SettingsFind, the laptop's iwm6tf81)
        field.buttons["Clear text"].firstMatch.tap()
        // Clear text can leave the field without the keyboard (train 12 run 3: "Neither element nor any descendant has keyboard focus")
        field.tap()
        field.typeText("notifcation")
        sleep(1)
        XCTAssertFalse(app.staticTexts["settings-none"].firstMatch.exists, "\"notifcation\" found no section")
        XCTAssertFalse(app.staticTexts["Data folder"].firstMatch.exists, "the data folder section shows for \"notifcation\"")
        shot("pad-settings-find-typo")
    }

    func testTimeScreenStartsATimer() {
        let row = sidebarRow("Time")
        XCTAssertTrue(row.exists, "no Time row")
        row.tap()
        // a timer left running by an earlier test on this simulator (Messages' fake Kyra study session, joined) hides the Start rows: stop it first
        let stop = app.buttons["time-stop"].firstMatch
        if stop.waitForExistence(timeout: 5) { stop.tap(); sleep(1) }
        app.skipFocusQuestion()
        // the dial (Dec 22): today's tasks to pick from, and its one Start
        let start = app.buttons["time-dial-start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "the Time screen has no dial to start from")
        let task = app.buttons["time-task"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5), "the dial offers none of today's tasks")
        task.tap()
        app.buttons["time-dial-0"].firstMatch.tap()
        shot("rounds-time")
        start.tap()
        XCTAssertTrue(app.buttons["time-dial-start"].firstMatch.waitForNonExistence(timeout: 5), "the dial still offers Start while a timer runs")
        // Against the plan: today's estimated tasks with time spent against each estimate
        let plan = app.descendants(matching: .any)["time-plan-row"].firstMatch
        var tries = 0
        while !(plan.exists && plan.isHittable) && tries < 8 { app.swipeUpBesideTheDial(); tries += 1 }
        XCTAssertTrue(plan.exists, "no Against the plan rows for today's estimated tasks")
        shot("rounds-time-plan")
    }

    func testTimeAddToAClass() {
        let row = sidebarRow("Time")
        XCTAssertTrue(row.exists, "no Time row")
        row.tap()
        let add = app.buttons["time-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Time's bar has no Add time")
        add.tap()
        let chem = app.buttons["time-pick-ws-chemistry-hl"].firstMatch
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "Add time doesn't offer the classes")
        shot("rounds-time-add-pick")
        chem.tap()
        let save = app.navigationBars["Add time"].buttons["Add"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "no session sheet after picking a class")
        save.tap()
        let ses = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Chemistry HL: study")).firstMatch
        app.timeTab("Sessions")
        XCTAssertTrue(ses.waitForExistence(timeout: 10), "the class's time isn't a session of the day")
        shot("rounds-time-add-class")
    }

    func testRecordingsFindWhatWasSaid() {
        let row = sidebarRow("Recordings")
        XCTAssertTrue(row.exists, "no Recordings row")
        row.tap()
        let field = app.searchFields["Find what was said"].firstMatch
        // (where the bar is full iOS keeps the field behind its glass at the bar's end; the sidebar has one of its own, further left)
        if !field.waitForExistence(timeout: 5) {
            let glass = app.navigationBars.buttons.matching(NSPredicate(format: "label == 'Search'")).allElementsBoundByIndex.max { $0.frame.minX < $1.frame.minX }
            XCTAssertNotNil(glass, "no way to find in Recordings")
            glass?.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Recordings has no find field")
        field.tap()
        field.typeText("activities list friday")
        let hit = app.descendants(matching: .any)["rec-found"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "the meeting where it was said isn't found")
        XCTAssertTrue(hit.label.contains("0:17"), "the line with its clock: \(hit.label)")
        shot("rounds-recordings-find")
    }

    func testFilesSendsAFileToTheOtherDevices() {
        let row = sidebarRow("Files")
        XCTAssertTrue(row.exists, "no Files row")
        row.tap()
        let file = app.descendants(matching: .any)["file-inbox.yaml"].firstMatch
        // folders come first and the sample data has more of them now: swipe down the list to the file
        var down = 0
        while !(file.waitForExistence(timeout: 3) && file.isHittable) && down < 8 { app.swipeUp(); down += 1 }
        XCTAssertTrue(file.waitForExistence(timeout: 10), "Files doesn't list inbox.yaml")
        file.press(forDuration: 1.0)
        let send = app.buttons["files-send-drop"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "the file's menu has no Send to your other devices")
        shot("rounds-files-send-menu")
        send.tap()
        let drop = app.buttons["sidebar-drop"].firstMatch // its badge can change the label, so by id; it sits above Files
        var tries = 0
        while !(drop.exists && drop.isHittable) && tries < 8 { app.collectionViews.firstMatch.swipeDown(); tries += 1 }
        drop.tap()
        let item = app.descendants(matching: .any)["drop-item-inbox.yaml"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), "the copy isn't in Drop")
        shot("rounds-files-sent-drop")
        // and keep it in a class's folder, out of Drop
        item.press(forDuration: 1.0)
        // a submenu in a context menu may not carry its id: its title then
        var keep = app.buttons["drop-keep"].firstMatch
        if !keep.waitForExistence(timeout: 3) { keep = app.buttons["Keep it in…"].firstMatch }
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "the item's menu has no Keep it in")
        keep.tap()
        let chem = app.buttons["Chemistry HL"].firstMatch
        XCTAssertTrue(chem.waitForExistence(timeout: 5), "Keep it in doesn't list the classes")
        shot("rounds-drop-keep-menu")
        chem.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 10), "the file is still in Drop")
        shot("rounds-drop-kept")
    }

    func testApplicationsRunway() {
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["apps-tab"].waitForExistence(timeout: 10), "Applications didn't open")
        sleep(2)
        shot("rounds-apps-runway")
    }
}
