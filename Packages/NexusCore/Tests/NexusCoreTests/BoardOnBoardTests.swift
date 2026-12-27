import XCTest
@testable import NexusCore

/// A board on a board: its path, its size and its picture's place, as the laptop's boardcard.ts and nearest.ts (dev/unit-boardlook.mjs).
final class BoardOnBoardTests: XCTestCase {
    private let here = "notebooks/Chemistry/Redox.board"

    func testNames() {
        XCTAssertEqual(BoardOnBoard.name("../Chemistry/Acids.board"), "Acids")
        XCTAssertEqual(BoardOnBoard.name("Acids.BOARD/"), "Acids")
        XCTAssertEqual(BoardOnBoard.name(nil), "Board")
        XCTAssertEqual(BoardOnBoard.fileName(" a/b: c? "), "a b  c")
        XCTAssertEqual(BoardOnBoard.fileName("???"), "Untitled")
    }

    func testAnItemIsWrittenAsTheLaptopDoes() throws {
        let it = BoardOnBoard.item(id: "b1", to: "notebooks/Physics/Waves.board", on: here, x: 10.4, y: 20)
        XCTAssertEqual(it.src, "../../Physics/Waves.board")
        XCTAssertEqual(it.w, 380)
        XCTAssertEqual(it.h, 280)
        XCTAssertEqual(it.x, 10)
        XCTAssertFalse(it.isForeign)
        XCTAssertNil(it.string("color"))
        XCTAssertEqual(BoardOnBoard.target(it, on: here), "notebooks/Physics/Waves.board")
        let beside = BoardOnBoard.item(id: "b2", to: "notebooks/Chemistry/Acids.board", on: here, x: 0, y: 0)
        XCTAssertEqual(beside.src, "../Acids.board")
        XCTAssertEqual(BoardOnBoard.target(beside, on: here), "notebooks/Chemistry/Acids.board")
    }

    func testResizedKeepsWhatItDoesNotKnow() throws {
        let it = try XCTUnwrap(BoardItem(JSONValue.parse(#"{"id":"b1","type":"board","x":0,"y":0,"w":380,"h":280,"src":"../A.board","later":7,"color":"blue"}"#)))
        let r = BoardOnBoard.resized(it, from: (380, 280), by: -900, 20)
        XCTAssertEqual(r.w, 180)
        XCTAssertEqual(r.h, 300)
        XCTAssertEqual(r.number("later"), 7)
        XCTAssertEqual(BoardOnBoard.color(r), .blue)
    }

    func testFramedAndFitted() {
        let word = BoardOnBoard.framed(.init(0, 0, 60, 20))
        XCTAssertEqual(word.w, 520)
        let all = BoardOnBoard.fitted(.init(0, 0, 1000, 500), w: 500, h: 500)
        XCTAssertEqual(all.k, 0.5)
        XCTAssertEqual(all.y, 125)
        XCTAssertFalse(all.cut)
        // thirty pages: from the top, as deep as can be made out
        let long = BoardOnBoard.fitted(.init(0, 0, 1000, 30_000), w: 500, h: 250)
        XCTAssertTrue(long.cut)
        XCTAssertEqual(long.y, 0)
        XCTAssertEqual(long.k, 250 / 1100, accuracy: 0.0001)
    }

    func testTheWayBack() {
        var t = BoardOnBoard.Trail()
        t.opened("b", from: "a")
        XCTAssertEqual(t.from["b"], "a")
        t.opened("a", from: "b") // back up
        XCTAssertNil(t.from["a"])
        t.opened("b", from: "b")
        XCTAssertEqual(t.from["b"], "a")
    }
}
