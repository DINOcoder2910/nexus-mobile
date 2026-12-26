// covers: Sources/Boards/BoardController+{GoogleDocs,Space}.swift, NC/{GoogleDocLink,InsertSpace,TaskActivity}.swift, NC/Resources/activitycore.js, Sources/LiveActivity/WidgetShare.swift, Widgets/NexusHomeWidget.swift, Sources/Common/{TestHooks+Extras,CaptureSheet,TaskActivitySection}.swift, Sources/Screens/{G14Section,ShipLineSection}.swift, NC/{G14Status,ShipControl}.swift, Sources/Tutor/BoardRecorder.swift, Sources/Writing/WritingView.swift, Sources/Sync/HubAsk.swift, @board
import XCTest
import UIKit

/// The last iPad and iPhone extras, on the UI check's made-up hub (Sources/Common/TestHooks+Extras.swift; nothing reaches a network):
/// - a block linked to a Google Doc ("Redox notes"): the board's Google Docs panel with the hub's status and the Doc's versions, Sync now;
/// - a task's Activity (the Redox worksheet's panel): the hub's history in the laptop's words ("Renamed from “Redox sheet”");
/// - Settings › Home Screen widgets: the widget key to copy;
/// - on the iPhone, the board's tool pill (the Nov 20 mockup): the picked tool tapped again opens its sheet, + holds Insert.
/// iPad here, the iPhone in ExtrasPhoneTests below; the "extras-…" screenshots are printed into the ui-check log.
class ExtrasTests: XCTestCase {
    var app = XCUIApplication()
    class var forPhone: Bool { false }
    var device: String { Self.forPhone ? "phone" : "ipad" }

    override func setUpWithError() throws {
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = Self.forPhone ? .portrait : .landscapeLeft
    }

