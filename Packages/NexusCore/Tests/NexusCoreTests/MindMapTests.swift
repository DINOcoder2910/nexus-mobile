import XCTest
@testable import NexusCore

/// Mind maps on a board, by the laptop's own cases (Fixtures/shared/mindmap.json, nexus dev/shared).
final class MindMapTests: XCTestCase {
    private func cases() throws -> JSONValue {
        let url: URL = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/mindmap.json")
        return try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }
    private var sizes: MindMap.Size = { _, _ in (0, 0) }
    private func load() throws -> (JSONValue, MapNode) {
        let c: JSONValue = try cases()
        sizes = { _, level in level == 0 ? (160, 48) : level == 1 ? (80, 34) : (Double(60 + 20 * level), 26) }
        return (c, try XCTUnwrap(MapNode(c["root"])))
    }
    private func tree(_ n: MapNode) -> JSONValue { n.kids.isEmpty ? .string(n.text) : .array([.string(n.text), .array(n.kids.map(tree))]) }
    private var n = 0
    private func fresh() -> String { n += 1; return "f\(n)" }
    private func node(_ s: String) throws -> MapNode { try XCTUnwrap(MapNode(JSONValue.parse(s))) }

    func testWhereNodesGo() throws {
        let (c, root) = try load()
        for l in c["layouts"]?.array ?? [] {
            let way: MindMap.Way = try XCTUnwrap(MindMap.Way(rawValue: l["way"]?.string ?? ""))
            let laid = MindMap.layout(root, way, size: sizes)
            let want: [(String, JSONValue)] = l["spots"]?.object ?? []
            XCTAssertEqual(laid.spots.count, want.count)
            for (id, w) in want {
                let s: MindMap.Spot = try XCTUnwrap(laid.spot(id))
                let got: JSONValue = .array([.number(s.x), .number(s.y), s.color.map { .string($0) } ?? .null, .number(Double(s.hides))])
                XCTAssertEqual(got, w, "\(way) \(id)")
            }
            let b: MindMap.Box = laid.box
            XCTAssertEqual([b.left, b.top, b.right, b.bottom], (l["box"]?.array ?? []).compactMap(\.number))
            XCTAssertEqual(laid.lines.map(\.d), (l["lines"]?.array ?? []).compactMap(\.string))
        }
    }

