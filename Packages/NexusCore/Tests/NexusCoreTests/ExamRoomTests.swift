import XCTest
@testable import NexusCore

/// The exam's room on its task (Dec 11 2026): the exam's own task, and his own "<Subject> final exam" beside it, find the
/// finals row with the room; other tasks find none.
final class ExamRoomTests: XCTestCase {
    let rows: [JSONValue] = [
        .object([("id", .string("x1")), ("ws", .object([("id", .string("econ")), ("name", .string("Economics HL"))])),
                 ("date", .string("2026-12-11")), ("time", .string("11:30")), ("room", .string("M18"))]),
    ]

    func testTheExamsOwnTaskAndHisFinalBesideItFindTheRoom() {
        XCTAssertEqual(ExamRoom.row(forId: "x1", title: "Paper 1 exam", done: false, workstream: "econ", due: "2026-12-11", in: rows)?["room"]?.string, "M18")
        XCTAssertEqual(ExamRoom.row(forId: "f1", title: "Economics HL final exam", done: false, workstream: "econ", due: "2026-12-11", in: rows)?["room"]?.string, "M18")
    }

    func testOtherTasksFindNone() {
        XCTAssertNil(ExamRoom.row(forId: "n1", title: "Read chapter 3", done: false, workstream: "econ", due: "2026-12-11", in: rows))
        XCTAssertNil(ExamRoom.row(forId: "f2", title: "Economics HL final exam", done: false, workstream: "econ", due: "2026-12-12", in: rows), "another day")
        XCTAssertNil(ExamRoom.row(forId: "f3", title: "Economics HL final exam", done: true, workstream: "econ", due: "2026-12-11", in: rows), "done")
        XCTAssertFalse(ExamRoom.looksLikeExam("exam notes"))
        XCTAssertFalse(ExamRoom.looksLikeExam("Prep for the mini-exam"))
        XCTAssertTrue(ExamRoom.looksLikeExam("Math final exam"))
    }
}
