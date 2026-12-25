// covers: Sources/Applications/**, NC/{Apps,Season,AppsModel,AppsYaml,AppsResults,AppsSince,AppsDraft,Unis,SchoolProfile,SiteFacts}.swift, Resources/Data/**
import XCTest

/// Applications on the iPad (Nov 16 2026): from the sidebar, the Tracker side by side, a school's page in two columns with its menu and
/// the site check, and Research as a table. The screenshots ("pad-apps-…") are printed in the phone-check log. Skips itself on the iPhone.
final class ApplicationsPadTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
    }

    func testApplicationsOnTheIPad() {
        app.launch()
        let sample = app.buttons["Try with sample data"]
        if sample.offered(timeout: 10) {
            sample.tap()
            // train 3 run 1: the first tap, right at launch, was lost and the app stayed on "No data folder yet"
            if sample.offered(timeout: 3) { sample.tap() }
        }
        XCTAssertTrue(app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 15), "the sidebar isn't up")
        let row = app.buttons["Applications"].firstMatch.exists ? app.buttons["Applications"].firstMatch : app.staticTexts["Applications"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the sidebar has no Applications")
        row.tap()

        XCTAssertTrue(app.descendants(matching: .any)["apps-tab"].waitForExistence(timeout: 10), "Applications didn't open")
        sleep(2)
        shot("pad-apps-tracker")
        // an essay's written tick on the board (Dec 4): marks it, then back. First the Admissions mail card above the board comes
        // in (it reads the mail when the Tracker opens), so the board doesn't move under the tap (train 8 run 3)
        _ = app.descendants(matching: .any)["apps-mail"].waitForExistence(timeout: 15)
        sleep(1)
        let tick = app.buttons.matching(identifier: "essay-written").firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 10), "the essay board has no written tick")
        // the season, the results and the mail stand over the board (Dec 23)
        var looks = 0
        while !tick.isHittable && looks < 5 { app.swipeUp(); sleep(1); looks += 1 }
        if tick.isHittable {
            tick.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'essay-written' AND label == 'Written'")).firstMatch.waitForExistence(timeout: 8), "the tick didn't mark it written")
            sleep(1)
            shot("pad-apps-essay-written")
            app.buttons.matching(NSPredicate(format: "identifier == 'essay-written' AND label == 'Written'")).firstMatch.tap()
            sleep(1)
        }

        // Your picks (Dec 22): the sample's Columbia lets you answer one of two; picking one says so on its row
        let pick = app.buttons["apps-pick-columbia:long"].firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 10), "Your picks has no row for Columbia")
        XCTAssertTrue(app.buttons["apps-pick-northwestern:optional"].firstMatch.exists, "Your picks has no row for Northwestern")
        XCTAssertTrue(app.buttons["board-shorts"].firstMatch.exists, "Columbia's short answers aren't one line on the board")
        var toPicks = 0
        while !pick.isHittable && toPicks < 4 { app.scrollViews.containing(.button, identifier: "apps-pick-columbia:long").firstMatch.swipeUp(); sleep(1); toPicks += 1 }
        shot("pad-apps-picks")
        if pick.isHittable {
            pick.tap()
            let option = app.buttons["pick-option"].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "Pick didn't open Columbia's prompts")
            option.tap()
            shot("pad-apps-picks-open")
            app.buttons["picks-save"].firstMatch.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'apps-pick-columbia:long' AND label CONTAINS 'Change'")).firstMatch.waitForExistence(timeout: 8), "the pick wasn't kept")
            sleep(1)
            shot("pad-apps-picked")
        }

        // Submitted essays (Dec 21): the sample's UC is all sent, with its final essays doc; Link the final essays asks for a link
        let sent = app.descendants(matching: .any)["apps-sent"].firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 10), "the tracker has no Submitted essays")
        XCTAssertTrue(app.descendants(matching: .any)["sent-doc-open"].firstMatch.exists, "the UC's final essays doc isn't there")
        XCTAssertTrue(app.descendants(matching: .any)["essay-sent"].firstMatch.waitForExistence(timeout: 5), "no prompt on the board is marked sent")
        shot("pad-apps-submitted-essays")
        let add = app.buttons["sent-doc-link"].firstMatch
        if add.isHittable {
            add.tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "Add didn't ask for the link")
            shot("pad-apps-submitted-essays-add")
            app.alerts.firstMatch.buttons["Cancel"].tap()
            sleep(1)
        }

        let nw = app.descendants(matching: .any)["apps-school-northwestern"].firstMatch
        XCTAssertTrue(nw.waitForExistence(timeout: 10), "the tracker has no Northwestern")
        looks = 0
        while !nw.isHittable && looks < 7 { app.swipeDown(); sleep(1); looks += 1 }
        nw.tap()
        let menu = app.descendants(matching: .any)["school-more"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the school's page didn't open")
        sleep(2)
        shot("pad-apps-school")
        XCTAssertFalse(app.navigationBars["Claude"].exists, "the school's page is called Claude in its bar")
        // the Result card (Dec 7): the portal saved through the laptop's backend; a result where this iPad's core records one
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
        shot("pad-apps-school-results-day")
        // the result is asked for once the school is sent (Dec 23): mark it applied first
        let applied = app.buttons["school-applied"].firstMatch
        if applied.exists {
            var ups = 0
            while (!applied.isHittable || applied.frame.minY < app.frame.height * 0.1) && ups < 5 { app.swipeDown(); ups += 1 }
            applied.tap()
            sleep(2)
            shot("pad-apps-school-sent")
        }
        let result = app.buttons["school-result"].firstMatch
        if result.waitForExistence(timeout: 3) {
            // deferred first (Dec 7): Since you applied, where this iPad's core has appsSince; Keep as a note makes the note
            result.tap()
            let deferred = app.buttons["Deferred"].firstMatch
            XCTAssertTrue(deferred.waitForExistence(timeout: 5), "the result menu has no Deferred")
            deferred.tap()
            let since = app.descendants(matching: .any)["school-since"].firstMatch
            if since.waitForExistence(timeout: 10) {
                let keep = app.buttons["school-since-keep"].firstMatch
                XCTAssertTrue(keep.waitForExistence(timeout: 5), "Since you applied has no Keep as a note")
                keep.tap()
                XCTAssertTrue(app.buttons["school-since-open"].firstMatch.waitForExistence(timeout: 10), "Keep didn't make Since I applied.md")
                sleep(1)
                shot("pad-apps-school-since")
            } else {
                // this iPad's core is older than the laptop's: no appsSince, so no card (it shows once the core is rebuilt)
                sleep(1)
                shot("pad-apps-school-since-older-core")
            }
            // round 6: the letter step's The facts brings Since you applied into view, and the midyear step's Draft it opens
            // Claude with the ask written, for him to send (where this core keeps the steps' keys; an older one writes none)
            let theFacts = app.buttons["school-task-since"].firstMatch
            var stepTries = 0
            while theFacts.exists && !theFacts.isHittable && stepTries < 4 { app.swipeUp(); stepTries += 1 }
            if theFacts.waitForExistence(timeout: 3) {
                theFacts.tap()
                sleep(1)
                shot("pad-apps-school-the-facts")
                let draftIt = app.buttons["school-task-voice"].firstMatch
                stepTries = 0
                while draftIt.exists && !draftIt.isHittable && stepTries < 4 { app.swipeUp(); stepTries += 1 }
                XCTAssertTrue(draftIt.exists, "the midyear step has no Draft it")
                draftIt.tap()
                let ask = app.descendants(matching: .any)["claude-input"].firstMatch
                XCTAssertTrue(ask.waitForExistence(timeout: 10), "Draft it didn't open Claude")
                XCTAssertTrue(((ask.value as? String) ?? "").contains("midyear grades"), "the ask isn't written: \(String(describing: ask.value))")
                sleep(1)
                shot("pad-apps-school-draft-it")
                let closeClaude = app.buttons["claude-close"].firstMatch
                if closeClaude.exists { closeClaude.tap() }
                sleep(1)
            } else {
                shot("pad-apps-school-steps-older-core")
            }
            stepTries = 0
            // back up to Change: after the steps' swipes it can sit under the navigation bar and still count as hittable
            // (the iPhone's, train 4 run 8: the tap at y 37 opened no menu)
            while (!result.isHittable || result.frame.minY < app.frame.height * 0.15) && stepTries < 6 { app.swipeDown(); stepTries += 1 }
            result.tap()
            let admitted = app.buttons["Admitted"].firstMatch
            XCTAssertTrue(admitted.waitForExistence(timeout: 5), "the result menu has no Admitted")
            admitted.tap()
            XCTAssertTrue(app.buttons["school-offer"].firstMatch.waitForExistence(timeout: 10), "an admit has no Add the offer")
        }
        sleep(1)
        shot("pad-apps-school-result")
        // the site check is in the one Claude menu (Dec 23)
        let claude = app.buttons["school-claude"].firstMatch
        XCTAssertTrue(claude.waitForExistence(timeout: 5), "the page has no Ask Claude")
        var downs = 0
        while (!claude.isHittable || claude.frame.minY < app.frame.height * 0.1) && downs < 6 { app.swipeDown(); downs += 1 }
        claude.tap()
        sleep(1)
        shot("pad-apps-school-menu")
        let check = app.buttons["Check the school's site"].firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 5), "the menu has no site check")
        check.tap()
        // a tap on the menu's first row can land while the menu is still settling and do nothing (Nov 23): tap again
        let cancel = app.buttons["Cancel"].firstMatch
        if !cancel.waitForExistence(timeout: 5), check.exists { check.tap() }
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "the site check didn't open")
        sleep(1)
        shot("pad-apps-sitecheck")
        cancel.tap()
        sleep(1)

        let back = app.buttons["Applications"].firstMatch
        back.tap()
        sleep(1)
        let research = app.buttons["Research"].firstMatch
        XCTAssertTrue(research.waitForExistence(timeout: 10), "no Research switch")
        research.tap()
        sleep(5)
        shot("pad-apps-research")
    }
}