    func testTheArrowKeys() throws {
        let (c, root) = try load()
        let all: [JSONValue] = c["steps"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for s in all {
            let way: MindMap.Way = try XCTUnwrap(MindMap.Way(rawValue: s["way"]?.string ?? ""))
            let key: MindMap.Arrow = try XCTUnwrap(MindMap.Arrow(rawValue: s["key"]?.string ?? ""))
            XCTAssertEqual(MindMap.step(MindMap.layout(root, way, size: sizes), s["from"]?.string ?? "", key), s["to"]?.string, s.text)
        }
    }

    func testABranchDropped() throws {
        let (c, root) = try load()
        let all: [JSONValue] = c["drops"]?.array ?? []
        XCTAssertFalse(all.isEmpty)
        for d in all {
            let way: MindMap.Way = try XCTUnwrap(MindMap.Way(rawValue: d["way"]?.string ?? ""))
            let at: [Double] = (d["at"]?.array ?? []).compactMap(\.number)
            var skip = Set<String>()
            for id in (d["dragged"]?.array ?? []).compactMap(\.string) { skip.formUnion(MindMap.ids(try XCTUnwrap(MindMap.find(root, id)).node)) }
            let got = MindMap.dropAt(MindMap.layout(root, way, size: sizes), x: at[0], y: at[1], skip: skip)
            XCTAssertEqual(got?.parent, d["to"]?["parent"]?.string, d.text)
            XCTAssertEqual(got?.before, d["to"]?["before"]?.string, d.text)
            XCTAssertEqual(got.map { [$0.x, $0.y, $0.w, $0.h] }, d["to"]?["bar"]?.array?.compactMap(\.number), d.text)
        }
    }

    func testLists() throws {
        let c: JSONValue = try cases()
        for l in c["lists"]?.array ?? [] {
            let got: [MapNode] = MindMap.parseList(l["text"]?.string ?? "", fresh: fresh)
            XCTAssertEqual(JSONValue.array(got.map(tree)), l["tree"])
        }
        let one: MapNode = try XCTUnwrap(MindMap.mapFrom("- a\n  - b\n    - c\n  - d", fresh: fresh))
        XCTAssertEqual(MindMap.asList(one), "- a\n  - b\n    - c\n  - d")
        XCTAssertEqual(MindMap.mapFrom("- a\n- b", fresh: fresh).map(tree), .array([.string("Mind map"), .array([.string("a"), .string("b")])]))
        XCTAssertNil(MindMap.mapFrom(" \n", fresh: fresh))
    }

    func testColours() throws {
        let c: JSONValue = try cases()
        for x in c["colors"]?.array ?? [] {
            let got: [String: String] = MindMap.colors(try XCTUnwrap(MapNode(x["root"])))
            var want: [String: String] = [:]
            for (k, v) in x["colors"]?.object ?? [] { want[k] = v.string }
            XCTAssertEqual(got, want, x["name"]?.string ?? "")
        }
        // a branch moved in front leaves the others their colour, written down
        let root = MapNode(id: "r", text: "r", kids: ["a", "b", "c"].map { MapNode(id: $0, text: $0) })
        let after = MindMap.settled(root, try XCTUnwrap(MindMap.move(root, "c", under: "r", before: "a")))
        XCTAssertEqual(MindMap.colors(after), MindMap.colors(root))
        XCTAssertEqual(MindMap.settled(root, MindMap.insert(root, MapNode(id: "d", text: "d"), under: "r", before: nil)).kids.map(\.color), [nil, nil, nil, nil])
    }

    func testEditsKeepWhatTheyDontKnow() throws {
        let r: MapNode = try node(#"{"id":"r","text":"r","later":1,"kids":[{"odd":true},{"id":"a","text":"a","mood":"x","fold":true,"kids":[{"id":"a1","text":"a1"}]},{"id":"b","card":"c9"}]}"#)
        let changed: MapNode = MindMap.patch(r, "a", "text", .string("new"))
        XCTAssertEqual(changed.json.text, r.json.text.replacingOccurrences(of: #""text":"a","mood""#, with: #""text":"new","mood""#))
        // the last branch gone: no empty list and no fold left
        XCTAssertEqual(MindMap.find(MindMap.remove(r, "a1"), "a")?.node.json.text, #"{"id":"a","text":"a","mood":"x"}"#)
        // into a folded node: it opens
        XCTAssertEqual(MindMap.find(try XCTUnwrap(MindMap.move(r, "b", under: "a", before: "a1")), "a")?.node.json.text,
                       #"{"id":"a","text":"a","mood":"x","kids":[{"id":"b","card":"c9"},{"id":"a1","text":"a1"}]}"#)
        XCTAssertNil(MindMap.move(r, "a", under: "a1", before: nil), "not inside itself")
        XCTAssertNil(MindMap.move(r, "a", under: "r", before: "b"), "already there")
        XCTAssertEqual(MindMap.outdent(r, "a1")?.kids.map(\.id), ["a", "a1", "b"])
        XCTAssertNil(MindMap.outdent(r, "a"))
        XCTAssertEqual(MindMap.shift(r, "b", by: -1)?.kids.map(\.id), ["b", "a"])
        XCTAssertNil(MindMap.shift(r, "b", by: 1))
        XCTAssertEqual(MindMap.remove(r, "r"), r)
        XCTAssertEqual(MindMap.ids(MindMap.renamed(r, taken: ["a", "r"], fresh: fresh)), ["f1", "f2", "a1", "b"])
    }

    func testBoxIsWrittenWithEveryChange() throws {
        let (_, root) = try load()
        var it: BoardItem = MindMap.item(id: "m", root: root, x: 100.4, y: 50, size: sizes)
        XCTAssertFalse(it.isForeign)
        XCTAssertEqual(it.json["box"]?.text, "[0,-110,588,238]")
        XCTAssertEqual(MindMap.bounds(it).y, -60)
        it = it.with("later", .bool(true))
        let down: BoardItem = MindMap.saved(it, root: root, way: .down, size: sizes)
        XCTAssertEqual(down.json["box"]?.text, "[-123,0,406,296]")
        XCTAssertEqual(down.string("way"), "down")
        XCTAssertEqual(down.json["later"]?.bool, true)
        let less: BoardItem = MindMap.saved(it, root: MindMap.remove(root, "a"), size: sizes)
        XCTAssertNotEqual(less.json["box"], it.json["box"])
        XCTAssertEqual(MindMap.colors(try XCTUnwrap(MindMap.root(less)))["b"], "green")
        XCTAssertGreaterThan(MindMap.bounds(it.with("box", nil)).w, 200)
        XCTAssertEqual(try BoardFiles.parseTile(BoardFiles.tileJSON(strokes: [], items: [it])).items, [it])
    }

    func testANodesWords() {
        func p(_ k: MindMap.Piece.Kind, _ t: String) -> MindMap.Piece { MindMap.Piece(kind: k, text: t) }
        XCTAssertEqual(MindMap.pieces("a **b** *c* ==d== $x^2$"),
                       [p(.plain, "a "), p(.bold, "b"), p(.plain, " "), p(.slanted, "c"), p(.plain, " "), p(.marked, "d"), p(.plain, " "), p(.maths, "x^2")])
        XCTAssertEqual(MindMap.pieces("$5 and $6"), [p(.plain, "$5 and $6")])
        XCTAssertEqual(MindMap.plain("**Red** ox"), "Red ox")
        XCTAssertEqual(MindMap.chemistry("H2O and $H2O$, CO2"), "H₂O and $H2O$, CO₂")
    }
}
