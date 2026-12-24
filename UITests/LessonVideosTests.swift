// covers: Sources/Study/LessonVideoViews.swift, Sources/Screens/ClassCard.swift, NC/LessonVideos.swift, Sources/Learn/LearnMap.swift, Sources/Learn/LearnWeb.swift
import XCTest
import UIKit

/// Learn's explainer videos (Dec 7 2026, round 6) on the iPad (this class) and the iPhone (LessonVideosPhoneTests). With
/// `-NexusTestSchoolDay` Chemistry HL's R3.2 (the unit being taught at 09:20) has a lesson, "Electrochemical cells", with its clip
/// in study/learn/clips/: the class card's Watch opens it in the player, and so does the unit's page (Study › Chemistry HL ›
/// R3 › R3.2), whose row in the theme carries a play mark. "lesson-video-…" screenshots are in ui-check's log.
class LessonVideosTests: XCTestCase {
    var app = XCUIApplication()
    var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    class var forPhone: Bool { false }

    override func setUpWithError() throws {
        try XCTSkipIf(phone != Self.forPhone, Self.forPhone ? "iPhone only" : "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = phone ? .portrait : .landscapeLeft
    }

    func shot(_ base: String) {
        let name = phone ? "phone-" + base : base
        print("UISTEP \(Date().timeIntervalSince1970) \(name)")
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func tap(_ id: String, _ why: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 15), why)
        e.tap()
    }

