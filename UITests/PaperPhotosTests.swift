// covers: Sources/Common/PaperJobsWatch.swift, Sources/Common/RunningNow.swift, Sources/Screens/DropView.swift, Sources/Habits/SortIt.swift, Sources/Common/CaptureSheet.swift, NC/PaperJobs.swift
import XCTest
import UIKit

/// Papers from photos (Dec 11 2026, nexus paperphotos.rs) on the iPad (this class) and the iPhone (PaperPhotosPhoneTests), on
/// Drop's sample (-NexusTestDrop -NexusTestPaperPhotos: IMG_0042 and two more photos from Duo, and a job Claude is part way
/// through): Running now says how far Claude got ("1 of 3 papers sorted"); holding a photo offers "Question bank (3 photos)…",
/// which asks who they are from and queues them (Running now: "3 photos waiting for Claude"), and Undo puts them back in Drop
/// (on the iPad).
/// "papers-…" / "phone-papers-…" screenshots are printed in ui-check's log.
class PaperPhotosTests: DropTests {
    override func testDrop() {}
    override func testDropDark() {}

    func running(_ words: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'running-now' AND label CONTAINS %@", words)).firstMatch
    }

    /// The sidebar (the Go tab on the iPhone), where Running now is.
    func showRunning() {
        if phone {
            let go = app.tabBars.buttons["Go"]
            XCTAssertTrue(go.waitForExistence(timeout: 20), "no Go tab")
            go.tap()
        }
    }

    func testPapersFromPhotos() throws {
        launch(["-NexusTestPaperPhotos", "-NexusTestSlowToast"])
        showRunning()
        let sorting = running("1 of 3 papers sorted")
        XCTAssertTrue(sorting.waitForExistence(timeout: 20), "Running now doesn't say how far Claude got with the papers")
        XCTAssertTrue(sorting.label.contains("Chemistry HL"), "the row doesn't name the question bank: \(sorting.label)")
        shot("papers-1-running")

        openDrop()
        let photo = item("IMG_0042.jpg")
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "the photo from Duo isn't listed")
        photo.press(forDuration: 1.2)
        // a context menu's items are found by their words (as DropTests' Make a task…)
        let bank = app.buttons["Question bank (3 photos)…"].firstMatch
        if !bank.waitForExistence(timeout: 8) {
            let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Question bank'")).firstMatch
            XCTAssertFalse(other.exists, "the menu doesn't take the photos sent together: \(other.exists ? other.label : "")")
            // the core this app was built with has papers from photos only from nexus y69cie on
            throw XCTSkip("this build's core has no papers from photos yet (nexus claude/project-thread-y69cie)")
        }
        shot("papers-2-menu")
        bank.tap()
        // (a sheet with the text editor, PR 223: the caret is in the box, so it is the editor)
        let note = app.webViews["drop-bank-note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 20), "Question bank didn't ask who they are from")
        let words = note.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'from my school teacher' OR label CONTAINS 'from my school teacher'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the box doesn't start with who they are from")
        shot("papers-3-ask")
        app.buttons["drop-bank-go"].firstMatch.tap()
        var waits = 0
        while photo.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(photo.exists, "the photo is still in Drop after Sort them")
        XCTAssertFalse(item("Paper page 2.jpg").exists, "the photos sent with it are still in Drop")
        let undo = app.buttons["toast-bank-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no Undo after Sort them")
        shot("papers-4-queued")

        if phone {
            // Running now is on the Go tab (Undo is checked on the iPad: the toast is gone by the time Go is back)
            showRunning()
            XCTAssertTrue(running("3 photos waiting for Claude").waitForExistence(timeout: 15), "Go's Running now doesn't show the photos waiting for Claude")
            XCTAssertTrue(sorting.exists, "the job Claude is on went from Running now")
            shot("papers-5-waiting")
            return
        }
        let waiting = running("3 photos waiting for Claude")
        XCTAssertTrue(waiting.waitForExistence(timeout: 15), "Running now doesn't show the photos waiting for Claude")
        shot("papers-5-waiting")
        undo.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "Undo didn't put the photos back in Drop")
        waits = 0
        while waiting.exists && waits < 20 { usleep(500_000); waits += 1 }
        XCTAssertFalse(waiting.exists, "the job that was undone is still in Running now")
    }
}

final class PaperPhotosPhoneTests: PaperPhotosTests {
    override class var forPhone: Bool { true }
}
