import XCTest
@testable import NexusCore

/// Sections on a board (BoardSections): what is in what, by the cases the laptop and its core keep to, and what they do with it.
final class BoardSectionsTests: XCTestCase {
    typealias Box = BoardSections.Box
    typealias Thing = BoardSections.Thing

    /// sections/cases.json (nexus dev/shared): the smallest section a thing's middle is in.
    func testTheSharedCases() throws {
        let url: URL = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/shared/sections/cases.json")
        let all: [JSONValue] = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))["cases"]?.array ?? []
        XCTAssertGreaterThan(all.count, 3)
        for c in all {
            let name: String = c["name"]?.string ?? ""
            let rows: [JSONValue] = c["things"]?.array ?? []
            let things: [Thing] = rows.map { t in
                let b: [Double] = (t["box"]?.array ?? []).compactMap(\.number)
                return Thing(id: t["id"]?.string ?? "", box: Box(b[0], b[1], b[2], b[3]), section: t["section"]?.bool == true)
            }
            let homes: [String: String] = BoardSections.homes(things)
            for (t, row) in zip(things, rows) { XCTAssertEqual(homes[t.id], row["in"]?.string, "\(name): \(t.id)") }
        }
    }

    private let nested: [Thing] = [
        Thing(id: "big", box: Box(0, 0, 1000, 800), section: true), Thing(id: "small", box: Box(100, 100, 500, 400), section: true),
        Thing(id: "a", box: Box(120, 120, 220, 180)), Thing(id: "b", box: Box(600, 500, 700, 560)), Thing(id: "c", box: Box(1100, 10, 1200, 60)),
    ]

    func testWhatGoesAlong() {
        let homes = BoardSections.homes(nested)
        XCTAssertEqual(BoardSections.inside(["big"], homes: homes), ["small", "a", "b"])
        XCTAssertEqual(BoardSections.inside(["small"], homes: homes), ["a"])
        XCTAssertEqual(BoardSections.inside(["big", "small"], homes: homes), ["a", "b"])
        XCTAssertEqual(BoardSections.inside([], homes: homes), [])
        XCTAssertTrue(BoardSections.within("small", ["big"], homes: homes), "ink in the small one is in the big one too")
        XCTAssertFalse(BoardSections.within(nil, ["big"], homes: homes))
    }

    func testWhereThingsLand() {
        let homes = BoardSections.homes(nested), secs = nested.filter(\.section), c = [nested[4]], a = [nested[2]]
        XCTAssertEqual(BoardSections.landing(c, dx: -900, dy: 200, sections: secs, was: homes, moving: []), ["small"])
        XCTAssertEqual(BoardSections.landing(c, dx: -900, dy: 200, sections: secs, was: homes, moving: ["small"]), ["big"])
        XCTAssertEqual(BoardSections.landing(c, dx: 0, dy: 5, sections: secs, was: homes, moving: []), [])
        XCTAssertEqual(BoardSections.landing(a, dx: 10, dy: 10, sections: secs, was: homes, moving: []), [], "it stays where it was")
        XCTAssertEqual(BoardSections.folded(atX: 150, y: 150, sections: secs, homes: homes, shut: ["big"]), "big")
        XCTAssertNil(BoardSections.folded(atX: 600, y: 600, sections: secs, homes: homes, shut: ["small"]))
    }

    func testResizedAndPutRound() {
        let b = Box(0, 0, 300, 200)
        XCTAssertEqual(BoardSections.resized(b, .se, 10.4, -20.6), Box(0, 0, 310, 179))
        XCTAssertEqual(BoardSections.resized(b, .nw, 500, 500), Box(180, 120, 300, 200), "never too small, the far corner stays")
        XCTAssertEqual(BoardSections.resized(b, .e, -500, 40), Box(0, 0, 120, 200))
        XCTAssertEqual(BoardSections.resized(b, .w, -2.5, 0).x0, -2, "a half goes up, as on the laptop")
        XCTAssertEqual(BoardSections.around(Box(10.5, 20, 200, 100)), Box(-18, -8, 228, 128))
        XCTAssertEqual(BoardSections.around(Box(10.5, 20, 200, 100), onSections: true).y0, -38)
        XCTAssertEqual(BoardSections.around(Box(0, 0, 1, 1)), Box(-28, -28, 92, 52))
        XCTAssertEqual(BoardSections.drawn(Box(4.4, 5.6, 50, 300)), Box(4, 6, 124, 300))
    }

    func testTidied() {
        // two of a width: two columns, the third under the shorter
        let same: [Thing] = [Thing(id: "a", box: Box(300, 10, 400, 110)), Thing(id: "b", box: Box(7, 0, 107, 50)), Thing(id: "c", box: Box(20, 300, 120, 340))]
        XCTAssertEqual(BoardSections.readingOrder(same).map(\.id), ["b", "a", "c"])
        let t = BoardSections.tidied(same, x: 24, y: 24, width: 230)
        func at(_ things: [Thing], _ m: [String: (dx: Double, dy: Double)], _ id: String) -> [Double] {
            guard let b = things.first(where: { $0.id == id })?.box, let d = m[id] else { return [] }
            return [b.x0 + d.dx, b.y0 + d.dy]
        }
        XCTAssertEqual(at(same, t.moves, "b"), [24, 24])
        XCTAssertEqual(at(same, t.moves, "a"), [148, 24])
        XCTAssertEqual(at(same, t.moves, "c"), [24, 98])
        XCTAssertEqual([t.endX, t.endY], [248, 138])
        // one too wide for two columns: rows
        let mixed: [Thing] = [Thing(id: "wide", box: Box(0, 0, 200, 50)), Thing(id: "x", box: Box(0, 100, 60, 130)), Thing(id: "y", box: Box(90, 100, 150, 160))]
        let r = BoardSections.tidied(mixed, x: 0, y: 0, width: 210)
        XCTAssertEqual(at(mixed, r.moves, "x"), [0, 74])
        XCTAssertEqual(at(mixed, r.moves, "y"), [84, 74])
        XCTAssertTrue(BoardSections.tidied([], x: 5, y: 6, width: 100).moves.isEmpty)
    }

    /// Ink a fold keeps off the canvas goes back to its own place among the strokes.
    func testHeldInkKeepsItsPlace() {
        let order = ["1", "2", "3", "4"]
        XCTAssertEqual(BoardSections.merged(shown: ["1", "4", "new"], held: ["2", "3"], order: order), ["1", "2", "3", "4", "new"])
        XCTAssertEqual(BoardSections.merged(shown: ["new"], held: ["2", "3"], order: order), ["2", "3", "new"], "its neighbours were rubbed out")
        XCTAssertEqual(BoardSections.merged(shown: [], held: ["4"], order: order), ["4"])
        XCTAssertEqual(BoardSections.merged(shown: ["2", "1"], held: [], order: order), ["2", "1"])
    }

    func testAsItIsWritten() throws {
        let it = BoardSections.item(id: "sec1", box: Box(10, 20, 400, 300), color: .blue)
        XCTAssertEqual(it.cleanJSON, try JSONValue.parse(#"{"id":"sec1","type":"section","x":10,"y":20,"w":390,"h":280,"title":"","color":"blue"}"#))
        XCTAssertNil(BoardSections.item(id: "s", box: Box(0, 0, 1, 1), color: nil).json["color"])
        XCTAssertFalse(it.isForeign)
        XCTAssertTrue(BoardSections.isFolded(it.with("fold", .bool(true))))
        XCTAssertNil(it.with("fold", .bool(true)).with("fold", nil).json["fold"], "an open one says nothing")
        XCTAssertEqual(BoardSections.countWords(things: 1, ink: 0), "1 thing")
        XCTAssertEqual(BoardSections.countWords(things: 3, ink: 2), "3 things + ink")
        XCTAssertEqual(BoardSections.countWords(things: 0, ink: 2), "ink")
        XCTAssertEqual(BoardSections.countWords(things: 0, ink: 0), "empty")
    }
}