    func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-NexusTestSchoolDay"]
        app.launch()
    }

    /// Swipes the page (from the middle of the screen, never its edges) until the element is on screen.
    func reachOnPage(_ e: XCUIElement) -> Bool {
        var n = 0
        while !(e.exists && e.isHittable) && n < 8 {
            let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6))
            let to = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            n += 1
        }
        return e.exists && e.isHittable
    }

    /// A row of the Study page, which opens with the subject's tools: swipe its list (down the page first, then back up) until
    /// the row is on screen (a list only builds the rows near the screen)
    func reachRow(_ id: String) -> Bool {
        let row = el(id)
        let shelf = el("shelf-learn")
        // the Learn group can sit below the screen's edge (Start studying is a tall row): the page's first row says it is there too
        let top = el("start-studying")
        _ = shelf.waitForExistence(timeout: 15)
        var index: Int?
        var n = 0
        while !(row.exists && row.isHittable) && n < 14 {
            if index == nil {
                let probe = shelf.exists ? shelf : row.exists ? row : top
                if probe.exists {
                    let p = CGPoint(x: probe.frame.midX, y: probe.frame.midY)
                    index = app.collectionViews.allElementsBoundByIndex.lastIndex { $0.frame.contains(p) }
                }
            }
            let list = index.map { app.collectionViews.element(boundBy: $0) } ?? app.collectionViews.firstMatch
            if row.exists {
                if row.frame.midY < list.frame.midY { list.swipeDown() } else { list.swipeUp() }
            } else if n < 6 {
                list.swipeUp()
            } else {
                list.swipeDown()
            }
            sleep(1)
            n += 1
        }
        return row.exists && row.isHittable
    }

    /// The player is up with the clip (not the "isn't on this device yet" note), then closed with Done.
    func playerOpens(_ shotName: String) {
        let player = el("lesson-player")
        XCTAssertTrue(player.waitForExistence(timeout: 15), "Watch didn't open the lesson's video")
        XCTAssertFalse(el("lesson-player-missing").exists, "the player says the clip isn't here")
        XCTAssertTrue(app.navigationBars["Electrochemical cells"].firstMatch.exists || app.staticTexts["Electrochemical cells"].firstMatch.exists,
                      "the player doesn't name the lesson")
        sleep(1)
        shot(shotName)
        tap("lesson-player-done", "the player has no Done")
        XCTAssertTrue(player.waitForNonExistence(timeout: 10), "Done didn't close the player")
    }

    func testWatchOnTheClassCard() {
        launch()
        if phone {
            let tab = app.tabBars.buttons["Today"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 30), "no Today tab")
            tab.tap()
        } else {
            let today = app.buttons["Today"].firstMatch.exists ? app.buttons["Today"].firstMatch : app.staticTexts["Today"].firstMatch
            XCTAssertTrue(today.waitForExistence(timeout: 30), "the app isn't up")
            today.tap()
        }
        XCTAssertTrue(el("class-card-now").waitForExistence(timeout: 20), "Today has no In class now card")
        let watch = el("class-card-watch")
        XCTAssertTrue(watch.waitForExistence(timeout: 10), "the class card has no Watch for R3.2's lesson")
        XCTAssertTrue(reachOnPage(watch), "Watch is off the screen")
        sleep(1)
        shot("lesson-video-card")
        watch.tap()
        playerOpens("lesson-video-card-player")
    }

    /// The unit's page has "Learn this unit" (its lessons done and the next one); it opens Learn on R3.2's lessons, the lesson with
    /// the clip has "Watch the video", which plays it in the same player, and the page behind it can play it again.
    func testLearnThisUnitAndItsVideo() {
        launch()
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 30), "no Go tab")
            more.tap()
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(reachRow("study-theme-R3"), "Chemistry's Study has no R3 theme row")
        el("study-theme-R3").tap()
        let unit = el("study-unit-R3.2")
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "R3's units didn't open")
        unit.tap()
        XCTAssertTrue(app.navigationBars["R3.2"].firstMatch.waitForExistence(timeout: 10), "R3.2 didn't open")
        let learn = el("learn-unit")
        XCTAssertTrue(learn.waitForExistence(timeout: 20), "R3.2's page has no Learn this unit")
        XCTAssertTrue(reachOnPage(learn), "Learn this unit is off the screen")
        XCTAssertTrue(learn.label.contains("lessons done") || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'lessons done'")).firstMatch.exists,
                      "Learn this unit doesn't say how many lessons are done: \(learn.label)")
        sleep(1)
        shot("learn-unit-row")
        learn.tap()
        XCTAssertTrue(el("learn-web").waitForExistence(timeout: 15), "Learn didn't open")
        let lesson = app.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Electrochemical cells'")).firstMatch
        XCTAssertTrue(lesson.waitForExistence(timeout: 25), "Learn didn't open on R3.2's lessons")
        sleep(1)
        shot("learn-unit-lessons")
        lesson.tap()
        let watch = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Watch the video'")).firstMatch
        XCTAssertTrue(watch.waitForExistence(timeout: 20), "the lesson has no Watch the video")
        watch.tap()
        playerOpens("learn-lesson-video-player")
        let again = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Play the video'")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "the page behind the player has no Play the video")
        shot("learn-lesson-video-page")
    }

    func testWatchOnTheUnitsPage() {
        launch()
        if phone {
            let more = app.tabBars.buttons["Go"]
            XCTAssertTrue(more.waitForExistence(timeout: 30), "no Go tab")
            more.tap()
        }
        tap("sidebar-Study", "no Study row")
        sleep(2)
        tap("study-page-chemistry-hl", "no Study page row for Chemistry HL")
        XCTAssertTrue(reachRow("study-theme-R3"), "Chemistry's Study has no R3 theme row")
        el("study-theme-R3").tap()
        let unit = el("study-unit-R3.2")
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "R3's units didn't open")
        // the row reads as one element ("R3.2, …, Has a lesson video") once the theme has found the clips
        var marked = false
        for _ in 0..<10 where !marked {
            marked = unit.label.contains("lesson video") || app.images["Has a lesson video"].firstMatch.exists
            if !marked { sleep(1) }
        }
        XCTAssertTrue(marked, "R3.2's row has no play mark: \(unit.label)")
        shot("lesson-video-theme")
        unit.tap()
        XCTAssertTrue(app.navigationBars["R3.2"].firstMatch.waitForExistence(timeout: 10), "R3.2 didn't open")
        let watch = el("unit-watch")
        XCTAssertTrue(watch.waitForExistence(timeout: 15), "R3.2's page has no lesson video")
        XCTAssertTrue(reachOnPage(watch), "the lesson video row is off the screen")
        sleep(1)
        shot("lesson-video-unit")
        watch.tap()
        playerOpens("lesson-video-unit-player")
    }
}

final class LessonVideosPhoneTests: LessonVideosTests {
    override class var forPhone: Bool { true }
}
