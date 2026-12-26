import XCTest
@testable import NexusCore

/// Arrows on a board (BoardArrows): where they leave and reach their things, by the laptop's cases, and how each is drawn.
final class BoardArrowsTests: XCTestCase {
    typealias A = BoardArrows
    typealias Box = BoardArrows.Box
    typealias Pt = BoardArrows.Pt

    /// arrows/cases.json (nexus dev/shared).
    func testTheSharedCases() throws {
        let url: URL = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/shared/arrows/cases.json")
        let all: [JSONValue] = try JSONValue.parse(String(contentsOf: url, encoding: .utf8))["cases"]?.array ?? []
        XCTAssertGreaterThan(all.count, 5)
        for c in all {
            let name: String = c["name"]?.string ?? ""
            func end(_ id: String) -> A.End {
                let b: [Double] = (c["things"]?[id]?.array ?? []).compactMap(\.number)
                return A.End(key: id, box: Box(b[0], b[1], b[2], b[3]))
            }
            let arrows = (c["arrows"]?.array ?? []).enumerated().map { i, r in
                (id: "a\(i)", a: end(r.array?[0].string ?? ""), b: end(r.array?[1].string ?? ""))
            }
            let got: [String: A.Ends] = A.ends(arrows)
            let want: [JSONValue] = c["ends"]?.array ?? []
            XCTAssertEqual(arrows.count, want.count, name)
            for (i, w) in want.enumerated() {
                let e: A.Ends = try XCTUnwrap(got["a\(i)"])
                let v: [JSONValue] = w.array ?? []
                XCTAssertEqual([e.from.rawValue, e.to.rawValue], [v[0].string, v[1].string], name)
                XCTAssertEqual([e.p.x, e.p.y], (v[2].array ?? []).compactMap(\.number), name)
                XCTAssertEqual([e.q.x, e.q.y], (v[3].array ?? []).compactMap(\.number), name)
            }
        }
    }

    private let level = A.Ends(from: .r, to: .l, p: Pt(0, 0), q: Pt(200, 100))

    func testTheLines() {
        // (the numbers are what the laptop's `drawn` gives for the same ends)
        let c = A.drawn(level, .curve, .end)
        XCTAssertEqual(c.path, [.move(Pt(0, 0)), .curve(Pt(100, 0), Pt(100, 100), to: Pt(200 - 9 * 0.7, 100))])
        XCTAssertEqual(c.mid, Pt(100, 50))
        XCTAssertEqual(c.heads, [A.HeadAt(at: Pt(200, 100), turn: 0)])
        let e = A.drawn(level, .elbow, .both)
        XCTAssertEqual(e.path.count, 6)
        XCTAssertEqual(e.path[1], .line(Pt(88, 0)))
        XCTAssertEqual(e.path[2], .quad(Pt(100, 0), to: Pt(100, 12)))
        XCTAssertEqual(e.path[4], .quad(Pt(100, 100), to: Pt(112, 100)))
        XCTAssertEqual(e.heads.map { abs($0.turn) }, [0, 180])
        XCTAssertEqual(e.mid, Pt(100, 50))
        let s = A.drawn(A.Ends(from: .b, to: .t, p: Pt(0, 0), q: Pt(0, 90)), .straight, .none)
        XCTAssertEqual(s.path, [.move(Pt(0, 0)), .line(Pt(0, 90))])
        XCTAssertTrue(s.heads.isEmpty)
        XCTAssertEqual(A.drawn(A.Ends(from: .b, to: .t, p: Pt(0, 0), q: Pt(0, 90)), .straight, .end).heads.first?.turn, 90)
        // as good as level: no corners
        XCTAssertEqual(A.drawn(A.Ends(from: .r, to: .l, p: Pt(0, 0), q: Pt(200, 1)), .elbow, .none).path.count, 2)
        // zoomed out, the line stops sooner under a bigger head
        guard case .curve(_, _, let to)? = A.drawn(level, .curve, .end, k: 2).path.last else { return XCTFail("no curve") }
        XCTAssertEqual(to.x, 200 - 12.6, accuracy: 0.001)
    }

    func testTheHead() {
        let h = A.headPath(A.HeadAt(at: Pt(10, 20), turn: 90))
        guard case .line(let p) = h[1] else { return XCTFail("no side") }
        XCTAssertEqual(p.x, 14.4, accuracy: 0.001)
        XCTAssertEqual(p.y, 11, accuracy: 0.001)
        XCTAssertEqual(h.last, .close)
    }

