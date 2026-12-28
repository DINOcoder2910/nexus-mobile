// covers: Sources/Screens/SmartHome*.swift, Sources/Screens/HomeItem.swift, Sources/Screens/SpeakersSection.swift, NC/SmartHome.swift, NC/Speakers.swift, Sources/Screens/SettingsView.swift
import XCTest

/// Smart home on the iPad (Settings › Smart home, SmartHomeView.swift): before any lights, how to add them; a wrong Access Secret
/// said in words; the right one brings the two lights; a light on, the wake-up light on with its time from the bed alarm, a schedule
/// added, removed and put back with Undo; Speakers, and which of them study music plays on (the iPhone's class has that too). `-NexusTestSmartHome` answers from SmartHomeDemo, never the hub.
final class SmartHomeTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-NexusTestSmartHome"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 30) { sample.tap() }
    }

    func shot(_ s: String) {
        print("UISTEP \(Date().timeIntervalSince1970) \(s)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = s
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Settings › Smart home. The first test on a cold simulator can lose the tap on the row (PR 178 run 1: Settings had just taken
    /// 50 s to settle, and the page was still Settings 18 s after the tap), so it is tapped once more when the page hasn't opened.
    func openSmartHome() {
        let settings = app.buttons["sidebar-Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
        settings.tap()
        let row = el("settings-section-smarthome")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Smart home in Settings")
        row.tap()
        let page = app.navigationBars["Smart home"].firstMatch
        if !page.waitForExistence(timeout: 10), row.exists { row.tap() }
        XCTAssertTrue(page.waitForExistence(timeout: 10), "Smart home didn't open")
    }

    func testSmartHomeIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        openSmartHome()

        // before any lights: how to add them, and the key fields
        let id = app.textFields["smarthome-key-id"].firstMatch
        XCTAssertTrue(id.waitForExistence(timeout: 10), "no Access ID field before any lights")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Smart Life'")).firstMatch.exists, "the steps don't name Smart Life")
        shot("smarthome-ipad-add-lights-light")
        id.tap()
        id.typeText("cid")
        let secret = app.secureTextFields["smarthome-key-secret"].firstMatch
        secret.tap()
        secret.typeText("wrong")
        el("smarthome-keys").tap()
        let note = app.staticTexts["smarthome-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10) && note.label.contains("Access ID or Secret"), "a wrong secret isn't said in words")

        // the right secret: the two lights
        secret.tap()
        secret.typeText("test-secret")
        el("smarthome-keys").tap()
        let lamp = el("smarthome-toggle-tuya:bfbbbbbbbbbbbb")
        XCTAssertTrue(lamp.waitForExistence(timeout: 10), "the lights didn't come")
        XCTAssertTrue(app.staticTexts["smarthome-lede"].firstMatch.label.contains("1 of 2 lights on"), "the lede doesn't count the lights on")
        lamp.tap()
        let lede = app.staticTexts["smarthome-lede"].firstMatch
        XCTAssertTrue(NSPredicate(format: "label CONTAINS '2 of 2 lights on'").evaluate(with: lede) || lede.waitForLabel("2 of 2 lights on"), "the desk lamp didn't turn on")

        // the wake-up light: on, with the first light, from 06:30 less 20 minutes
        let wake = app.switches["smarthome-wake-on"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5), "no wake-up light switch")
        wake.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let when = app.staticTexts["smarthome-wake-when"].firstMatch
        XCTAssertTrue(when.waitForLabel("From 06:10, full at 06:30"), "the wake-up light doesn't start 20 minutes before 06:30")
        shot("smarthome-ipad-light")

        // a schedule: the desk lamp off at 22:30; removed, then Undo puts it back
        let addRow = el("smarthome-add")
        for _ in 0..<6 where !(addRow.exists && addRow.isHittable) { app.slideOpenList() }
        addRow.tap()
        // (the form is longer than the button it replaces, and the bar with the last change's Undo lies over the page's foot)
        let save = el("smarthome-add-save")
        for _ in 0..<6 where !(save.exists && save.isHittable) { app.slideOpenList() }
        save.tap()
        let sched = app.staticTexts["smarthome-sched-s1x"].firstMatch
        XCTAssertTrue(sched.waitForExistence(timeout: 10) && sched.label == "Desk lamp off", "the schedule isn't in words")
        shot("smarthome-ipad-schedule-light")
        el("smarthome-sched-remove-s1x").tap()
        let undo = el("smarthome-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after removing")
        undo.tap()
        XCTAssertTrue(sched.waitForExistence(timeout: 10), "Undo didn't put the schedule back")
    }

    /// Speakers (SpeakersSection.swift, the page's last section): what plays, a HomePod played with a tap, Stop, Play on all.
    func testSpeakersIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        openSmartHome()
        XCTAssertTrue(app.textFields["smarthome-key-id"].firstMatch.waitForExistence(timeout: 10), "Smart home didn't open")

        let studyRoom = app.buttons["speakers-toggle-a"].firstMatch
        for _ in 0..<8 where !(studyRoom.exists && studyRoom.isHittable) { app.slideOpenList() }
        XCTAssertTrue(studyRoom.isHittable, "no Study Room under Speakers")
        // the swipes that bring Study Room into reach can take the section's first row (what plays) off the top, and a List
        // drops rows it scrolled away: back down a little until it is there again
        let now = el("speakers-now")
        for _ in 0..<3 where !now.exists { app.slideOpenList(up: false) }
        // run 9: the row was there but its own label didn't carry the words (a List row's id can land on the cell, the text on its
        // child): look for the words on screen too, and say what the row read
        let song = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Khruangbin'")).firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 5) && (now.label.contains("Khruangbin") || song.exists),
                      "what plays isn't shown (the row reads: \(now.exists ? now.label : "nothing"))")
        shot("smarthome-ipad-speakers-light")
        for _ in 0..<4 where !studyRoom.isHittable { app.slideOpenList() }

        studyRoom.tap()
        let stateA = app.staticTexts["speakers-state-a"].firstMatch
        XCTAssertTrue(stateA.waitForLabel("Playing"), "Study Room didn't start playing")
        let stop = el("speakers-stop")
        for _ in 0..<6 where !(stop.exists && stop.isHittable) { app.slideOpenList() }
        stop.tap()
        let stateB = app.staticTexts["speakers-state-b"].firstMatch
        XCTAssertTrue(stateB.waitForLabel("AirPlay"), "Stop didn't stop Study Room (2)")
        XCTAssertFalse(el("speakers-now").exists, "'now playing' stays with every speaker off")
        el("speakers-all").tap()
        let stateC = app.staticTexts["speakers-state-c"].firstMatch
        XCTAssertTrue(stateC.waitForLabel("Playing"), "Play on all didn't play the Beosound A5")
        app.studyMusic(shot: { self.shot("smarthome-ipad-study-music-" + $0) }, scroll: { self.app.slideOpenList() })
    }
}

