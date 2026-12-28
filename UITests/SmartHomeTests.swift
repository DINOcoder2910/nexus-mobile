// covers: Sources/Screens/SmartHome*.swift, Sources/Screens/HomeItem.swift, Sources/Screens/SpeakersSection.swift, Sources/Screens/AppVolumesSection.swift, Sources/Printer/PrinterPart.swift, NC/SmartHome.swift, NC/Speakers.swift, Sources/Screens/SettingsView.swift, UITests/Support/SlidePage.swift
import XCTest

/// Smart home (SmartHomeView.swift) on the iPad, and on the iPhone below: adding the lights from nothing (a wrong Access Secret said in
/// words, a schedule removed and put back), the room with four lights (a lamp switched, a strip's colour, a schedule changed and put
/// back), the speakers and study music, and the printer opened from Smart home inside Settings and Back. `-NexusTestSmartHome` (no
/// lights yet) and `-NexusTestSmartHomeFull` (four) answer from SmartHomeDemo, never the hub. Screenshots "smarthome-ipad-…" and
/// "smarthome-iphone-…".
class SmartHomeTests: XCTestCase {
    let app = XCUIApplication()
    class var forPhone: Bool { false }
    private var phone: Bool { Self.forPhone }

    override func setUpWithError() throws {
        let onPhone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(onPhone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    private func shot(_ name: String) {
        let full = "smarthome-\(phone ? "iphone" : "ipad")-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    /// Smart home by Go anywhere
    private func open(_ arguments: [String]) {
        app.launchForTables(arguments)
        app.openPlace("smart home", "go-p-smarthome")
        XCTAssertTrue(app.navigationBars["Smart home"].firstMatch.waitForExistence(timeout: 15), "Smart home didn't open")
        XCTAssertTrue(app.el("smarthome-lede").waitForExistence(timeout: 10), "no room")
    }

    private func see(_ e: XCUIElement, _ why: String) { app.bringIntoPage(e, "Smart home", why) }

    /// waits until the thing says the words, as its label or (a name that opens) as its value
    private func says(_ e: XCUIElement, _ words: String, _ why: String) {
        let p = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words)
        let x = XCTNSPredicateExpectation(predicate: p, object: e)
        let ok = XCTWaiter().wait(for: [x], timeout: 12) == .completed
        XCTAssertTrue(ok, "\(why) (it reads: \(e.exists ? "\(e.label), \(e.value ?? "")" : "nothing"))")
    }

    /// a lamp's things, on the iPhone past the room's side until it is dragged there
    private func across(_ e: XCUIElement, _ why: String) {
        let w = app.windows.firstMatch.frame
        let room = app.el("smarthome-room")
        for _ in 0..<6 where !(e.exists && e.frame.minX >= w.minX && e.frame.maxX <= w.maxX) {
            // (above the sliders: a drag that starts on a lamp only scrolls)
            room.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: room.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(e.exists && e.frame.maxX <= w.maxX, why)
    }

    // ---- from nothing

    func testAddingTheLights() {
        open(["-NexusTestSmartHome"])
        says(app.el("smarthome-lede"), "No lights yet", "the room doesn't say it is empty")
        let first = app.buttons["smarthome-add-first"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10), "no Add lights in the empty room")
        shot("no-lights-light")
        first.tap()
        XCTAssertTrue(app.buttons["smarthome-add-close"].firstMatch.waitForExistence(timeout: 10), "Add lights didn't open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Smart Life'")).firstMatch.exists, "the steps don't name Smart Life")
        shot("add-lights-light")
        let id = app.textFields["smarthome-key-id"].firstMatch
        inSheet(id)
        id.tap()
        id.typeText("cid")
        let secret = app.secureTextFields["smarthome-key-secret"].firstMatch
        inSheet(secret)
        secret.tap()
        secret.typeText("wrong")
        let get = app.buttons["smarthome-keys"].firstMatch
        inSheet(get)
        get.tap()
        says(app.el("smarthome-keys-error"), "Access ID or Secret", "a wrong secret isn't said in the sheet")

        // the right secret: the sheet goes and the two lights are there
        inSheet(secret)
        secret.tap()
        secret.typeText("test-secret")
        inSheet(get)
        get.tap()
        let lamp = app.el("smarthome-toggle-tuya:bfbbbbbbbbbbbb")
        XCTAssertTrue(lamp.waitForExistence(timeout: 10), "the lights didn't come")
        let lede = app.el("smarthome-lede")
        says(lede, "1 of 2 lights on", "the room doesn't count the lights on")
        across(lamp, "the desk lamp isn't in the room")
        lamp.tap()
        says(lede, "All 2 lights on", "the desk lamp didn't turn on")

        // the wake-up light: on, with the first light, from 6:30am less 20 minutes
        let wake = app.switches["smarthome-wake-on"].firstMatch
        see(wake, "no wake-up light switch")
        wake.tap()
        says(app.el("smarthome-wake"), "from 6:10am, full at 6:30am", "the wake-up light doesn't start 20 minutes before")

        // a schedule: the desk lamp off at 10:30pm; removed, then Undo puts it back
        let add = app.buttons["smarthome-add"].firstMatch
        see(add, "no Add under By itself")
        add.tap()
        let save = app.buttons["smarthome-add-save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 8), "the schedule's form didn't open")
        see(save, "no Add in the schedule's form")
        save.tap()
        let sched = app.buttons["smarthome-sched-s1x"].firstMatch
        XCTAssertTrue(sched.waitForExistence(timeout: 10), "the schedule didn't come")
        XCTAssertEqual(sched.label, "Desk lamp off", "the schedule isn't in words")
        see(sched, "the schedule isn't on the page")
        sched.tap()
        let remove = app.buttons["smarthome-sched-remove-s1x"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 8), "an opened schedule has no Remove")
        see(remove, "Remove can't be reached")
        remove.tap()
        let undo = app.buttons["smarthome-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after removing")
        XCTAssertTrue(sched.waitForNonExistence(timeout: 8), "it wasn't removed")
        undo.tap()
        XCTAssertTrue(sched.waitForExistence(timeout: 10), "Undo didn't put the schedule back")
    }