    func launch(_ args: [String], dark: Bool) {
        app = XCUIApplication()
        app.launchArguments = args + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 8) { sample.tap() }
    }

    func shot(_ name: String) {
        let full = "extras-\(device)-" + name
        print("UISTEP \(Date().timeIntervalSince1970) \(full)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = full
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func text(containing words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func gone(_ e: XCUIElement, _ timeout: TimeInterval = 5) -> Bool {
        XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: e)], timeout: timeout) == .completed
    }

    /// Whether `e` is on screen (inside `box`, else the window), from its frame. `isHittable` threw now and then on the iPad
    /// ("Activation point invalid", "No matches found for … Alert") and failed the test with it (docs/ci-lessons.md, Nov 24).
    func shown(_ e: XCUIElement, in box: XCUIElement? = nil) -> Bool {
        guard e.exists else { return false }
        let f = e.frame
        guard !f.isEmpty else { return false }
        // the window less its bars (a navigation bar at the top, a tab bar at the foot of the iPhone) or the box's own frame
        let w = app.windows.firstMatch.frame
        let area = box.map { $0.exists ? $0.frame.insetBy(dx: 0, dy: 8) : .zero }
            ?? CGRect(x: w.minX, y: w.minY + 100, width: w.width, height: max(0, w.height - 200))
        return area.contains(CGPoint(x: f.midX, y: f.midY))
    }

    /// Swipes up (then down) until `e` is on screen and can be tapped, bounded.
    func reveal(_ e: XCUIElement) {
        var n = 0
        while !shown(e) && n < 8 { app.swipeUp(velocity: .slow); n += 1 }
        n = 0
        while !shown(e) && n < 8 { app.swipeDown(velocity: .slow); n += 1 }
    }

    // MARK: Google Docs

    func googleDocs(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(["-NexusTestExtras"], dark: dark)
        // the hook opens the board, then the block's panel
        let head = el("gdocs-head")
        let up = head.waitForExistence(timeout: 60)
        shot("gdocs-\(mode)")
        XCTAssertTrue(up, "the Google Docs panel didn't open")
        XCTAssertEqual(head.label, "Redox notes", "the panel doesn't name the linked Doc")
        XCTAssertTrue(text(containing: "In step").waitForExistence(timeout: 15), "the panel doesn't show the hub's last round")
        // inside the panel's own list: a swipe on the screen's middle may land on the sheet's head. The list is found by any of its
        // rows (the head scrolls out of it, and a row SwiftUI hasn't made yet doesn't exist)
        let list = app.collectionViews.containing(NSPredicate(format: "identifier BEGINSWITH 'gdocs-'")).firstMatch
        let versions = el("gdocs-version-0")
        var n = 0
        while !shown(versions, in: list) && n < 6 && list.exists { list.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(versions.waitForExistence(timeout: 15), "the Doc's recent edits didn't show")
        shot("gdocs-versions-\(mode)")
        // back up to Sync now, which went out of the list on the way down
        let sync = el("gdocs-sync")
        n = 0
        while !shown(sync, in: list) && n < 6 && list.exists { list.swipeDown(velocity: .slow); n += 1 }
        XCTAssertTrue(sync.exists, "no Sync now")
        if sync.exists { sync.tap() }
        sleep(2)
        // the head can be scrolled out of the list (and so not exist) after the swipes down to the versions
        let headAfter = el("gdocs-head")
        if headAfter.waitForExistence(timeout: 5) { XCTAssertEqual(headAfter.label, "Redox notes", "Sync now lost the link") }
        let done = app.navigationBars["Google Docs"].buttons["Done"].firstMatch
        if done.exists { done.tap() }
        sleep(1)
    }

    // MARK: Activity and widgets

    func activity(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(["-NexusTestExtrasTask"], dark: dark)
        let toggle = el("panel-activity-toggle")
        XCTAssertTrue(toggle.waitForExistence(timeout: 40), "the Redox worksheet's panel didn't open")
        reveal(toggle)
        toggle.tap()
        let renamed = text(containing: "Renamed from")
        let shown = renamed.waitForExistence(timeout: 20)
        reveal(renamed)
        shot("activity-\(mode)")
        XCTAssertTrue(shown, "the Activity didn't show the hub's history")
        XCTAssertTrue(renamed.label.contains("Redox sheet"), "the rename doesn't name the old title: \(renamed.label)")
        XCTAssertTrue(renamed.label.contains("Claude"), "the rename doesn't say who: \(renamed.label)")
        XCTAssertTrue(text(containing: "Added").exists, "no Added row")
    }

    func openSettings() {
        if Self.forPhone {
            app.tabBars.buttons["Go"].tap()
            let row = app.buttons["Settings"].firstMatch
            var n = 0
            while !(row.exists && row.isHittable) && n < 8 { (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement).swipeUp(); n += 1 }
            row.tap()
        } else {
            let settings = app.buttons["sidebar-Settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings icon at the sidebar's foot")
            settings.tap()
        }
        sleep(2)
    }

    /// Settings further down. On the iPhone by the rows' left margin: a swipe from the window's middle that starts on the voice's Speed
    /// slider moves nothing, and the page stayed there for every swipe after it (train 19).
    func scrollSettings() {
        guard Self.forPhone else { app.slideOpenList(); return }
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.055, dy: 0.72))
        let to = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.055, dy: 0.32))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1)
    }

    func widgets(dark: Bool) {
        let mode = dark ? "dark" : "light"
        // close the task panel
        for name in ["Done", "Close"] where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap(); sleep(1); break }
        openSettings()
        app.openSettingsSection("widgets")
        let copy = el("widget-copy-key")
        var n = 0
        while !shown(copy) && n < 40 { scrollSettings(); n += 1 }
        XCTAssertTrue(copy.exists, "Settings has no Home Screen widgets section (is the extension in the app?)")
        guard copy.exists else { shot("widgets-missing-\(mode)"); return }
        copy.tap()
        XCTAssertTrue(app.buttons["Widget key copied"].firstMatch.waitForExistence(timeout: 5), "the key wasn't copied")
        // the switch sits under the copy row, below the screen's edge when the section is the last thing scrolled to
        let on = el("widget-on")
        n = 0
        while !shown(on) && n < 6 { app.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(on.waitForExistence(timeout: 5), "no Keep the widgets up to date")
        shot("widgets-\(mode)")
        // off again: the next tests on this simulator (the Live Activity's) run without the widget file being written
        let toggle = app.switches["widget-on"].firstMatch
        if toggle.exists && (toggle.value as? String) == "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -30, dy: 0)).tap() }
    }

    func testGoogleDocsLight() { googleDocs(dark: false) }
    func testGoogleDocsDark() { googleDocs(dark: true) }
    func testActivityAndWidgetsLight() { activity(dark: false); widgets(dark: false) }
    func testActivityAndWidgetsDark() { activity(dark: true); widgets(dark: true) }
    func testWhatRunsOnTheG14() { g14(dark: false); g14(dark: true) }

    /// Settings › Sync › What runs on the G14, from the made-up hub's machine block (TestHooks+Extras "/v2/status")
    func g14(dark: Bool) {
        let mode = dark ? "dark" : "light"
        launch(["-NexusTestExtrasTask"], dark: dark)
        _ = el("panel-activity-toggle").waitForExistence(timeout: 40)
        for name in ["Done", "Close"] where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap(); sleep(1); break }
        openSettings()
        app.openSettingsSection("sync")
        let first = app.descendants(matching: .any).matching(identifier: "g14-row").firstMatch
        var n = 0
        while !shown(first) && n < 40 { scrollSettings(); n += 1 }
        XCTAssertTrue(first.exists, "Settings › Sync has no What runs on the G14 rows")
        guard first.exists else { shot("g14-missing-\(mode)"); return }
        XCTAssertTrue(first.label.contains("Memory: 8.6 of 15.4 GB in use"), "the memory row: \(first.label)")
        let shipping = app.descendants(matching: .any).matching(identifier: "g14-row").matching(NSPredicate(format: "label CONTAINS 'Shipping: Show what runs on the G14'")).firstMatch
        XCTAssertTrue(shipping.exists, "no ship queue row")
        scrollSettings()
        shot("g14-\(mode)")
        // Shipping (ShipLineSection): where ships run and how hard, then the four lanes; it replaced the "Ship queue on the G14" list
        let g14 = app.descendants(matching: .any).matching(identifier: "shipline-g14-state").firstMatch
        n = 0
        while !(shown(g14) && el("shipline-duo-state").exists) && n < 10 { scrollSettings(); n += 1 }
        XCTAssertTrue(g14.exists, "Settings › Sync has no Shipping section")
        XCTAssertTrue(g14.label.contains("Testing"), "the G14 is testing c8ghjr: \(g14.label)")
        // the lanes really at work, over both machines and on each
        let lanesNow = el("shipline-now")
        XCTAssertTrue(lanesNow.exists && lanesNow.label.contains("5 lanes running now") && lanesNow.label.contains("G14 3 · Duo 2"), "the lanes at work now: \(lanesNow.label)")
        let bat = el("shipline-battery")
        XCTAssertTrue(bat.exists && bat.label.contains("72"), "the G14's battery: \(bat.label)")
        XCTAssertTrue(el("shipline-g14-what").label.contains("Flat out until 20%"), "the cycle's words: \(el("shipline-g14-what").label)")
        let duo = el("shipline-duo-state")
        XCTAssertTrue(duo.label.contains("Testing") && !duo.label.contains("GitHub on project pages"), "the Duo testing, its branch a card instead: \(duo.label)")
        shot("g14-shipping-\(mode)")
        // the G14 to Full power: the words follow and the file says so
        app.segmentedControls.matching(identifier: "shipline-g14-mode").buttons["Full"].firstMatch.tap()
        let fullWords = app.descendants(matching: .any).matching(identifier: "shipline-g14-what").matching(NSPredicate(format: "label CONTAINS 'no battery waits'")).firstMatch
        XCTAssertTrue(fullWords.waitForExistence(timeout: 5), "Full power's words: \(el("shipline-g14-what").label)")
        let queued = app.descendants(matching: .any).matching(identifier: "shipline-chip").matching(NSPredicate(format: "label CONTAINS 'Urgent: goes first'")).firstMatch
        n = 0
        while !shown(queued) && n < 6 { scrollSettings(); n += 1 }
        XCTAssertTrue(queued.exists, "Shipping has no urgent branch in Waiting")
        // a card that failed says how many times and how long it has been trying (the queue's count in g14.json)
        XCTAssertTrue(queued.label.contains("failed 2 times") && queued.label.contains("trying for 1 d 3 h"), "the urgent one's tries: \(queued.label)")
        // (the lanes are a List row of their own: not in the tree until scrolled to, so this waits for the Waiting card above)
        let duoCard = app.descendants(matching: .any).matching(identifier: "shipline-chip").matching(NSPredicate(format: "label CONTAINS 'GitHub on project pages' AND label CONTAINS 'on the Duo'")).firstMatch
        XCTAssertTrue(duoCard.exists, "the Duo's branch is a card in Testing")
        // Didn't ship is the third lane: past the screen's edge on an iPhone, but in the tree (the lanes aren't lazy)
        let failed = app.descendants(matching: .any).matching(identifier: "shipline-chip").matching(NSPredicate(format: "label CONTAINS 'back with its thread to fix'")).firstMatch
        XCTAssertTrue(failed.exists, "no failed branch in Didn’t ship")
        XCTAssertTrue(failed.label.contains("failed once") && failed.label.contains("trying for 2 d 5 h"), "the failed one's tries: \(failed.label)")
        shot("g14-queue-\(mode)")
    }
}

