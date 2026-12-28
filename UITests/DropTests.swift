// covers: Sources/Shell/FilePicker.swift, Sources/Screens/{DropView,DropDesk,DropRow,DropSide,DropBand}.swift, NC/{DropLog,DropMap,DropPlace,SyncPaths}.swift, Sources/Sync/**
import XCTest
import UIKit

/// Drop on the iPad (this class) and the iPhone (DropPhoneTests), on sample data with Drop/ as a sync leaves it
/// (-NexusTestDrop, Sources/Common/TestHooks.swift `dropFiles`: a photo and a PDF from Duo, notes from the other iPad or iPhone, a
/// sheet from the G14, a photo sent from here): the sidebar counts the arrivals, the screen says who sent each file, a tap picks it and Open shows it,
/// holding gives Share and Delete, and Delete takes it away. "drop-…" / "phone-drop-…" screenshots are printed in ui-check's log.
class DropTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(_ extra: [String] = []) {
        app.launchArguments = ["-NexusTestDrop"] + extra
        app.launch()
        // the hook makes the sample itself; a cold simulator may still show the first screen for a moment (ci-lessons, Nov 22)
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Scrolls the screen's list until `e` shows (bounded, both ways).
    func reveal(_ e: XCUIElement, _ n: Int = 8) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < n { app.swipeUp(velocity: .slow); tries += 1 }
        tries = 0
        while !(e.exists && e.isHittable) && tries < n { app.swipeDown(velocity: .slow); tries += 1 }
    }

    /// The sidebar's Drop row (under More on the iPhone), shown, then opened.
    func openDrop(_ shotName: String? = nil) {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        var row = app.buttons["sidebar-drop"].firstMatch
        if !row.waitForExistence(timeout: 15) { row = app.buttons["Drop"].firstMatch }
        var list: XCUIElement { app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app as XCUIElement }
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 { list.swipeUp(); swipes += 1 }
        XCTAssertTrue(row.exists, "no Drop row in the sidebar")
        if let shotName { shot(shotName) }
        row.tap()
        XCTAssertTrue(app.buttons["drop-choose"].firstMatch.waitForExistence(timeout: 15), "the Drop screen didn't open")
        XCTAssertTrue(app.buttons["drop-paste"].firstMatch.exists || app.buttons["Paste"].firstMatch.exists, "a Paste button sends what was copied")
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func item(_ name: String) -> XCUIElement { app.buttons["drop-item-\(name)"].firstMatch }

    func testDrop() {
        launch()
        openDrop("drop-1-sidebar")

        // his devices with what they sent, none of them a button, and one Choose with the three ways in
        let laptop = el("drop-place-Laptop")
        XCTAssertTrue(laptop.waitForExistence(timeout: 15), "the laptop isn't in the picture")
        XCTAssertTrue(laptop.label.contains("2 new"), "the laptop doesn't say what it sent: \(laptop.label)")
        XCTAssertTrue(el("drop-place-\(phone ? "iPad" : "iPhone")").exists && el("drop-place-G14").exists, "the other devices aren't in the picture")
        XCTAssertTrue(el("drop-here").label.contains("1 sent from here"), "this device doesn't say what it sent")
        shot("drop-1b-band")
        app.buttons["drop-choose"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Photos"].firstMatch.waitForExistence(timeout: 8) && app.buttons["Camera"].firstMatch.exists, "Choose doesn't offer Photos and the camera")
        shot("drop-1c-choose")
        // a tap outside closes the menu
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        sleep(1)

        // who sent each file, and what is new
        let photo = item("IMG_0042.jpg")
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "the photo from Duo isn't listed")
        XCTAssertTrue(photo.label.contains("From Duo"), "the photo doesn't say it came from Duo: \(photo.label)")
        XCTAssertTrue(photo.label.contains("New"), "the photo from Duo isn't marked New: \(photo.label)")
        XCTAssertTrue(item("Redox notes.pdf").exists, "the PDF from Duo isn't listed")
        let other = phone ? "iPad" : "iPhone"
        let notes = item("Essay outline.txt")
        reveal(notes)
        XCTAssertTrue(notes.label.contains("From \(other)"), "the notes don't say they came from the \(other): \(notes.label)")
        let sheet = item("Physics data.csv")
        reveal(sheet)
        XCTAssertTrue(sheet.label.contains("From G14"), "the sheet doesn't say it came from the G14: \(sheet.label)")
        let mine = item("Whiteboard.jpg")
        reveal(mine)
        XCTAssertTrue(mine.label.contains("Sent from here"), "the photo sent from here says otherwise: \(mine.label)")
        XCTAssertFalse(mine.label.contains("New"), "what was sent from here is marked New")
        reveal(photo)
        shot("drop-2-list")

        // a tap picks it, and Open shows it (Quick Look). Its controls live in Quick Look's own process, out of XCTest's reach (the Nov 22
        // run's hierarchy had no Done while the screenshot showed the photo): look at the screenshot, swipe down to close it.
        photo.tap()
        let open = app.buttons["drop-open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "a tap didn't pick the photo")
        open.tap()
        sleep(4)
        shot("drop-3-look")
        // always one swipe: XCTest may count the page as hittable under Quick Look's window (on the page it only scrolls)
        app.swipeDown(velocity: .fast)
        sleep(2)
        var closes = 0
        while !open.isHittable && closes < 3 {
            let done = app.buttons["Done"].firstMatch
            if done.exists && done.isHittable { done.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(2)
            closes += 1
        }
        XCTAssertTrue(open.waitForExistence(timeout: 15) && open.isHittable, "didn't come back to Drop from the photo")
        if phone { app.navigationBars.buttons.element(boundBy: 0).tap() } else { app.buttons["detail-close"].firstMatch.tap() }
        XCTAssertTrue(open.waitForNonExistence(timeout: 8), "the picked photo didn't close")

        // pressed, so it no longer stands out; the PDF still does
        reveal(photo)
        XCTAssertFalse(photo.label.contains("New"), "the pressed photo is still marked New")
        XCTAssertTrue(item("Redox notes.pdf").label.contains("New"), "looking at one file cleared the other's mark")

        // hold: Share and Delete; Delete takes it away
        reveal(mine)
        mine.press(forDuration: 1.2)
        let share = app.buttons["Share…"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "no Share in the menu")
        shot("drop-4-menu")
        let del = app.buttons["Delete…"].firstMatch
        XCTAssertTrue(del.exists, "no Delete in the menu")
        del.tap()
        let sure = app.buttons["Delete"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 10), "Delete didn't ask first")
        sure.tap()
        var waits = 0
        while mine.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(mine.exists, "the deleted photo is still listed")
        shot("drop-5-deleted")

        // hold: Make a task… (Dec 7, the laptop's Drop triage): the words as in capture, and the file leaves Drop for the
        // task's folder, the task linking it
        let pdf = item("Redox notes.pdf")
        reveal(pdf)
        pdf.press(forDuration: 1.2)
        let makeTask = app.buttons["Make a task…"].firstMatch
        XCTAssertTrue(makeTask.waitForExistence(timeout: 10), "no Make a task in the menu")
        shot("drop-8-triage-menu")
        makeTask.tap()
        let taskField = app.alerts.textFields.firstMatch
        XCTAssertTrue(taskField.waitForExistence(timeout: 10), "Make a task didn't ask for its words")
        XCTAssertEqual(taskField.value as? String, "Redox notes", "the words don't start as the file's name")
        app.alerts.buttons["Make the task"].firstMatch.tap()
        waits = 0
        while pdf.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(pdf.exists, "the PDF is still in Drop after Make a task")
        shot("drop-9-task-made")
    }

    func testDropDark() {
        launch(["-NexusTestDark"])
        openDrop("drop-6-sidebar-dark")
        XCTAssertTrue(item("IMG_0042.jpg").waitForExistence(timeout: 15), "the photo from Duo isn't listed")
        sleep(1)
        shot("drop-7-list-dark")
    }
}

final class DropPhoneTests: DropTests {
    override class var forPhone: Bool { true }
}
