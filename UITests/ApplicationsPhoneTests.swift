// covers: Sources/Applications/**, NC/{Apps,Season,AppsModel,AppsYaml,AppsResults,AppsSince,AppsDraft,Unis,SchoolProfile,SiteFacts}.swift, Resources/Data/**
import XCTest

/// Applications on the iPhone (Nov 16 2026): from More, the Tracker (season, essays, write order), a school's page with its menu and
/// the site check, and Research. The screenshots ("phone-apps-…") are printed in the phone-check log. Skips itself on the iPad.
final class ApplicationsPhoneTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testApplicationsOnThePhone() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) { sample.tap() }
        let more = app.tabBars.buttons["Go"]
        XCTAssertTrue(more.waitForExistence(timeout: 15), "no Go tab")
        more.tap()
        // Go's grid makes its tiles as they scroll near: drag up until the Applications tile is there
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "sidebar-Applications", "Applications")).firstMatch
        _ = app.buttons["launch-search"].waitForExistence(timeout: 10)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Go has no Applications tile")
        // a tap while the grid still glides from the last drag only stops it (train 12 run 8): let it settle, and tap again if
        // the tile is still there
        sleep(1)
        row.tap()
        let tracker = app.descendants(matching: .any)["apps-tab"]
        if !tracker.waitForExistence(timeout: 10) && row.exists && row.isHittable { row.tap() }

        // the tracker
        XCTAssertTrue(tracker.waitForExistence(timeout: 15), "Applications didn't open")
        sleep(2)
        shot("phone-apps-tracker")
        // Submitted essays (Dec 21): the sample's UC is all sent, with its final essays doc; its prompts on the board in violet
        let sent = app.descendants(matching: .any)["apps-sent"].firstMatch
        var looks = 0
        while !(sent.exists && sent.isHittable) && looks < 9 { app.swipeUp(); sleep(1); looks += 1 }
        XCTAssertTrue(sent.waitForExistence(timeout: 5), "the tracker has no Submitted essays")
        XCTAssertTrue(app.descendants(matching: .any)["sent-doc-open"].firstMatch.exists, "the UC's final essays doc isn't there")
        shot("phone-apps-submitted-essays")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["essay-sent"].firstMatch.waitForExistence(timeout: 5), "no prompt on the board is marked sent")
        shot("phone-apps-tracker-lower")
        // Your picks (Dec 22): a row for every school that lets you choose, and a set still to pick as one card on the board
        XCTAssertTrue(app.buttons["apps-pick-columbia:long"].firstMatch.waitForExistence(timeout: 5), "Your picks has no row for Columbia")
        XCTAssertTrue(app.buttons["board-pick"].firstMatch.exists, "the set still to pick isn't one card on the board")
        app.swipeDown()
        app.swipeDown()
        sleep(1)

        // a school's page, its menu and the site check
        let nw = app.descendants(matching: .any)["apps-school-northwestern"].firstMatch
        XCTAssertTrue(nw.waitForExistence(timeout: 10), "the tracker has no Northwestern")
        looks = 0
        while !nw.isHittable && looks < 12 { app.swipeDown(); sleep(1); looks += 1 }
        nw.tap()
        let menu = app.descendants(matching: .any)["school-more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the school's page didn't open")
        sleep(2)
        shot("phone-apps-school")
        // the Result card (Dec 7): the portal saved through the laptop's backend; a result where this iPhone's core records one
        let portal = app.buttons["school-portal"].firstMatch
        XCTAssertTrue(portal.waitForExistence(timeout: 5), "the school's page has no Result card with its portal")
        portal.tap()
        let portalField = app.alerts.textFields.firstMatch
        XCTAssertTrue(portalField.waitForExistence(timeout: 5), "the portal's box didn't open")
        portalField.tap()
        portalField.typeText("apply.northwestern.edu")
        app.alerts.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.buttons["school-portal-open"].firstMatch.waitForExistence(timeout: 10), "the portal wasn't saved")
        // the results day (round 4): the sample's Northwestern says when its result comes out; where this core keeps its key date,
        // the time is added through appsSet (a reminder then)
        // (an admit recorded on an earlier run of this test leaves no results day: the result is in)
        let admitAlready = app.buttons["school-offer"].firstMatch.exists
        let resultsDay = app.staticTexts["school-results-day"].firstMatch
        XCTAssertTrue(resultsDay.waitForExistence(timeout: 5) || admitAlready, "the Result card doesn't say when the results come out")
        if resultsDay.exists {
            XCTAssertTrue(resultsDay.label.hasPrefix("Results come out"), "the results day reads \(resultsDay.label)")
        }
        let setDay = app.buttons["school-results-set"].firstMatch
        if setDay.waitForExistence(timeout: 2) {
            setDay.tap()
            let atField = app.alerts.textFields.element(boundBy: 1)
            XCTAssertTrue(atField.waitForExistence(timeout: 5), "the results day's box didn't open")
            atField.tap()
            atField.typeText("8pm")
            app.alerts.buttons["Save"].firstMatch.tap()
            let timed = app.staticTexts.matching(NSPredicate(format: "identifier == 'school-results-day' AND label CONTAINS 'at 8pm'")).firstMatch
            XCTAssertTrue(timed.waitForExistence(timeout: 10), "the results time wasn't saved")
        }
        sleep(1)
        shot("phone-apps-school-results-day")
        // the result is asked for once the school is sent (Dec 23): mark it applied first
        let applied = app.buttons["school-applied"].firstMatch
        if applied.exists {
            var ups = 0
            while (!applied.isHittable || applied.frame.minY < app.frame.height * 0.1) && ups < 5 { app.swipeDown(); ups += 1 }
            applied.tap()
            sleep(2)
            shot("phone-apps-school-sent")
        }
        let result = app.buttons["school-result"].firstMatch
        if result.waitForExistence(timeout: 3) {
            // deferred first (Dec 7): Since you applied, where this iPhone's core has appsSince; Keep as a note makes the note
            result.tap()
            let deferred = app.buttons["Deferred"].firstMatch
            XCTAssertTrue(deferred.waitForExistence(timeout: 5), "the result menu has no Deferred")
            deferred.tap()
            let since = app.descendants(matching: .any)["school-since"].firstMatch
            if since.waitForExistence(timeout: 10) {
                let keep = app.buttons["school-since-keep"].firstMatch
                XCTAssertTrue(keep.waitForExistence(timeout: 5), "Since you applied has no Keep as a note")
                if !keep.isHittable { app.swipeUp() }
                keep.tap()
                XCTAssertTrue(app.buttons["school-since-open"].firstMatch.waitForExistence(timeout: 10), "Keep didn't make Since I applied.md")
                sleep(1)
                shot("phone-apps-school-since")
                if !result.isHittable { app.swipeDown() }
            } else {
                // this iPhone's core is older than the laptop's: no appsSince, so no card (it shows once the core is rebuilt)
                sleep(1)
                shot("phone-apps-school-since-older-core")
            }
            // round 6: the letter step's The facts brings Since you applied into view, and the midyear step's Draft it opens
            // Claude with the ask written, for him to send (where this core keeps the steps' keys; an older one writes none)
            let theFacts = app.buttons["school-task-since"].firstMatch
            var stepTries = 0
            while theFacts.exists && !theFacts.isHittable && stepTries < 4 { app.swipeUp(); stepTries += 1 }
            if theFacts.waitForExistence(timeout: 3) {
                theFacts.tap()
                sleep(1)
                shot("phone-apps-school-the-facts")
                let draftIt = app.buttons["school-task-voice"].firstMatch
                stepTries = 0
                while draftIt.exists && !draftIt.isHittable && stepTries < 4 { app.swipeUp(); stepTries += 1 }
                XCTAssertTrue(draftIt.exists, "the midyear step has no Draft it")
                draftIt.tap()
                let ask = app.descendants(matching: .any)["claude-input"].firstMatch
                XCTAssertTrue(ask.waitForExistence(timeout: 10), "Draft it didn't open Claude")
                XCTAssertTrue(((ask.value as? String) ?? "").contains("midyear grades"), "the ask isn't written: \(String(describing: ask.value))")
                sleep(1)
                shot("phone-apps-school-draft-it")
                let closeClaude = app.buttons["claude-close"].firstMatch
                if closeClaude.exists { closeClaude.tap() }
                sleep(1)
            } else {
                shot("phone-apps-school-steps-older-core")
            }
            stepTries = 0
            // back up to Change: after the steps' swipes it can sit under the navigation bar and still count as hittable
            // (train 4 run 8: the tap at y 37 opened no menu)
            while (!result.isHittable || result.frame.minY < app.frame.height * 0.15) && stepTries < 6 { app.swipeDown(); stepTries += 1 }
            result.tap()
            let admitted = app.buttons["Admitted"].firstMatch
            XCTAssertTrue(admitted.waitForExistence(timeout: 5), "the result menu has no Admitted")
            admitted.tap()
            XCTAssertTrue(app.buttons["school-offer"].firstMatch.waitForExistence(timeout: 10), "an admit has no Add the offer")
        }
        sleep(1)
        shot("phone-apps-school-result")
        app.swipeUp()
        sleep(1)
        shot("phone-apps-school-lower")
        app.swipeUp()
        sleep(1)
        shot("phone-apps-school-end")
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        // the site check is in the one Claude menu (Dec 23)
        let claude = app.buttons["school-claude"].firstMatch
        XCTAssertTrue(claude.waitForExistence(timeout: 5), "the page has no Ask Claude")
        var downs = 0
        while (!claude.isHittable || claude.frame.minY < app.frame.height * 0.1) && downs < 6 { app.swipeDown(); downs += 1 }
        claude.tap()
        sleep(1)
        shot("phone-apps-school-menu")
        let check = app.buttons["Check the school's site"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 5), "the menu has no site check")
        check.tap()
        sleep(2)
        shot("phone-apps-sitecheck")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)

        // Research: every school of the database and the list
        let research = app.buttons["Research"].firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 10), "no Research switch")
        research.tap()
        sleep(5)
        shot("phone-apps-research")
        let filters = app.buttons["Filters"].firstMatch
        if filters.waitForExistence(timeout: 3) {
            filters.tap()
            sleep(1)
            shot("phone-apps-filters")
        }
    }
}