    func testTheLabels() {
        let line = [Pt(0, 0), Pt(200, 0)]
        func l(_ id: String, _ pts: [Pt]) -> A.Label { A.Label(id: id, pts: pts, mid: Pt(100, 0), w: 30, h: 20) }
        let two = A.labelSpots([l("a", line), l("b", line)])
        XCTAssertEqual(two["a"], Pt(100, 0))
        XCTAssertEqual(two["b"], Pt(60, 0), "the second one goes along the line")
        XCTAssertNil(A.labelSpots([A.Label(id: "s", pts: [Pt(0, 0), Pt(40, 0)], mid: Pt(20, 0), w: 60, h: 20)], k: 2)["s"], "it would hide the arrow")
        XCTAssertEqual(A.away(line, 100, 7), 7)
        XCTAssertEqual(A.away(line, -3, 4), 5)
        XCTAssertEqual(A.keepK(1), 1)
        XCTAssertEqual(A.keepK(0.5), 1.851, accuracy: 0.002)
    }

    func testMakingOne() throws {
        XCTAssertEqual(A.newAt(Box(0, 0, 100, 40), 300, 20, w: 240, h: 32), Pt(305, 4))
        XCTAssertEqual(A.newAt(Box(0, 0, 100, 40), 50, 200, w: 240, h: 32), Pt(-70, 205))
        let day = Date(timeIntervalSince1970: 0)
        let it = A.item(id: "ar1", a: .object([("on", .string("x"))]), b: .object([("on", .string("y"))]), from: Box(0, 50, 100, 90), color: .blue, line: .elbow, by: "iPad", now: day)
        XCTAssertTrue(A.isArrow(it))
        XCTAssertEqual(it.string("color"), "#3D7BE0")
        XCTAssertEqual([it.x, it.y], [104, 28])
        XCTAssertEqual(it.string("line"), "elbow")
        XCTAssertEqual(it.string("made"), "1970-01-01T00:00:00Z")
        XCTAssertEqual(A.color(it), .blue)
        XCTAssertEqual(A.heads(it), .end)
        XCTAssertNil(A.item(id: "a", a: .object([]), b: .object([]), from: Box(0, 0, 1, 1), color: nil, line: .curve, by: "", now: day).json["line"], "a curve isn't written")
        XCTAssertFalse(A.isArrow(it.with("show", nil)), "an ordinary link")
        XCTAssertFalse(A.isArrow(it.with("b", .object([("on", .string("y")), ("board", .string("Other.board"))]))), "an end on another board")
        XCTAssertEqual(A.ownHex(it.with("color", .string("#7C5CFF"))), "#7C5CFF")
        XCTAssertNil(A.ownHex(it))
    }

    func testASpotOnAPage() throws {
        let s = BoardFiles.PdfSegment(page: 1, x: 100, y: 1000, w: 800, h: 500, top: 0.5, bottom: 1)
        let top = BoardFiles.PdfSegment(page: 1, x: 100, y: 400, w: 800, h: 500, top: 0, bottom: 0.5)
        let e = A.pageEnd("p", s, x: 300, y: 1250)
        XCTAssertEqual(e["page"]?.number, 2)
        XCTAssertEqual(e["fx"]?.number, 0.25)
        XCTAssertEqual(e["fy"]?.number, 0.75)
        XCTAssertEqual(try XCTUnwrap(A.pageSpot(e, [top, s])).box, Box(296, 1246, 304, 1254), "found again in the page's own part")
        XCTAssertNil(A.pageSpot(e, []))
        XCTAssertFalse(A.same(e, A.pageEnd("p", s, x: 400, y: 1250)), "two spots on one page can be joined")
        XCTAssertTrue(A.same(.object([("on", .string("x"))]), .object([("on", .string("x"))])))
    }

    func testTheDotsKeepOutOfTheWay() {
        let b = Box(100, 100, 300, 140), handle = Pt(304, 144)
        func dot(_ x: Double, _ y: Double) -> A.Side? { A.dot(at: Pt(x, y), b, out: 28, reach: 24, handle: handle) }
        XCTAssertEqual(dot(328, 120), .r)
        XCTAssertEqual(dot(200, 72), .t)
        XCTAssertNil(dot(200, 120), "on the thing")
        XCTAssertNil(dot(308, 120), "at its edge")
        XCTAssertNil(dot(313, 143), "nearer the handle")
        XCTAssertNil(dot(400, 120), "away from it")
    }
}
