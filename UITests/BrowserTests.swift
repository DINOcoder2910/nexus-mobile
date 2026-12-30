// covers: Sources/Web/**, NC/WebLists.swift, NC/TabNotes.swift, NC/ReaderText.swift, Sources/Shell/SubjectPage.swift, Sources/Sync/DeviceLinkService.swift, NC/DeviceFile.swift, NC/EconBooks.swift, NC/Quizlet.swift, NC/WebCarry.swift, NC/WebHistory.swift
import XCTest
import UIKit

/// The Browser on the iPad (this class) and the iPhone (BrowserPhoneTests), on the laptop's Nexus Browser files as it writes them
/// (-NexusTestBrowser, TestHooks.browserFiles): the class on now (Chemistry) opens with its pinned sites, another space shows its
/// own, Read later shows the kept words, a pinned site opens (a small local page in tests), the star bookmarks it and ⋯ keeps it
/// to read later. "browser-…" / "phone-browser-…" screenshots are in ui-check's log, light and dark.
class BrowserTests: XCTestCase {
    let app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func launch(dark: Bool, youtube: Bool = false) {
        // with its animations: without them a page opened from Read later loaded but stayed white (Dec 22 2026)
        app.launchArguments = ["-NexusTestBrowser", "-NexusTestMail", "-NexusTestMotion"] + (dark ? ["-NexusTestDark"] : []) + (youtube ? ["-NexusTestYouTube"] : [])
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 5) { sample.tap() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ask = springboard.alerts.firstMatch
        ask.answerIfAsked()
        XCTAssertTrue(el("today-list").waitForExistence(timeout: 20), "sample data didn't open on Today")
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func button(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// The Browser from the sidebar's foot (the iPad) or More (the iPhone).
    func openBrowser() {
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 20), "no Go tab")
            more.tap()
        }
        // (More's list makes no row below the screen: swipe it up until Browser exists and can be tapped)
        let row = el("sidebar-browser")
        _ = row.waitForExistence(timeout: phone ? 4 : 15)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            // (the iPhone's Go is a grid in a scroll view, no table or collection view: Browser sits below the fold since the 3D printer tile)
            if app.tables.firstMatch.exists { app.tables.firstMatch.swipeUp() }
            else if app.collectionViews.firstMatch.exists { app.collectionViews.firstMatch.swipeUp() }
            else { app.swipeUp() }
            swipes += 1
        }
        XCTAssertTrue(row.exists, "no Browser in the sidebar")
        row.tap()
    }

    func testBrowser() { flow(dark: false) }
    func testBrowserDark() { flow(dark: true) }

    /// (Dec 17 2026, his "I can't drag around folders within pin or move them out of pin") a pin folder's ⋯ menu moves it up,
    /// puts it inside another folder and takes it off the pins (Undo puts it back); the same moves are drags on the folder's name
    func testPinFolderMoves() {
        launch(dark: false)
        openBrowser()
        XCTAssertTrue(app.staticTexts["Pinned to Chemistry HL"].waitForExistence(timeout: 15), "the class on now isn't the space shown")
        let lab = el("browser-pinf-head-Lab work"), rev = el("browser-pinf-head-Revision")
        XCTAssertTrue(rev.waitForExistence(timeout: 5) && lab.exists, "the two pin folders aren't there")
        XCTAssertLessThan(lab.frame.minY, rev.frame.minY, "Lab work comes first in the file")
        el("browser-pinf-menu-Revision").tap()
        XCTAssertTrue(el("browser-pinf-up").waitForExistence(timeout: 5), "the folder's ⋯ menu has no Move up")
        XCTAssertTrue(el("browser-pinf-unpin").exists, "the folder's ⋯ menu has no Remove the folder")
        shot("browser-pinf-menu")
        el("browser-pinf-up").tap()
        let movedUp = NSPredicate { _, _ in rev.frame.minY < lab.frame.minY }
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: movedUp, evaluatedWith: nil)], timeout: 20), .completed, "Revision didn't move above Lab work")
        // inside Lab work
        el("browser-pinf-menu-Revision").tap()
        XCTAssertTrue(el("browser-pinf-inside").waitForExistence(timeout: 5), "no Put inside…")
        el("browser-pinf-inside").tap()
        let into = el("browser-pinf-into-Lab work")
        XCTAssertTrue(into.waitForExistence(timeout: 5), "Put inside… doesn't list Lab work")
        into.tap()
        XCTAssertTrue(el("browser-pin-subfolder-Lab work › Revision").waitForExistence(timeout: 5), "Revision isn't shown inside Lab work")
        XCTAssertFalse(el("browser-pin-folder-Revision").exists, "Revision is still a folder of its own")
        shot("browser-pinf-inside")
        // Lab work off the pins, Undo puts it back
        el("browser-pinf-menu-Lab work").tap()
        XCTAssertTrue(el("browser-pinf-unpin").waitForExistence(timeout: 5), "no Remove the folder")
        el("browser-pinf-unpin").tap()
        XCTAssertTrue(el("browser-pin-folder-Lab work").waitForNonExistence(timeout: 5), "Lab work is still pinned")
        let undo = el("toast-undo-action")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo")
        undo.tap()
        XCTAssertTrue(el("browser-pin-folder-Lab work").waitForExistence(timeout: 5), "Undo didn't pin Lab work again")
    }

    /// (Dec 17 2026, the browser polish pass: the laptop pin's right-click) a pinned site's hold menu has Copy link, Rename… and
    /// Move to; Rename… names it
    func testPinHoldMenu() {
        launch(dark: false)
        openBrowser()
        let pin = el("browser-pinned-0")
        XCTAssertTrue(pin.waitForExistence(timeout: 15), "no pinned site on the start page")
        pin.press(forDuration: 1.2)
        let rename = app.buttons["Rename…"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "no Rename… on a pinned site's hold menu")
        XCTAssertTrue(app.buttons["Copy link"].firstMatch.exists, "no Copy link on a pinned site's hold menu")
        shot("browser-pin-menu")
        rename.tap()
        // (a SwiftUI .alert is a UIAlertController: its field and buttons don't carry the ids given in SwiftUI, so look in the alert)
        let alert = app.alerts.firstMatch
        // (an alert asked while the hold menu is still closing is dropped on the slow Mac simulator: hold the pin and ask again)
        if !alert.waitForExistence(timeout: 4) {
            pin.press(forDuration: 1.2)
            let again = app.buttons["Rename…"].firstMatch
            if again.waitForExistence(timeout: 5) { again.tap() }
        }
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Rename… asked no name")
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the rename box has no field")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap() // the caret after the old name, so the deletes take all of it
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 60) + "Polished pin")
        alert.buttons["Rename"].firstMatch.tap() // (the alert lists its button twice on the Mac CI: a plain query matched several)
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Polished pin")).firstMatch.waitForExistence(timeout: 5), "the pin didn't take its new name")
    }

    /// (Dec 21 2026, his "short notes or comments on tabs, like on the UC Irvine tab") a pin's note from the laptop shows under it;
    /// its hold menu adds one to another pin
    func testPinNotes() {
        launch(dark: false)
        openBrowser()
        let noted = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Bring the data booklet")).firstMatch
        XCTAssertTrue(noted.waitForExistence(timeout: 15), "the laptop's note isn't under its pin")
        let pin = button("Chemguide")
        XCTAssertTrue(pin.waitForExistence(timeout: 5), "no Chemguide pin")
        pin.press(forDuration: 1.2)
        let add = app.buttons["Add a note…"].firstMatch
        // (on a slow Mac the hold can end as a tap, which opens the site: back to the start page and hold again, PR 183 run 2)
        if !add.waitForExistence(timeout: 5) {
            if !pin.exists { app.browserTool("browser-start").tap() }
            XCTAssertTrue(pin.waitForExistence(timeout: 10), "no way back to the Chemguide pin")
            pin.press(forDuration: 1.8)
        }
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add a note… on a pin's hold menu")
        add.tap()
        writeWords("Sign-in issue: use the school account", in: "browser-pin-note-words", app)
        app.buttons["browser-pin-note-ok"].firstMatch.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Sign-in issue")).firstMatch.waitForExistence(timeout: 5), "the new note isn't under the pin")
        shot("browser-pin-notes")
    }

    func flow(dark: Bool) {
        let tag = dark ? "dark" : "light"
        launch(dark: dark)
        openBrowser()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 15), "the Browser's start page didn't show")
        // the class on now is Chemistry: its pinned sites first
        XCTAssertTrue(app.staticTexts["Pinned to Chemistry HL"].waitForExistence(timeout: 10), "the class on now isn't the space shown")
        XCTAssertTrue(button("Chemguide").exists, "Chemistry's pinned site isn't there")
        XCTAssertTrue(el("browser-later-row").exists, "Read later isn't on the start page")
        shot("browser-start-\(tag)")
        if dark { return }
        // (Dec 14 2026) a folder of pinned sites, folded until tapped, its inner folder named over its sites
        XCTAssertTrue(el("browser-pin-folder-Lab work").waitForExistence(timeout: 5), "the pinned sites' folder isn't there")
        XCTAssertFalse(button("Virtual labs").exists, "a folder starts folded")
        el("browser-pinf-head-Lab work").tap()
        XCTAssertTrue(button("Virtual labs").waitForExistence(timeout: 5), "the folder didn't open")
        XCTAssertTrue(app.staticTexts["Practicals"].firstMatch.exists, "the folder inside it isn't named")
        shot("browser-pin-folders")
        // the class's coursebook: Textbook lists its chapters (TestHooks.browserFiles' chapter PDF)
        let book = el("browser-textbook")
        XCTAssertTrue(book.waitForExistence(timeout: 10), "no Textbook in the class's space")
        book.tap()
        XCTAssertTrue(app.buttons["Ch 8 Overall economic activity"].firstMatch.waitForExistence(timeout: 5), "Textbook doesn't list the chapters")
        XCTAssertTrue(app.buttons["Ch 9 Aggregate demand and aggregate supply"].firstMatch.exists, "a PDF's second chapter isn't listed")
        shot("browser-textbook")
        app.buttons["Ch 8 Overall economic activity"].firstMatch.tap()
        let close = el("pdf-close")
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the chapter didn't open in the PDF viewer")
        XCTAssertTrue(el("pdf-name").exists, "the PDF viewer has no name")
        shot("browser-textbook-open")
        close.tap()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 10), "the PDF didn't close back to the Browser")
        // the teacher's unit guides beside it (the hub's driveGuides; MailService's pretend answer), one opening in the tab
        let guides = el("browser-unit-guides")
        XCTAssertTrue(guides.waitForExistence(timeout: 10), "no Unit guides in the class's space")
        guides.tap()
        XCTAssertTrue(app.buttons["Unit 3 · Micro 2.5-6"].firstMatch.waitForExistence(timeout: 5), "Unit guides doesn't list the guides")
        XCTAssertTrue(app.buttons["Unit 9 · Employment and Inflation"].firstMatch.exists, "the second guide isn't listed")
        shot("browser-unit-guides")
        app.buttons["Unit 9 · Employment and Inflation"].firstMatch.tap()
        let guideBar = el("browser-address")
        XCTAssertTrue(waitValue(guideBar, "docs.google.com/document/d/g9"), "the guide didn't open in the tab: \(guideBar.value as? String ?? "")")
        app.browserTool("browser-start").tap()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 10), "the start page didn't come back after a guide")
        // another space has its own sites
        el("browser-space-physics-hl").tap()
        XCTAssertTrue(button("The Physics Classroom").waitForExistence(timeout: 5), "Physics' pinned site isn't there")
        XCTAssertFalse(button("Chemguide").exists, "Chemistry's site shows in Physics")
        shot("browser-space-physics")
        // a space of his own, from the laptop's nexus-spaces.yaml
        let own = el("browser-space-own-reading")
        XCTAssertTrue(own.waitForExistence(timeout: 5), "his own space Reading isn't in the spaces row")
        own.tap()
        XCTAssertTrue(app.staticTexts["Pinned to Reading"].waitForExistence(timeout: 5), "his own space isn't named as he named it")
        shot("browser-space-own")
        // Read later: the words kept, readable here
        el("browser-space-chemistry-hl").tap()
        el("browser-later-row").tap()
        XCTAssertTrue(el("browser-reader").waitForExistence(timeout: 5), "the kept words didn't open")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'position of equilibrium'")).firstMatch.exists, "the kept words aren't shown")
        shot("browser-read-later")
        el("browser-reader-open").tap()
        // the page, then the star and ⋯ › Read later
        XCTAssertTrue(waitValue(el("browser-address"), "http"), "the page didn't open")
        XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'A page on'")).firstMatch.waitForExistence(timeout: 30), "the page isn't shown")
        app.browserTool("browser-star").tap()
        XCTAssertTrue(waitLabel(app.browserTool("browser-star"), "Remove bookmark"), "the star didn't bookmark the page")
        app.closeBrowserMenu()
        shot("browser-page")
        // a link to an app (a sign-in going back to it) asks first; Cancel leaves the page as it is
        app.webViews.links["Back to the app"].firstMatch.tap()
        let ask = app.alerts["Open another app?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "a link to an app asked nothing")
        shot("browser-open-app")
        ask.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'A page on'")).firstMatch.waitForExistence(timeout: 5), "the page went away with the question")
        reader()
        // ⋯ › Translate › Spanish: Google's copy at the page's own address; Show original goes back
        if Self.forPhone { _ = app.browserTool("browser-voice-menu") /* under More */ } else { el("browser-menu").tap() }
        let translate = app.buttons["Translate"].firstMatch
        XCTAssertTrue(translate.waitForExistence(timeout: 5), "no Translate in ⋯")
        translate.tap()
        let spanish = app.buttons["Spanish"].firstMatch
        XCTAssertTrue(spanish.waitForExistence(timeout: 5), "Translate doesn't list Spanish")
        spanish.tap()
        let address = el("browser-address")
        XCTAssertTrue(waitValue(address, "translate.goog"), "the page didn't go to its translation: \(address.value as? String ?? "")")
        shot("browser-translated")
        if Self.forPhone { _ = app.browserTool("browser-voice-menu") /* under More */ } else { el("browser-menu").tap() }
        let original = app.buttons["Show original"].firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 5), "no Show original on a translated page")
        original.tap()
        sleep(2)
        XCTAssertFalse((address.value as? String ?? "").contains("translate.goog"), "Show original didn't go back to the page")
        app.browserTool("browser-start").tap()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 5), "the start page didn't come back")
        // (Dec 23 2026) the bookmarks by folder are in the library, behind the start page's door
        let door = el("browser-door-bookmarks")
        // (the doors are the foot of a lazy page: not there at all until an iPhone scrolls to them)
        for _ in 0..<6 where !(door.exists && door.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)))
        }
        XCTAssertTrue(door.waitForExistence(timeout: 5), "no Bookmarks door on the start page")
        door.tap()
        XCTAssertTrue(el("browser-folder-Bookmarks").waitForExistence(timeout: 5), "the Bookmarks folder isn't listed")
        shot("browser-bookmarks")
        el("browser-library-close").tap()
        // the class's page lists the sites pinned to it (the iPad's sidebar has the class)
        if phone { return }
        let chem = app.staticTexts["Chemistry HL"].firstMatch
        // the places above (the Claude row too) can push the subjects below the fold, where a List row isn't in the tree
        var swipes = 0
        while !(chem.exists && chem.isHittable) && swipes < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)))
            swipes += 1
        }
        XCTAssertTrue(chem.waitForExistence(timeout: 10), "no Chemistry HL in the sidebar")
        chem.tap()
        let site = el("subject-site")
        XCTAssertTrue(site.waitForExistence(timeout: 15), "Chemistry HL's page doesn't list its pinned sites")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Chemguide'")).firstMatch.exists, "Chemguide isn't on Chemistry's page")
    }

    /// Reader on the page (Dec 14 2026, the laptop's Reader round after Readwise Reader): the page's words alone (BrowserModel's
    /// test page), Contents going to a heading, how far through, the Look menu, Listen marking the part it reads at a speed that is
    /// kept, and opening again where he stopped (From the start goes back).
    func reader() {
        app.browserTool("browser-reader-btn").tap()
        XCTAssertTrue(el("browser-reader").waitForExistence(timeout: 10), "Reader didn't open on the page")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Raising the pressure (part 1)'")).firstMatch.waitForExistence(timeout: 5), "Reader doesn't show the page's words")
        let left = el("reader-left")
        XCTAssertTrue(waitLabel(left, "min left"), "no minutes left: \(left.label)")
        shot("browser-reader")
        el("reader-contents").tap()
        let part = app.buttons["Effect of pressure"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 5), "Contents doesn't list the page's headings")
        shot("browser-reader-contents")
        part.tap()
        let end = Date().addingTimeInterval(8)
        while Date() < end && left.label.hasPrefix("0%") { usleep(250_000) }
        XCTAssertFalse(left.label.hasPrefix("0%"), "Contents didn't go to the heading: \(left.label)")
        el("reader-look").tap()
        let sepia = app.buttons["Sepia"].firstMatch
        XCTAssertTrue(sepia.waitForExistence(timeout: 5), "the Look menu has no Sepia")
        shot("browser-reader-look")
        sepia.tap()
        el("reader-listen").tap()
        XCTAssertTrue(waitLabel(el("reader-listen"), "Stop"), "Listen didn't start")
        let rate = el("reader-rate")
        XCTAssertTrue(rate.waitForExistence(timeout: 5), "no speed while it reads")
        // the speed is kept from one run to the next, so a second try starts further on
        let was = rate.label
        rate.tap()
        let stepped = expectation(for: NSPredicate(format: "label != %@", was), evaluatedWith: rate)
        XCTAssertEqual(XCTWaiter().wait(for: [stepped], timeout: 10), .completed, "the speed didn't step up: \(rate.label)")
        shot("browser-reader-listen")
        el("reader-listen").tap()
        XCTAssertTrue(waitLabel(el("reader-listen"), "Listen"), "Stop didn't stop it")
        // the look back to the app's, then again: where he stopped
        el("reader-look").tap()
        let app0 = app.buttons["Like the app"].firstMatch
        XCTAssertTrue(app0.waitForExistence(timeout: 5), "the Look menu has no Like the app")
        app0.tap()
        el("reader-close").tap()
        XCTAssertTrue(el("browser-reader").waitForNonExistence(timeout: 10), "Back to the page didn't close Reader")
        app.browserTool("browser-reader-btn").tap()
        let resume = el("reader-resume")
        XCTAssertTrue(resume.waitForExistence(timeout: 10), "Reader didn't open where he stopped")
        shot("browser-reader-resume")
        resume.tap()
        el("reader-close").tap()
        XCTAssertTrue(el("browser-address").waitForExistence(timeout: 10), "Reader didn't close")
    }

    /// Browser round 9 (Dec 12 2026): the start page shows "On your laptop", the page the laptop sent here first ("Sent from your
    /// Duo"), then its open tabs three at a time; ⋯ › Send to your laptop sends the open page (TestHooks.browserFiles' Duo).
    /// (Dec 17 2026) Add to this page puts today's tasks and deadlines on the start page (the real task rows), × takes one off
    func testStartPieces() {
        launch(dark: false)
        openBrowser()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 15), "the Browser's start page didn't show")
        let add = el("browser-add-piece")
        for name in ["Today's tasks", "Deadlines coming up"] {
            var swipes = 0
            while !(add.exists && add.isHittable) && swipes < 8 { app.swipeUp(); swipes += 1 }
            XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add to this page")
            add.tap()
            let item = app.buttons[name].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "\(name) isn't in the menu")
            item.tap()
        }
        var ups = 0
        while !el("browser-piece-tasks").exists && ups < 8 { app.swipeDown(); ups += 1 }
        XCTAssertTrue(el("browser-piece-tasks").waitForExistence(timeout: 5), "today's tasks aren't on the page")
        XCTAssertTrue(el("browser-piece-deadlines").exists, "the deadlines aren't on the page")
        shot("browser-start-pieces")
        el("browser-piece-off-deadlines").tap()
        XCTAssertTrue(el("browser-piece-deadlines").waitForNonExistence(timeout: 5), "× didn't take the deadlines off")
    }

    func testOnYourLaptop() {
        launch(dark: false)
        openBrowser()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 15), "the Browser's start page didn't show")
        let sent = el("browser-sent-tab")
        var n = 0
        while !(sent.exists && sent.isHittable) && el("browser-start-page").isHittable && n < 3 { el("browser-start-page").swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(sent.waitForExistence(timeout: 10), "the page sent from the laptop isn't on the start page")
        XCTAssertTrue(sent.label.contains("Sent from your Duo"), "the sent page doesn't say where it came from: \(sent.label)")
        XCTAssertTrue(el("browser-laptop-tab-1").exists && !el("browser-laptop-tab-3").exists, "not three at a time")
        let more = el("browser-laptop-more")
        XCTAssertTrue(more.exists && more.label.contains("2 more"), "no count of the laptop's other tabs")
        shot("browser-on-laptop")
        more.tap()
        XCTAssertTrue(el("browser-laptop-tab-4").waitForExistence(timeout: 5), "the laptop's other tabs didn't show")
        el("browser-laptop-tab-1").tap()
        XCTAssertTrue(waitValue(el("browser-address"), "http"), "the laptop's tab didn't open here")
        el("browser-menu").tap()
        let send = el("browser-send-laptop")
        XCTAssertTrue(send.waitForExistence(timeout: 5), "no Send to your laptop in ⋯")
        shot("browser-send-menu")
        send.tap()
        XCTAssertTrue(app.staticTexts["Sent to your Duo"].firstMatch.waitForExistence(timeout: 10), "Send to your laptop didn't say it sent")
        shot("browser-sent-to-laptop")
    }

    /// (Dec 15 2026) The laptop's tabs from the bar: the list opens from any page, a tab opens here, ✕ closes it on the laptop
    /// (gone from the list at once, "Closed on your Duo"); ⋯ › Find on page brings the find bar.
    func testLaptopTabsFromTheBar() {
        launch(dark: false)
        openBrowser()
        XCTAssertTrue(el("browser-start-page").waitForExistence(timeout: 15), "the Browser's start page didn't show")
        // (on the iPhone the laptop's are the other side of the tabs page)
        if phone { el("browser-tabs").tap() }
        let list = el("browser-laptop-tabs")
        XCTAssertTrue(list.waitForExistence(timeout: 10), "no laptop tabs button in the bar")
        list.tap()
        XCTAssertTrue(el("browser-laptop-list-3").waitForExistence(timeout: 5), "the laptop's four tabs aren't listed")
        shot("browser-laptop-tabs")
        el("browser-laptop-list-0-close").tap()
        XCTAssertTrue(app.staticTexts["Closed on your Duo"].firstMatch.waitForExistence(timeout: 10), "closing didn't say it closed on the laptop")
        XCTAssertFalse(el("browser-laptop-list-3").exists, "the closed tab is still listed")
        shot("browser-laptop-tab-closed")
        el("browser-laptop-list-0").tap()
        XCTAssertTrue(waitValue(el("browser-address"), "http"), "the laptop's tab didn't open here")
        el("browser-menu").tap()
        let find = el("browser-find")
        XCTAssertTrue(find.waitForExistence(timeout: 5), "no Find on page in ⋯")
        find.tap()
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS[c] 'find' OR label CONTAINS[c] 'find'")).firstMatch.waitForExistence(timeout: 5)
            || app.searchFields.firstMatch.waitForExistence(timeout: 2), "the find bar didn't open")
        shot("browser-find")
    }

    /// A YouTube video opened in the Browser plays with its transcript and description beside it (the laptop's Web tab).
    func testBrowserVideo() {
        launch(dark: false, youtube: true)
        openBrowser()
        let address = el("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        app.typeAddress("https://www.youtube.com/watch?v=abc123XYZ\n")
        let close = el("browser-video-close")
        XCTAssertTrue(close.waitForExistence(timeout: 15), "the video didn't open with its pane")
        XCTAssertTrue(waitLabel(el("yt-title"), "Vectors in 3D", 20), "the video's title isn't beside it")
        XCTAssertTrue(el("yt-line-2").waitForExistence(timeout: 20), "no transcript beside the video")
        shot("browser-video")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "Back to the page didn't close the video")
    }

    /// (Dec 21 2026, the laptop's Copy to flashcards) a Quizlet set's page: its terms go word for word into a deck of their own in
    /// the subject picked (BrowserModel.testQuizlet, one term there twice); the same set again adds nothing; Undo takes the copy back.
    func testQuizletCopy() {
        launch(dark: false)
        openBrowser()
        let address = el("browser-address")
        XCTAssertTrue(address.waitForExistence(timeout: 15), "no address bar")
        app.typeAddress("https://quizlet.com/308298235/acids-and-bases-flash-cards/\n")
        let copy = el("browser-quizlet")
        if !phone { XCTAssertTrue(copy.waitForExistence(timeout: 15), "no Copy to flashcards on a Quizlet set's page") }
        XCTAssertTrue(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Terms in this set'")).firstMatch.waitForExistence(timeout: 30), "the set's page isn't shown")
        shot("browser-quizlet")
        let into = { () -> XCUIElement in
            self.app.browserTool("browser-quizlet").tap()
            let byId = self.el("browser-quizlet-to-chemistry-hl")
            if byId.waitForExistence(timeout: 5) { return byId }
            return self.app.buttons.matching(NSPredicate(format: "label == 'Chemistry HL'")).element(boundBy: max(0, self.app.buttons.matching(NSPredicate(format: "label == 'Chemistry HL'")).count - 1))
        }
        // (a tap on an open menu's item is lost now and then on the iPhone simulator, and the menu stays: tap it again, PR 183 run 3)
        let pick = { (item: XCUIElement) in
            item.tap()
            if !item.waitForNonExistence(timeout: 3) { item.tap() }
        }
        let chem = into()
        XCTAssertTrue(chem.waitForExistence(timeout: 5), "Copy to flashcards doesn't list the subjects")
        shot("browser-quizlet-menu")
        pick(chem)
        let said = { (words: String) -> XCUIElement in self.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
        XCTAssertTrue(said("Copied 4 terms to Chemistry HL › Acids and bases").waitForExistence(timeout: 15), "the bar didn't say the set's four terms went in")
        shot("browser-quizlet-copied")
        // Undo takes the copy back (the deck goes), so copying again puts all four in again
        let undo = el("browser-quizlet-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Undo beside the copy")
        undo.tap()
        XCTAssertTrue(said("Took the copied cards out again").waitForExistence(timeout: 10), "Undo didn't say the cards came out")
        pick(into())
        XCTAssertTrue(said("Copied 4 terms to Chemistry HL").waitForExistence(timeout: 15), "after Undo the set didn't go in again")
        // the same set again: every term is there already
        pick(into())
        XCTAssertTrue(said("already has every term of this set").waitForExistence(timeout: 15), "a second copy didn't say the deck has every term")
        shot("browser-quizlet-again")
    }

    /// Waits until `e`'s value (a text field's words) holds `text`.
    func waitValue(_ e: XCUIElement, _ text: String, _ timeout: TimeInterval = 10) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if e.exists, let v = e.value as? String, v.contains(text) { return true }
            usleep(250_000)
        }
        return false
    }

    /// Waits until `e`'s label holds `text`.
    func waitLabel(_ e: XCUIElement, _ text: String, _ timeout: TimeInterval = 10) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if e.exists && e.label.contains(text) { return true }
            usleep(250_000)
        }
        return false
    }
}

final class BrowserPhoneTests: BrowserTests {
    override class var forPhone: Bool { true }
}