final class ExtrasPhoneTests: ExtrasTests {
    override class var forPhone: Bool { true }

    /// The board's tool pill: the pen picked, tapped again for its sheet (kind, Width, Colour), the eraser's sheet, and + for Insert.
    func pill(dark: Bool) {
        let mode = dark ? "dark" : "light"
        // no -board.tool: a launch argument outranks what the app writes to UserDefaults, so the tool could never change
        launch(["-NexusTestExtras", "-board.penKind", "pen"], dark: dark)
        // the hook opens the block's Google Docs panel over the board: close it first
        // (its look on the iPhone: the iPad's own test checks the rest of the panel)
        if el("gdocs-head").waitForExistence(timeout: 60) {
            sleep(1)
            shot("gdocs-\(mode)")
            XCTAssertEqual(el("gdocs-head").label, "Redox notes", "the panel doesn't name the linked Doc")
            let done = app.navigationBars["Google Docs"].buttons["Done"].firstMatch
            if done.exists { done.tap() }
            sleep(2)
        }
        let pill = el("phone-tool-pill")
        XCTAssertTrue(pill.waitForExistence(timeout: 20), "no tool pill on the iPhone's board")
        shot("pill-\(mode)")
        let pen = app.buttons["phone-tool-pen"].firstMatch
        XCTAssertTrue(pen.exists, "no pen in the pill")
        // an earlier test may have left another tool picked: one tap picks the pen, the next opens its sheet
        if !pen.isSelected { pen.tap(); sleep(1) }
        XCTAssertTrue(pen.isSelected, "the pen isn't shown picked in the pill")
        pen.tap()
        let sheet = el("phone-tool-sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the picked pen tapped again didn't open its sheet")
        sleep(1)
        shot("pill-pen-sheet-\(mode)")
        XCTAssertTrue(el("phone-tool-widths").exists, "the pen's sheet has no widths")
        XCTAssertTrue(el("phone-tool-colours").exists, "the pen's sheet has no colours")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Colour'")).count, 10)
        let done = el("phone-tool-sheet-done")
        if done.exists { done.tap() }
        XCTAssertTrue(gone(sheet), "Done didn't close the sheet")
        // the eraser: one tap picks it, the next opens its sheet
        let eraser = app.buttons["phone-tool-eraser"].firstMatch
        eraser.tap()
        sleep(1)
        XCTAssertTrue(eraser.isSelected, "the eraser wasn't picked")
        eraser.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the eraser's sheet didn't open")
        sleep(1)
        shot("pill-eraser-sheet-\(mode)")
        if done.exists { done.tap() }
        _ = gone(sheet)
        // + : Insert's sheet (a menu there brought the keyboard up over itself on iOS 26: docs/ci-lessons.md)
        let plus = el("phone-tool-plus")
        XCTAssertTrue(plus.waitForExistence(timeout: 5) && plus.isHittable, "no + in the pill")
        plus.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "+ didn't open Insert's sheet")
        let space = app.buttons["Insert space"].firstMatch
        let up = space.waitForExistence(timeout: 5) && space.isHittable
        sleep(1)
        shot("pill-insert-\(mode)")
        XCTAssertTrue(up, "Insert's sheet has no Insert space")
        XCTAssertTrue(app.buttons["Text"].firstMatch.exists && app.buttons["Rectangle"].firstMatch.exists, "Insert's sheet lacks Text or the shapes")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard came up with Insert's sheet")
        // Insert space: the sheet goes and the pill shows the tool picked
        if up { space.tap() }
        // a slow simulator spends ~4 s on one existence check, so 5 s saw the sheet once mid-close (train 12 run 8)
        XCTAssertTrue(gone(sheet, 12), "Insert space didn't close the sheet")
        XCTAssertTrue(app.buttons["phone-tool-space"].firstMatch.waitForExistence(timeout: 5), "Insert space isn't picked in the pill")
        sleep(1)
        XCTAssertTrue(plus.isHittable, "+ went off the pill's edge with Insert space's button in it")
    }

    // the panel is checked and pictured by pill() on the iPhone: one launch less each
    override func testGoogleDocsLight() {}
    override func testGoogleDocsDark() {}
    func testPillLight() { pill(dark: false) }
    func testPillDark() { pill(dark: true) }
}

extension XCUIApplication {
    /// Settings on the iPad has two lists side by side, and `swipeUp` starts between them and moves neither: this moves the open
    /// section's own list, the one on the right (Dec 26, PR 254).
    func slideOpenList(up: Bool = true) {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              let list = collectionViews.allElementsBoundByIndex.max(by: { $0.frame.midX < $1.frame.midX }) else {
            if up { swipeUp(velocity: .slow) } else { swipeDown(velocity: .slow) }
            return
        }
        list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.7 : 0.35))
            .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.35 : 0.7)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }
}
