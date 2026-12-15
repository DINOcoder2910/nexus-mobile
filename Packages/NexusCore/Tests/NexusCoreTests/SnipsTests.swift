import XCTest
@testable import NexusCore

/// A snip from the laptop (Snips.swift): which synced board opens on the iPad by itself.
final class SnipsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_350_000)

    func testBoardOfAPath() {
        XCTAssertEqual(Snips.board(of: "notebooks/Snips/Snip 2026-12-15 19.24.board/tiles/0_0.json"), "notebooks/Snips/Snip 2026-12-15 19.24.board")
        XCTAssertEqual(Snips.board(of: "notebooks/Snips/Snip a.board/board.json"), "notebooks/Snips/Snip a.board")
        XCTAssertNil(Snips.board(of: "notebooks/Snips/notebook.json"))
        XCTAssertNil(Snips.board(of: "notebooks/Chemistry/Redox.board/board.json"))
    }

    func testTheNewestFreshSnipNotOpenedBefore() {
        let made: [String: Date] = [
            "notebooks/Snips/A.board": now.addingTimeInterval(-60),
            "notebooks/Snips/B.board": now.addingTimeInterval(-20),
            "notebooks/Snips/Old.board": now.addingTimeInterval(-3600),
        ]
        let pulled = ["notebooks/Snips/A.board/board.json", "notebooks/Snips/B.board/tiles/0_0.json", "notebooks/Snips/B.board/assets/snip.png",
                      "notebooks/Snips/Old.board/board.json", "tasks.yaml"]
        XCTAssertEqual(Snips.arrived(pulled, created: { made[$0] }, seen: [], now: now), "notebooks/Snips/B.board")
        XCTAssertEqual(Snips.arrived(pulled, created: { made[$0] }, seen: ["notebooks/Snips/B.board"], now: now), "notebooks/Snips/A.board")
        XCTAssertNil(Snips.arrived(["notebooks/Snips/Old.board/board.json"], created: { made[$0] }, seen: [], now: now), "an old snip (a first sync) stays shut")
        XCTAssertNil(Snips.arrived(["tasks.yaml"], created: { made[$0] }, seen: [], now: now))
    }

    func testCreatedAsTheLaptopWritesIt() {
        let d = Snips.created(boardJSON: "{\n  \"format\": \"nexus-board/1\",\n  \"created\": \"2026-12-15T13:52Z\",\n  \"tile\": 1024\n}\n")
        XCTAssertNotNil(d)
        XCTAssertEqual(Snips.created(boardJSON: BoardFormat.boardJSON(created: now)).map { Int($0.timeIntervalSince1970) / 60 }, Int(now.timeIntervalSince1970) / 60)
        XCTAssertNil(Snips.created(boardJSON: "{}"))
    }
}