/// Study music's speakers on the iPhone (Settings › Smart home › Speakers), the same steps as the iPad's.
final class SmartHomePhoneTests: XCTestCase {
    func testStudyMusicPhone() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-NexusTestSmartHome"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.waitForExistence(timeout: 30) { sample.tap() }
        // the Go tab, then Settings › Smart home
        let go = app.tabBars.buttons["Go"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
        // (the sample data lands on Today a moment after the tap and takes the app back from Go: ParityPhoneTests)
        _ = app.descendants(matching: .any)["today-list"].waitForExistence(timeout: 20)
        sleep(1)
        go.tap()
        let settings = app.buttons.matching(NSPredicate(format: "identifier == 'sidebar-settings' OR label == 'Settings'")).firstMatch
        for _ in 0..<8 where !(settings.exists && settings.isHittable) {
            if go.isSelected { app.swipeUp() } else { go.tap() }
            sleep(1)
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings on Go")
        settings.tap()
        // (Settings lists its sections, Dec 23: Smart home is a page of its own, or one row on its section's page)
        app.openSettingsSection("smarthome")
        let row = app.descendants(matching: .any)["settings-smarthome"].firstMatch
        if !app.navigationBars["Smart home"].firstMatch.waitForExistence(timeout: 5), row.exists { row.tap() }
        XCTAssertTrue(app.navigationBars["Smart home"].firstMatch.waitForExistence(timeout: 10), "Smart home didn't open")
        let studyRoom = app.buttons["speakers-toggle-a"].firstMatch
        for _ in 0..<12 where !(studyRoom.exists && studyRoom.isHittable) { app.swipeUp() }
        XCTAssertTrue(studyRoom.isHittable, "no Study Room under Speakers")
        app.studyMusic(shot: { name in
            print("UISTEP \(Date().timeIntervalSince1970) phone-smarthome-study-music-\(name)")
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = "phone-smarthome-study-music-" + name
            a.lifetime = .keepAlways
            self.add(a)
        }, scroll: { app.swipeUp(velocity: .slow) })
    }
}

private extension XCUIApplication {
    /// Speakers › Study music, from anywhere in the Speakers section: turned on, two HomePods picked, the last pick undone.
    func studyMusic(shot: (String) -> Void, scroll: () -> Void) {
        let words = staticTexts["speakers-study-words"].firstMatch
        let turnOn = buttons["speakers-study-on"].firstMatch
        for _ in 0..<8 where !(turnOn.exists && turnOn.isHittable) { scroll() }
        XCTAssertTrue(turnOn.isHittable, "study music off has no way to turn it on")
        XCTAssertTrue(words.waitForLabel("Study music is off"), "study music off isn't said")
        turnOn.tap()
        XCTAssertTrue(words.waitForLabel("Pick speakers"), "study music didn't turn on")
        buttons["speakers-study-a"].firstMatch.tap()
        XCTAssertTrue(words.waitForLabel("plays on Study Room"), "picking Study Room isn't said")
        buttons["speakers-study-b"].firstMatch.tap()
        XCTAssertTrue(words.waitForLabel("Study Room, Study Room (2)"), "the second HomePod didn't join")
        XCTAssertTrue(buttons["speakers-study-b"].firstMatch.isSelected, "a picked speaker doesn't look picked")
        shot("light")
        buttons["speakers-study-undo"].firstMatch.tap()
        XCTAssertTrue(words.waitForLabel("When a study timer starts, your study playlist plays here"), "Undo didn't go back to one speaker")
        XCTAssertFalse(buttons["speakers-study-b"].firstMatch.isSelected, "Undo left the second HomePod picked")
        XCTAssertTrue(buttons["speakers-study-a"].firstMatch.isSelected, "Undo let go of the first HomePod too")
    }
}

private extension XCUIElement {
    /// waits until the label holds the words
    func waitForLabel(_ words: String, timeout: TimeInterval = 10) -> Bool {
        let p = NSPredicate(format: "label CONTAINS %@", words)
        let e = XCTNSPredicateExpectation(predicate: p, object: self)
        return XCTWaiter().wait(for: [e], timeout: timeout) == .completed
    }
}
