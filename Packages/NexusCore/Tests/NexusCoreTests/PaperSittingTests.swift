import XCTest
@testable import NexusCore

/// Sit it on a paper's board (nexus desktop/src/board/sitting.tsx, backend bank.rs bankSitting): the answer read, the clock's
/// words, the marks typed, and the board at a question.
final class PaperSittingTests: XCTestCase {
    func testASittingReadsTheClockTheQuestionsAndTheScore() throws {
        let v = try JSONValue.parse("""
        {"paper": "p.pdf", "sitting": {"minutes": 60, "started": 1733400000, "used": 1500, "left": 2100, "running": true, "done": null},
         "questions": [{"q": "1", "marks": 2, "got": 2, "of": 2, "from": {"page": 0, "y": 0.1}},
                       {"q": "2a", "marks": 3, "got": 1, "of": 3, "from": {"page": 0, "y": 0.6}},
                       {"q": "3", "marks": null, "got": null, "of": null, "from": {"page": 1, "y": 0.2}}],
         "marked": 2, "score": {"got": 3, "of": 5, "outOf": 5},
         "units": [{"code": "R3.2", "title": "Redox", "got": 1, "of": 3}, {"code": "S1", "title": "Atoms", "got": 2, "of": 2}]}
        """)
        let s = try XCTUnwrap(PaperSitting(v))
        let c = try XCTUnwrap(s.clock)
        XCTAssertEqual(c.minutes, 60)
        XCTAssertTrue(c.running)
        XCTAssertFalse(c.done)
        XCTAssertEqual(c.key, "1733400000:1500")
        XCTAssertEqual(s.questions.map(\.q), ["1", "2a", "3"])
        XCTAssertEqual(s.questions[1].from.y, 0.6, accuracy: 0.001)
        XCTAssertEqual(s.total, "3 / 5 · 60%")
        XCTAssertEqual(s.lostMost, "Lost most: Redox (2)")
        XCTAssertEqual(s.firstToMark, 2)
        // done: a finished sitting stops running
        let d = try XCTUnwrap(PaperSitting(try JSONValue.parse("""
        {"sitting": {"minutes": 90, "started": 1, "used": 10, "left": 5390, "running": false, "done": 1733400000}, "questions": []}
        """)))
        XCTAssertEqual(d.clock?.done, true)
        // none yet
        XCTAssertNil(try XCTUnwrap(PaperSitting(try JSONValue.parse(#"{"sitting": null, "questions": []}"#))).clock)
    }

    func testTheClockInWords() {
        XCTAssertEqual(PaperSitting.hms(5025), "1:23:45")
        XCTAssertEqual(PaperSitting.hms(300), "5:00")
        XCTAssertEqual(PaperSitting.hms(-4), "0:00")
        XCTAssertEqual(PaperSitting.hm(84 * 60), "1h 24m")
        XCTAssertEqual(PaperSitting.hm(120 * 60), "2h")
        XCTAssertEqual(PaperSitting.hm(45 * 60), "45m")
    }

    func testMarksTyped() {
        XCTAssertEqual(PaperSitting.typed(got: "2", of: "3")?.got, 2)
        XCTAssertEqual(PaperSitting.typed(got: "1,5", of: "3")?.got, 1.5)
        XCTAssertNil(PaperSitting.typed(got: "", of: "3")!.got) // blank takes the mark back
        XCTAssertNotNil(PaperSitting.typed(got: "", of: "3"))
        XCTAssertNil(PaperSitting.typed(got: "2", of: ""))
        XCTAssertNil(PaperSitting.typed(got: "x", of: "3"))
    }

    func testTheBoardAtAQuestionAndItsAnswer() throws {
        let segs = [
            BoardFiles.PdfSegment(page: 0, x: 10, y: 0, w: 600, h: 800, top: 0, bottom: 1),
            BoardFiles.PdfSegment(page: 1, x: 10, y: 820, w: 600, h: 400, top: 0, bottom: 0.5),
            BoardFiles.PdfSegment(page: 1, x: 10, y: 1240, w: 600, h: 400, top: 0.5, bottom: 1),
        ]
        let p = try XCTUnwrap(PaperSitting.boardPoint(segs, page: 1, y: 0.75))
        XCTAssertEqual(p.x, 10)
        XCTAssertEqual(p.y, 1440, accuracy: 0.01)
        XCTAssertNil(PaperSitting.boardPoint(segs, page: 4, y: 0.1))
        let map = try JSONValue.parse("""
        {"path": "p.pdf", "paper": [{"q": "1", "from": {"page": 0, "y": 0.1}, "ms": {"q": "1", "page": 0, "y": 0.2}},
                                    {"q": "2a", "from": {"page": 0, "y": 0.6}, "ms": {"q": "2a", "page": 1, "y": 0.4}}],
         "ms": {"path": "p MS.pdf"}}
        """)
        let a = try XCTUnwrap(PaperSitting.answer(map, q: "2a"))
        XCTAssertEqual(a.path, "p MS.pdf")
        XCTAssertEqual(a.page, 1)
        XCTAssertNil(PaperSitting.answer(map, q: "9"))
    }
}
