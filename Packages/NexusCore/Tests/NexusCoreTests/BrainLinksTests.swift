import XCTest
@testable import NexusCore

/// The linked Brain's answers and what the laptop's screens work out from them (nexus desktop/src/brain/Linked.tsx, BrainMap.tsx).
final class BrainLinksTests: XCTestCase {
    func parse(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    /// Two subjects, their units and exams, a person, a loose thing or two, and a name that isn't ASCII.
    static let graphText = #"""
{"types":["part of","for","with","about"],"count":{"hubs":7,"things":6,"links":10,"alone":2},
"edges":[[0,9,0],[7,9,0],[1,10,0],[8,10,0],[2,7,0],[6,0,1],[6,5,2],[6,2,3],[3,5,3],[12,6,3]],
"nodes":[
{"k":"exam:econ-hl/p1","kind":"exam","t":"Paper 1 exam","s":"Economics HL","hub":true,"d":2,"h":9,"open":{"kind":"x"}},
{"k":"exam:math-aa/p1","kind":"exam","t":"Paper 1 Exam","s":"Math AA","hub":true,"d":1,"h":10,"open":{"kind":"x"}},
{"k":"file:a.pdf","kind":"pdf","t":"Macro notes","s":"Economics HL","hub":false,"d":2,"h":7,"open":{"kind":"x"}},
{"k":"file:Résumé 📄 日本.md","kind":"note","t":"Résumé 📄 日本","s":null,"hub":false,"d":1,"h":5,"open":{"kind":"x"}},
{"k":"file:loose.md","kind":"note","t":"Loose page","s":null,"hub":false,"d":0,"h":-1,"open":{"kind":"x"}},
{"k":"person:Zoë","kind":"person","t":"Zoë","s":null,"hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"task:1","kind":"task","t":"Revise macro","s":"Economics HL","hub":false,"d":4,"h":0,"open":{"kind":"x"}},
{"k":"unit:econ-hl/3","kind":"unit","t":"3.3 Macro","s":"Economics HL","hub":true,"d":2,"h":9,"open":{"kind":"x"}},
{"k":"unit:math-aa/1","kind":"unit","t":"Algebra","s":"Math AA","hub":true,"d":1,"h":10,"open":{"kind":"x"}},
{"k":"ws:econ-hl","kind":"subject","t":"Economics HL","s":"Economics HL","hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"ws:Math AA","kind":"subject","t":"Math AA","s":"Math AA","hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"zz:alone.pdf","kind":"pdf","t":"macro","s":null,"hub":false,"d":0,"h":-1,"open":{"kind":"x"}},
{"k":"idea:7","kind":"idea","t":"Macro diagram app","s":null,"hub":false,"d":1,"h":6,"open":{"kind":"x"}}]}
"""#
    func graph() throws -> BrainLinks.Graph { try XCTUnwrap(BrainLinks.Graph.read(parse(Self.graphText))) }

    // MARK: reading

    func testReadsLinksOf() throws {
        let a = try XCTUnwrap(BrainLinks.Answer.read(parse(#"""
        {"node":{"key":"task:1","kind":"task","title":"Revise","open":{"kind":"task","id":"1"},"hub":false,"subject":"Economics HL"},"count":3,
         "groups":[{"type":"for","out":true,"label":"For","total":2,"items":[
          {"key":"exam:1","kind":"exam","title":"Paper 1 exam","open":{"kind":"exam","subject":"econ","code":"p1"},"hub":true,"subject":"Economics HL",
           "by":"decider","why":"It says Paper 1","sure":0.92,"since":"2026-12-01","until":"2026-12-09","from":"task:1","to":"exam:1"},
          {"key":"x","kind":"gone","title":"x"}]}]}
        """#)))
        XCTAssertEqual(a.node?.open, .init(kind: "task", id: "1"))
        XCTAssertEqual([a.count, a.groups.count, a.groups[0].total, a.groups[0].items.count], [3, 1, 2, 2])
        XCTAssertFalse(a.reading)
        let i = a.groups[0].items[0]
        XCTAssertEqual(i.node.open?.code, "p1")
        XCTAssertEqual(i.sure, 0.92)
        XCTAssertEqual([i.since, i.until, i.from, i.to], ["2026-12-01", "2026-12-09", "task:1", "exam:1"])
        XCTAssertNil(a.groups[0].items[1].node.open)

        let soon = try XCTUnwrap(BrainLinks.Answer.read(parse(#"{"reading":true,"node":null,"groups":[],"count":0}"#)))
        XCTAssertTrue(soon.reading && soon.node == nil && soon.groups.isEmpty)
        XCTAssertNil(BrainLinks.Answer.read(.null))
    }

    func testReadsLinkMap() throws {
        let m = try XCTUnwrap(BrainLinks.RingMap.read(parse(#"""
        {"center":{"key":"a","kind":"person","title":"A","hub":true},"nodes":[{"key":"b","title":"B"},{"key":"c","title":"C"},{"key":"d","title":"D"}],
         "edges":[{"from":"b","to":"a","type":"with"},{"from":"c","to":"a","type":"about"},{"from":"d","to":"b","type":"with"},{"to":"b"}]}
        """#)))
        XCTAssertEqual(m.center?.title, "A")
        XCTAssertTrue(m.worthDrawing)
        XCTAssertEqual(m.types, ["with", "about"])
        XCTAssertEqual(m.edges.map(m.atCenter), [true, true, false])
        XCTAssertEqual(BrainLinks.RingMap.read(try parse(#"{"reading":true}"#))?.worthDrawing, false)
    }

    func testReadsLinkGraph() throws {
        let g = try graph()
        XCTAssertEqual([g.nodes.count, g.edges.count, g.count.hubs, g.count.alone], [13, 10, 7, 2])
        XCTAssertEqual(g.index(of: "person:Zoë"), 5)
        XCTAssertEqual(g.near(6), [0, 5, 2, 12])
        XCTAssertEqual(g.near(4), [])
        XCTAssertEqual(g.ranked.first, 6)
        // links to nothing are dropped, and a node that can't be read keeps its number
        let odd = try XCTUnwrap(BrainLinks.Graph.read(parse(#"{"types":["for"],"nodes":[{},{"k":"b","h":9,"d":1}],"edges":[[0,1,0],[0,7,0],[1,0,4],[1]]}"#)))
        XCTAssertEqual(odd.edges, [.init(0, 1, 0)])
        XCTAssertEqual(odd.nodes[1].t, "b")
        XCTAssertEqual(BrainLinks.layout(odd).count, 2)
    }

    // MARK: words

    func testMadeBy() {
        func by(_ who: String, why: String? = nil, until: String? = nil) -> String {
            BrainLinks.madeBy(.init(node: .init(key: "k", kind: "task", title: "T"), by: who, why: why, until: until))
        }
        XCTAssertEqual(by("decider", why: "It names the exam"), "It names the exam. Linked by the decision model.")
        XCTAssertEqual(by("haiku", why: "Same topic", until: "2026-12-09"), "Until 2026-12-09. Same topic. Linked by Claude (Haiku).")
        XCTAssertEqual(by("claude"), "Claude filed it here.")
        XCTAssertEqual(by("data", why: "not said", until: "2026-12-09"), "Until 2026-12-09. From where it is in your data.")
    }

    // MARK: hubs

    func testHubGroups() throws {
        let groups = BrainLinks.hubGroups(try graph())
        XCTAssertEqual(groups.map(\.head), ["Subjects", "Exams", "People"]) // units aren't listed
        XCTAssertEqual(groups[0].rows.map(\.title), ["Economics HL", "Math AA"])
        XCTAssertEqual(groups[1].rows.map(\.title), ["Economics HL", "Math AA"])
        XCTAssertEqual(groups[1].rows.map(\.sub), ["Paper 1", "Paper 1"])
        XCTAssertEqual(groups[1].rows.map(\.count), [2, 1])
        XCTAssertEqual(groups[1].rows[0].node.title, "Paper 1 exam")
        XCTAssertNil(groups[2].rows[0].sub)
    }

    func testALongHubGroupFolds() {
        func many(_ kind: String) -> [BrainLinks.GNode] { (0..<9).map { .init(k: "\(kind)\($0)", kind: kind, t: ($0 % 2 == 0 ? "b" : "A") + "\($0)", hub: true, d: $0) } }
        let g = BrainLinks.hubGroups(.init(types: [], nodes: many("topic") + many("subject"), edges: []))
        XCTAssertEqual(g[1].rows.map(\.title), ["A1", "A3", "A5", "A7", "b0", "b2", "b4", "b6", "b8"])
        XCTAssertEqual([g[1].shown(all: false).count, g[1].shown(all: true).count, g[0].shown(all: false).count], [8, 9, 9])
        XCTAssertEqual(g[1].number, 9)
    }

    // MARK: the small map

    func testRing() {
        let nodes = ["a", "b", "c", "d"].map { BrainLinks.Node(key: $0, kind: "task", title: $0) }
        let r = BrainLinks.ring(nodes, width: 680, height: 320)
        XCTAssertEqual(r.map(\.key), ["a", "b", "c", "d"])
        XCTAssertEqual(r.map(\.side), [0, 1, 0, -1])
        XCTAssertTrue(r[0].above && !r[2].above)
        XCTAssertEqual(r[0].x, 340 + sin(0.01) * 190, accuracy: 0.001)
        XCTAssertEqual(r[0].y, 160 - cos(0.01) * 120, accuracy: 0.001)
        XCTAssertEqual(r[1].x, 340 + cos(0.01) * 190, accuracy: 0.001)
        XCTAssertEqual(BrainLinks.ring(nodes, width: 340, height: 160)[1].x, r[1].x / 2, accuracy: 0.001)
        XCTAssertEqual(BrainLinks.ring([], width: 10, height: 10), [])
    }

    // MARK: the whole map

    func testLayoutIsTheLaptops() throws {
        // printed by the laptop's own layout() (BrainMap.tsx at nexus 663ac0b8) for the graph above
        let want: [(Double, Double, Double, String)] = [
            (-19.18985, -237.44792, 3.84853, "ws:Economics HL"),
            (7.10379, 257.67311, 3.60000, "ws:Math AA"),
            (-29.58084, -238.36600, 1.80000, "ws:Economics HL"),
            (-186.94355, 59.30921, 1.80000, "person"),
            (-260.00000, 430.45430, 1.80000, "alone"),
            (-188.77523, 46.71716, 3.84853, "person"),
            (-7.12992, -230.68208, 1.80000, "ws:Economics HL"),
            (-15.75333, -240.38361, 3.84853, "ws:Economics HL"),
            (41.76737, 236.48661, 3.60000, "ws:Math AA"),
            (0.00000, -202.80000, 3.84853, "ws:Economics HL"),
            (0.00000, 202.80000, 3.84853, "ws:Math AA"),
            (260.00000, 416.23550, 1.80000, "alone"),
            (-19.36941, -228.49758, 1.80000, "ws:Economics HL"),
        ]
        let got = BrainLinks.layout(try graph())
        XCTAssertEqual(got.count, want.count)
        for (i, (p, w)) in zip(got, want).enumerated() {
            XCTAssertEqual(p.x, w.0, accuracy: 0.001, "x of \(i)")
            XCTAssertEqual(p.y, w.1, accuracy: 0.001, "y of \(i)")
            XCTAssertEqual(p.r, w.2, accuracy: 0.001, "r of \(i)")
            XCTAssertEqual(p.hue, w.3, "hue of \(i)")
        }
    }

    func testFind() throws {
        let g = try graph()
        // the one called just that, then the hub, then the most linked
        XCTAssertEqual(BrainLinks.find(g, " Macro "), [11, 7, 6, 2, 12])
        XCTAssertEqual(BrainLinks.find(g, "ZOË"), [5])
        XCTAssertEqual(BrainLinks.find(g, "  "), [])
        XCTAssertEqual(BrainLinks.find(g, "a").count, 6)
    }

    func testCard() throws {
        let g = try graph()
        let c = try XCTUnwrap(BrainLinks.card(g, 6))
        XCTAssertEqual([c.kind, c.subject, c.title, c.links], ["Task", "Economics HL", "Revise macro", "4 links: 2 about, 1 for, 1 with"])
        XCTAssertEqual(c.with.map(\.index), [0, 5, 2, 12])
        XCTAssertEqual(c.more, 0)
        XCTAssertNil(BrainLinks.card(g, 9)?.subject)
        XCTAssertEqual(BrainLinks.card(g, 4)?.links, "Nothing links to it yet")
        XCTAssertNil(BrainLinks.card(g, 13))
    }

    func testFitAndHitTest() throws {
        let placed = BrainLinks.layout(try graph()), w = 390.0, h = 600.0
        let cam = BrainLinks.fit(placed, width: w, height: h)
        for p in placed {
            let at = cam.toScreen(p, width: w, height: h)
            XCTAssertTrue((0...w).contains(at.x) && (0...h).contains(at.y))
        }
        func hit(_ dots: [BrainLinks.Placed], _ x: Double, _ y: Double) -> Int? { BrainLinks.hitTest(dots, x: x, y: y, camera: .init(), width: 200, height: 200) }
        let dots: [BrainLinks.Placed] = [.init(x: 0, y: 0, r: 5, hue: "topic", hub: true), .init(x: 6, y: 0, r: 1.8, hue: "topic"), .init(x: 18, y: 0, r: 1.8, hue: "topic")]
        XCTAssertEqual(hit(dots, 105, 100), 0) // a dot is nearer, the hub wins
        XCTAssertEqual(hit(dots, 118, 100), 2) // right on a dot away from the hub
        XCTAssertEqual(hit(dots, 100, 121), 0) // a finger beside it still means it
        XCTAssertNil(hit(dots, 100, 130))
        XCTAssertNil(hit([], 0, 0))
    }

    func testZoomKeepsWhatIsUnderTheFingers() {
        let p = BrainLinks.Placed(x: 30, y: -20, r: 2, hue: "topic"), cam = BrainLinks.Camera(s: 2, x: 5, y: 7)
        let a = cam.toScreen(p, width: 400, height: 300)
        let near = cam.zoomed(by: 3, atX: a.x, atY: a.y, width: 400, height: 300), b = near.toScreen(p, width: 400, height: 300)
        XCTAssertEqual(near.s, 6)
        XCTAssertEqual(a.x, b.x, accuracy: 0.001)
        XCTAssertEqual(a.y, b.y, accuracy: 0.001)
        XCTAssertEqual(cam.zoomed(by: 100, atX: 0, atY: 0, width: 400, height: 300).s, 14)
        XCTAssertEqual(cam.moved(dx: 10, dy: 0).toScreen(p, width: 400, height: 300).x, a.x + 10, accuracy: 0.001)
        XCTAssertEqual(BrainLinks.Camera.on(p).toScreen(p, width: 400, height: 300).x, 200)
    }

    // MARK: the tidy-up

    func testTidy() throws {
        let l = try XCTUnwrap(BrainLinks.Lint.read(parse(#"""
        {"day":"2026-12-20","links":8085,"things":4347,"hubs":120,"gone":[],
         "orphans":[{"key":"file:1","kind":"pdf","title":"One"},{"key":"file:2","kind":"pdf","title":"Two"}],
         "duplicates":[{"a":{"key":"person:Sam","kind":"person","title":"Sam"},"b":{"key":"person:Sam P","kind":"person","title":"Sam P"}},{"a":{"key":"x"}}],
         "loose":[{"subject":{"key":"ws:a","title":"A"},"count":2},{"subject":{"key":"ws:b","title":"B"},"count":1000},{"subject":{"key":"ws:c","title":"C"},"count":2},{"subject":{"key":"ws:d","title":"D"},"count":1}]}
        """#)))
        let t = BrainLinks.tidy(l)
        XCTAssertEqual(t.summary, "4,347 things · 8,085 links")
        XCTAssertEqual(t.count, 3)
        XCTAssertEqual(t.lines, [
            .loose("1,005 files not tied to a unit yet", detail: "B 1000 · A 2 · C 2"),
            .twice(l.duplicates[0].a, l.duplicates[0].b),
            .orphans("2 files linked to nothing", detail: "One · Two"),
        ])
        XCTAssertEqual(BrainLinks.tidy(.init(things: 1_234_567)), .init(summary: "1,234,567 things · 0 links", count: 0, lines: []))
        XCTAssertNil(BrainLinks.Lint.read(.null))
    }
}
