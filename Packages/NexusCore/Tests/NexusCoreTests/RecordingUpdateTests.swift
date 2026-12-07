import XCTest
@testable import NexusCore

/// The read-again card's new tasks and promises (nexus desktop/backend/src/recordings.rs `fresh_tasks`, `fresh_waiting`, with the
/// laptop's own test reading: "Do the sheet!" is the filed "Do the sheet", Mr Hale's mark scheme is new).
final class RecordingUpdateTests: XCTestCase {
    let old = #"""
    {"title":"Redox","summary":"Half-equations.","decisions":["Quiz on Friday"],
     "tasks":[{"title":"Do the sheet","due":"2026-11-24"},{"title":"Read chapter 4 on redox titrations"}],
     "waiting":[{"title":"Post the quiz","who":"Ms Ito"}]}
    """#
    let new = #"""
    {"title":"Something else","summary":"Half-equations; the deadline is 15 Jan.","decisions":["Quiz on Friday","Lab on Monday"],
     "tasks":[{"title":"Do the sheet!","due":"2026-11-24"},{"title":"Email Mr Hale about the deadline","at":30},{"title":"Read chapter 4"},
              {"title":"  "}],
     "waiting":[{"title":"Send the mark scheme","who":"Mr Hale","due":"2026-11-28","at":40},{"title":"Post the quiz","who":"Ms Ito"},
                {"title":"Post the quiz","who":"Mr Hale"},{"title":"Bring a calculator"}]}
    """#

    func testWhatIsNewSinceWhatWasFiled() throws {
        let o = try JSONValue.parse(old)
        let n = try JSONValue.parse(new)
        // "Do the sheet!" is the same task; "Read chapter 4" sits inside the longer filed one; the empty title is nothing
        XCTAssertEqual(RecordingUpdate.freshTasks(old: o, new: n), [1])
        // Ms Ito's quiz was filed; Mr Hale's promises are new (the same words from someone else are another promise); no who, no promise
        XCTAssertEqual(RecordingUpdate.freshWaiting(old: o, new: n), [0, 2])
        XCTAssertTrue(RecordingUpdate.summaryChanged(old: o, new: n))
        XCTAssertFalse(RecordingUpdate.summaryChanged(old: o, new: o))
        XCTAssertEqual(RecordingUpdate.newlyDecided(old: o, new: n), ["Lab on Monday"])
        XCTAssertEqual(RecordingUpdate.freshTasks(old: o, new: o), [])
        XCTAssertEqual(RecordingUpdate.words("Do the sheet!"), "do the sheet")
        XCTAssertEqual(RecordingUpdate.useLabel(0), "Use the new notes")
        XCTAssertEqual(RecordingUpdate.useLabel(1), "Use the new notes and add 1 task")
        XCTAssertEqual(RecordingUpdate.useLabel(3), "Use the new notes and add 3 tasks")
    }
}
