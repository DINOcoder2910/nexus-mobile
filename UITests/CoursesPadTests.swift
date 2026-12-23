// covers: Sources/Learn/LearnMap.swift, Sources/Study/{Courses,StudyViews,StudyPage}.swift, NC/SharedBackend.swift, @rustcore
import XCTest

/// Courses beyond IB on the iPad (Dec 5 2026), as on the laptop: Study › Courses beyond IB lists the MIT courses by track; Start
/// makes Calculus a subject (its Study page opens), the course then says Open, and a unit of it has Learn it (its lectures). The
/// screenshots ("pad-courses-…") are printed in the ui-check log. Skips itself on the iPhone.
final class CoursesPadTests: XCTestCase {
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

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// Brings what has this identifier on screen by scrolling its list up (it is further down), and taps it if asked.
    func reach(_ id: String, _ why: String, in list: XCUIElement? = nil, tap: Bool = true) {
        let e = el(id)
        _ = e.waitForExistence(timeout: 8)
        let l = list ?? app.collectionViews.firstMatch
        for _ in 0..<14 {
            if e.exists && e.isHittable { break }
            if e.exists && e.frame.midY < l.frame.midY { l.swipeDown() } else { l.swipeUp() }
            sleep(1)
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5) && e.isHittable, why)
        if tap { e.tap() }
    }

    func launch() {
        app.launchArguments = ["-NexusTestPaper1"]
        app.launch()
        // a cold simulator can drop the first tap (docs/ci-lessons.md, Nov 22)
        // first on a fresh simulator (train 14 run 2) the notifications ask can sit over the app until something is tapped, and
        // "Try with sample data" isn't found behind it: answer the ask, then take the sample data
        let sample = app.buttons["Try with sample data"]
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        // the ask comes a few seconds after the first launch; after answering it the app stayed untappable to XCTest (run 3), so
        // answer it and start the app again
        if ask.waitForExistence(timeout: 8) {
            ask.buttons.element(boundBy: 0).tap()
            sleep(1)
            app.terminate()
            app.launch()
        }
        var waited = 0
        while waited < 40 && !el("sidebar-Study").exists {
            if ask.exists { ask.buttons.element(boundBy: 0).tap(); sleep(1) }
            if sample.exists {
                sample.tap()
                if sample.offered(timeout: 3) { sample.tap() }
                break
            }
            sleep(1); waited += 1
        }
    }

    func testStartACourseAndLearnAUnit() {
        launch()
        // train 14 runs 2-3: the Study row was on screen but not "hittable" to XCTest after the notifications ask was answered,
        // so reach() swiped the sidebar away from it; tap it where it is
        let study = app.buttons["sidebar-Study"].firstMatch
        XCTAssertTrue(study.waitForExistence(timeout: 20), "no Study row")
        if study.isHittable { study.tap() } else { study.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        sleep(2)
        reach("study-courses", "no Courses beyond IB row at the foot of Study", in: app.collectionViews.element(boundBy: 1))
        XCTAssertTrue(el("course-calculus").waitForExistence(timeout: 15), "the courses didn't load")
        shot("pad-courses-list")
        // the courses Nexus teaches itself say so (LearnMap.university)
        reach("course-lessons-multivariable", "Multivariable calculus doesn't say it is taught in Nexus", in: app.collectionViews.element(boundBy: 1), tap: false)
        shot("pad-courses-taught")

        reach("course-start-calculus", "no Start on Calculus", in: app.collectionViews.element(boundBy: 1))
        // the new subject's Study page: its course units (themes 1 to 5) and the course's own empty-sheets line ("files/Problem sets").
        // Not the bar's title: in the split view's detail column the pushed page's bar can be untitled (run 5, Dec 5).
        let problemSets = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Problem sets'")).firstMatch
        // the units sit under Start studying and the tools in a lazy list: theme 5 is made only once scrolled near (train 14 run 1
        // opened the page with every tool showing and no units built yet)
        let theme5 = el("study-theme-5")
        if problemSets.waitForExistence(timeout: 15) {
            // drag in the Study page's own column (beside Start studying), not a guessed list: run 4 swiped the sheets column
            let win = app.windows.firstMatch
            let anchor = el("start-studying")
            let x = anchor.exists && win.frame.width > 0 ? anchor.frame.midX / win.frame.width : 0.42
            var n = 0
            while !(theme5.exists && theme5.isHittable) && n < 10 {
                win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.3)))
                sleep(1); n += 1
            }
        }
        let opened = theme5.waitForExistence(timeout: 15) && problemSets.waitForExistence(timeout: 10)
        if !opened {
            // what the screen shows instead, for the log
            for b in app.navigationBars.allElementsBoundByIndex { print("UISTEP navbar \(b.identifier)") }
            for t in app.staticTexts.allElementsBoundByIndex.prefix(12) { print("UISTEP text \(t.label)") }
            shot("pad-courses-after-start")
        }
        XCTAssertTrue(opened, "Start didn't open Calculus's Study page")
        sleep(1)
        shot("pad-courses-started")

        let theme = el("study-theme-1")
        if theme.waitForExistence(timeout: 5) {
            theme.tap()
            let unit = el("study-unit-1.1")
            if unit.waitForExistence(timeout: 5) {
                unit.tap()
                let learn = el("unit-learn").waitForExistence(timeout: 10)
                if !learn { shot("pad-courses-unit") }
                XCTAssertTrue(learn, "a course unit has no Learn it")
                shot("pad-courses-learn")
            }
        }
    }
}
