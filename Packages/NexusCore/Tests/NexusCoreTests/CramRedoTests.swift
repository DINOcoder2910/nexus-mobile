import XCTest
@testable import NexusCore

/// Cram's Redo your mistakes (round 6, D1): cram's own `mistakes` count, or the mistake stack's on an older core, decides
/// whether the section and its Go through them show, so a question marked Hard today is there the night before the paper.
final class CramRedoTests: XCTestCase {
    func testReadsCramsCount() throws {
        let v = try JSONValue.parse(#"{"redo":[],"weak":[],"cards":0,"pages":[],"mistakes":{"total":3,"due":1}}"#)
        let c = CramRedo.read(v)
        XCTAssertEqual(c, CramRedo.Count(total: 3, due: 1))
        XCTAssertEqual(CramRedo.line(CramRedo.Count(total: 3, due: 1)), "3 mistakes, 1 due")
        XCTAssertEqual(CramRedo.line(CramRedo.Count(total: 1, due: 0)), "1 mistake")
    }

    func testAnOlderCoreHasNone() throws {
        let v = try JSONValue.parse(#"{"redo":[],"weak":[],"cards":0,"pages":[]}"#)
        XCTAssertNil(CramRedo.read(v))
        XCTAssertFalse(CramRedo.shows(redo: 0, count: nil), "nothing to redo and nothing counted")
        XCTAssertTrue(CramRedo.shows(redo: 2, count: nil), "the redo tiles alone still show the section")
    }

    func testAFreshHardQuestionShowsTheSection() throws {
        // marked Hard today: no redo tile yet (it waits three days), but one mistake to go through
        XCTAssertTrue(CramRedo.shows(redo: 0, count: CramRedo.Count(total: 1, due: 0)))
        XCTAssertFalse(CramRedo.shows(redo: 0, count: CramRedo.Count(total: 0, due: 0)))
    }

    func testCountsFromTheStack() throws {
        let item = MistakeStack.Item(id: "chemistry-hl|p.pdf#2", ws: "chemistry-hl", paper: "p.pdf", title: "p", q: "2", kind: "hard", due: true)
        let group = MistakeStack.Group(ws: "chemistry-hl", count: 2, label: "Paper 1 mistakes to redo")
        let s = MistakeStack.Stack(items: [item], groups: [group])
        XCTAssertEqual(CramRedo.of(s), CramRedo.Count(total: 3, due: 1))
    }
}