    /// scrolls the sheet by a drag in the middle of the window until the thing is above the keyboard
    private func inSheet(_ e: XCUIElement) {
        let w = app.windows.firstMatch
        for _ in 0..<8 where !(e.exists && e.isHittable) {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(e.exists && e.isHittable, "not in the sheet: \(e)")
    }

    // ---- four lights

    func testTheRoomAndByItself() {
        open(["-NexusTestSmartHomeFull", "-NexusTestDark"])
        let lede = app.el("smarthome-lede")
        says(lede, "3 of 4 lights on", "the room doesn't count the lights on")
        XCTAssertTrue(app.el("speakers-toggle-a").waitForExistence(timeout: 10), "the speakers didn't come")
        shot("dark")

        // a lamp off and on
        let desk = app.buttons["smarthome-toggle-tuya:desk"].firstMatch, words = app.el("smarthome-state-tuya:desk")
        says(words, "60%, white", "the desk lamp's state isn't in words")
        across(desk, "no desk lamp in the room")
        desk.tap()
        says(words, "off", "the desk lamp didn't go off")
        says(lede, "2 of 4 lights on", "the count stayed")
        desk.tap()
        says(words, "60%, white", "the desk lamp didn't come back as it was")

        // the strip's colours
        let strip = app.buttons["smarthome-name-tuya:strip"].firstMatch
        across(strip, "no Bed strip in the room")
        strip.tap()
        let green = app.buttons["smarthome-shade-green"].firstMatch
        XCTAssertTrue(green.waitForExistence(timeout: 8), "the strip's colours didn't open")
        XCTAssertTrue(app.buttons["smarthome-shade-purple"].firstMatch.isSelected, "the colour it has isn't marked")
        shot("colours-dark")
        green.tap()
        let state = app.el("smarthome-state-tuya:strip")
        // (while a popover is open the page behind it may not be in the tree)
        if green.exists { app.navigationBars["Smart home"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap() }
        XCTAssertTrue(green.waitForNonExistence(timeout: 8), "the colours didn't close")
        says(state, "green", "the strip isn't green")

        // a schedule: not on Sundays, then put back
        let sched = app.buttons["smarthome-sched-s1"].firstMatch
        see(sched, "no schedule under By itself")
        says(sched, "every day", "the schedule doesn't say when")
        sched.tap()
        let sunday = app.buttons["smarthome-day-sun"].firstMatch
        XCTAssertTrue(sunday.waitForExistence(timeout: 8), "the schedule didn't open")
        see(sunday, "its days can't be reached")
        sunday.tap()
        XCTAssertFalse(sunday.isSelected, "Sunday is still picked")
        shot("schedule-dark")
        let save = app.buttons["smarthome-add-save"].firstMatch
        see(save, "no Save in the schedule")
        save.tap()
        let undo = app.buttons["smarthome-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after a change")
        XCTAssertFalse((sched.value as? String ?? "every day").contains("every day"), "the schedule still runs every day")
        undo.tap()
        says(sched, "every day", "Undo didn't put Sunday back")
    }

    func testSpeakers() {
        open(["-NexusTestSmartHomeFull"])
        let beosound = app.el("speakers-state-c")
        XCTAssertTrue(beosound.waitForExistence(timeout: 10), "the speakers didn't come")
        shot("light")
        let play = app.buttons["speakers-play-c"].firstMatch
        see(play, "a quiet speaker has no Play here")
        if phone { shot("scrolled-light") }
        play.tap()
        says(beosound, "Playing", "the Beosound A5 didn't start")
        let level = app.sliders["speakers-volume-c"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5), "a speaker that plays has no volume")
        XCTAssertGreaterThan(level.frame.width, 110, "its slider is too short to drag")
        see(level, "its volume can't be reached")
        level.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertNotEqual(level.value as? String, "30%", "the volume didn't move")
        let icon = app.buttons["speakers-toggle-c"].firstMatch
        XCTAssertTrue(icon.isSelected, "its icon isn't lit")
        icon.tap()
        says(beosound, "AirPlay", "a press on its icon didn't stop it")
        XCTAssertTrue(play.waitForExistence(timeout: 5), "Play here didn't come back")

        // all of them: what plays, and Play on all and Stop in the head
        let all = app.buttons["speakers-now"].firstMatch
        see(all, "no All speakers")
        says(all, "Khruangbin", "what plays isn't said")
        all.tap()
        let source = app.el("speakers-app")
        XCTAssertTrue(source.waitForExistence(timeout: 8), "All speakers didn't open what plays")
        see(source, "what plays can't be reached")
        XCTAssertTrue(app.el("speakers-delay").exists, "no Bluetooth delay")
        shot("all-speakers-light")
        all.tap()
        let stop = app.buttons["speakers-stop"].firstMatch
        see(stop, "no Stop while something plays")
        stop.tap()
        says(app.el("speakers-state-b"), "AirPlay", "Stop didn't stop Study Room (2)")
        says(all, "play Spotify", "it still says something plays")
        XCTAssertFalse(stop.exists, "Stop stays with every speaker off")
        let every = app.buttons["speakers-all"].firstMatch
        // (in a narrow column it is in the head's menu)
        if !every.exists { app.buttons["speakers-more"].firstMatch.tap() }
        XCTAssertTrue(every.waitForExistence(timeout: 5), "no Play on all")
        every.tap()
        says(beosound, "Playing", "Play on all didn't play the Beosound A5")

        studyMusic()
    }

    /// turned on, two HomePods picked, the last pick undone
    private func studyMusic() {
        let row = app.buttons["speakers-study"].firstMatch
        see(row, "no Study music")
        says(row, "starts with a study timer", "study music doesn't say what it does")
        app.switches["speakers-study-on"].firstMatch.tap()
        says(app.switches["speakers-study-on"].firstMatch, "1", "study music didn't turn on")
        row.tap()
        let words = app.staticTexts["speakers-study-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8), "Study music didn't open")
        says(words, "Pick speakers", "it doesn't ask for speakers")
        let a = app.buttons["speakers-study-a"].firstMatch, b = app.buttons["speakers-study-b"].firstMatch
        see(a, "no speakers to pick")
        a.tap()
        says(words, "plays on Study Room", "picking Study Room isn't said")
        b.tap()
        says(words, "Study Room, Study Room (2)", "the second HomePod didn't join")
        XCTAssertTrue(b.isSelected, "a picked speaker doesn't look picked")
        let undo = app.buttons["speakers-study-undo"].firstMatch
        see(undo, "no Undo after a pick")
        shot("study-music-light")
        undo.tap()
        says(words, "When a study timer starts, your study playlist plays here", "Undo didn't go back to one speaker")
        XCTAssertFalse(b.isSelected, "Undo left the second HomePod picked")
        XCTAssertTrue(a.isSelected, "Undo let go of the first HomePod too")
        says(row, "with a study timer, on Study Room", "the row doesn't say where it plays")
    }

    // ---- inside Settings

    /// the printer's name opens the printer's own page on top of Smart home, and Back comes back to it
    func testThePrinterFromSettings() {
        app.launchForTables(["-NexusTestSmartHomeFull"])
        if phone {
            let go = app.tabBars.buttons["Go"].firstMatch
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            // (the sample data lands on Today a moment after the tap and takes the app back from Go: ParityPhoneTests)
            _ = app.el("today-list").waitForExistence(timeout: 20)
            sleep(1)
            go.tap()
            let settings = app.buttons.matching(NSPredicate(format: "identifier == 'sidebar-settings' OR label == 'Settings'")).firstMatch
            for _ in 0..<8 where !(settings.exists && settings.isHittable) {
                if go.isSelected { app.swipeUp() } else { go.tap() }
                sleep(1)
            }
            settings.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 20), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        app.openSettingsSection("smarthome")
        let page = app.navigationBars["Smart home"].firstMatch
        let row = app.el("settings-smarthome")
        if !page.waitForExistence(timeout: 5), row.exists { row.tap() }
        XCTAssertTrue(app.el("smarthome-room").waitForExistence(timeout: 10), "Smart home didn't open")
        let printer = app.buttons["printer-open"].firstMatch
        XCTAssertTrue(printer.waitForExistence(timeout: 10), "no printer on Smart home")
        // (isHittable said no at every place of the page, twice, run 52296160020: a finger on its middle tells whether he can press it)
        app.bringIntoPage(printer, "Smart home", "the printer can't be reached", byPlace: true)
        shot("settings-light")
        app.pressPlace(printer)
        let its = app.navigationBars["3D printer"].firstMatch
        XCTAssertTrue(its.waitForExistence(timeout: 10), "the printer's page didn't open")
        its.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.el("smarthome-room").waitForExistence(timeout: 10), "Back didn't come back to Smart home")
        XCTAssertTrue(page.exists, "Back went past Smart home")
    }

    func testCompact() {
        open(["-NexusTestSmartHomeFull", "-NexusTestDark", "-NexusTestLayoutCompact"])
        XCTAssertTrue(app.el("speakers-toggle-a").waitForExistence(timeout: 10), "the speakers didn't come")
        shot("compact-dark")
    }
}

/// the same on the iPhone
final class SmartHomePhoneTests: SmartHomeTests {
    override class var forPhone: Bool { true }
}
