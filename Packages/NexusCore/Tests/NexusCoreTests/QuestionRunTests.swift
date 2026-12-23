import XCTest
@testable import NexusCore

final class QuestionRunTests: XCTestCase {
    private let paper = "notebooks/Chem/P2.board"
    private func stop(_ q: String) -> QuestionRun.Stop { .init(paper: paper, q: q) }
    private func run(at q: String) throws -> QuestionRun {
        try XCTUnwrap(QuestionRun(workstream: "chem", stops: ["1", "2", "2a", "2b", "3"].map(stop), now: stop(q)))
    }
    /// 1, then 2 with its parts (a) and (b), then 3 over a page's end (two parts)
    private var places: [String: QuestionRun.Rects] {
        [stop("1").id: [[0, 0, 800, 300]], stop("2").id: [[0, 300, 800, 900]], stop("2a").id: [[0, 400, 800, 600]],
         stop("2b").id: [[0, 600, 800, 900]], stop("3").id: [[0, 900, 800, 1100], [0, 1200, 800, 1500]]]
    }

    func testNextAndPrevious() throws {
        var r = try run(at: "1")
        XCTAssertFalse(r.hasPrevious)
        XCTAssertTrue(r.hasNext)
        r.go(to: 4)
        XCTAssertEqual(r.now.q, "3")
        XCTAssertFalse(r.hasNext)
        r.go(to: 9)
        XCTAssertEqual(r.at, 4, "past the end stays")
        XCTAssertNil(QuestionRun(workstream: "chem", stops: [stop("1")], now: stop("8")), "a question that isn't in the list has no run")
    }

    func testTheQuestionWrittenOn() throws {
        XCTAssertEqual(try run(at: "1").written(x: 100, y: 500, places: places), 2, "the part, not the whole question round it")
        XCTAssertNil(try run(at: "2").written(x: 100, y: 500, places: places), "on the whole question already: it stays")
        XCTAssertNil(try run(at: "2a").written(x: 100, y: 450, places: places))
        XCTAssertEqual(try run(at: "1").written(x: 100, y: 1300, places: places), 4, "a question's second part")
        XCTAssertNil(try run(at: "1").written(x: 2000, y: 500, places: places), "beside the paper: on no question")
        XCTAssertNil(try run(at: "1").written(x: 100, y: 500, places: [:]))
    }

    func testRoomToWorkMovesWhatIsBelow() {
        // under 2(a), which ends at 600: 2 and 2(a) grow, 2(b) and 3 move down, 1 stays
        let p = QuestionRun.opened(places, line: 599, by: 360)
        XCTAssertEqual(p[stop("1").id], [[0, 0, 800, 300]])
        XCTAssertEqual(p[stop("2").id], [[0, 300, 800, 1260]])
        XCTAssertEqual(p[stop("2a").id], [[0, 400, 800, 960]])
        XCTAssertEqual(p[stop("2b").id], [[0, 960, 800, 1260]])
        XCTAssertEqual(p[stop("3").id], [[0, 1260, 800, 1460], [0, 1560, 800, 1860]])
    }

    func testTheQuestionLookedAt() throws {
        XCTAssertNil(try run(at: "1").seen(top: 100, bottom: 1000, places: places), "some of it still shows")
        XCTAssertEqual(try run(at: "1").seen(top: 950, bottom: 1850, places: places), 4)
        XCTAssertNil(try run(at: "3").seen(top: 550, bottom: 1150, places: places), "3 starts in the upper two thirds")
        XCTAssertEqual(try run(at: "3").seen(top: 0, bottom: 600, places: places), 0, "back at the top")
        XCTAssertNil(try run(at: "3").seen(top: 5000, bottom: 6000, places: places), "far below everything: it stays")
    }
}
