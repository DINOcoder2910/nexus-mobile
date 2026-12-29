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
        XCTAssertEqual(BrainLinks.layout(odd).pos.count, 2)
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

    /// Two subjects, a topic called what one of them is, clusters whose keys put them on top of each other, and two things in the tray.
    static let crowdText = #"""
{"types":["part of","about"],"count":{"hubs":11,"things":17,"links":38,"alone":2},"edges":[[10,0,0],[2,0,1],[5,2,1],[3,5,1],[4,3,1],[7,8,1],[1,7,1],[6,1,1],[9,8,1],[13,3,1],[14,10,0],[14,0,1],[15,2,0],[15,3,1],[16,3,0],[16,5,1],[17,3,0],[17,1,1],[18,1,0],[18,0,1],[19,5,0],[19,3,1],[20,10,0],[20,5,1],[21,2,0],[21,1,1],[22,3,0],[22,0,1],[23,3,0],[23,3,1],[24,1,0],[24,5,1],[25,5,0],[25,1,1],[26,10,0],[26,0,1],[27,2,0],[27,3,1]],"nodes":[
{"k":"ws:bio","kind":"subject","t":"Biology","s":"Biology","hub":true,"d":5,"h":-1,"open":{"kind":"x"}},
{"k":"ws:art","kind":"subject","t":"Art","s":"Art","hub":true,"d":3,"h":-1,"open":{"kind":"x"}},
{"k":"topic:Biology","kind":"topic","t":"biology","s":null,"hub":true,"d":3,"h":-1,"open":{"kind":"x"}},
{"k":"topic:Rowing","kind":"topic","t":"Rowing","s":null,"hub":true,"d":4,"h":-1,"open":{"kind":"x"}},
{"k":"topic:Chess","kind":"topic","t":"Chess","s":null,"hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"person:Nell","kind":"person","t":"Nell","s":null,"hub":true,"d":3,"h":-1,"open":{"kind":"x"}},
{"k":"person:Otto","kind":"person","t":"Otto","s":null,"hub":true,"d":1,"h":-1,"open":{"kind":"x"}},
{"k":"college:Elm","kind":"college","t":"Elm College","s":null,"hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"project:kite","kind":"project","t":"Kite","s":null,"hub":true,"d":2,"h":-1,"open":{"kind":"x"}},
{"k":"place:desk","kind":"place","t":"Desk","s":null,"hub":true,"d":1,"h":-1,"open":{"kind":"x"}},
{"k":"unit:bio/1","kind":"unit","t":"Cells","s":"Biology","hub":true,"d":2,"h":0,"open":{"kind":"x"}},
{"k":"note:9","kind":"note","t":"Nothing yet","s":null,"hub":false,"d":0,"h":-1,"open":{"kind":"x"}},
{"k":"note:10","kind":"note","t":"Nor this","s":null,"hub":false,"d":0,"h":-1,"open":{"kind":"x"}},
{"k":"stray","kind":"note","t":"Stray","s":null,"hub":false,"d":1,"h":-1,"open":{"kind":"x"}},
{"k":"note:k0","kind":"note","t":"Kept 0","s":"Biology","hub":false,"d":2,"h":10,"open":{"kind":"x"}},
{"k":"note:k1","kind":"note","t":"Kept 1","s":null,"hub":false,"d":2,"h":2,"open":{"kind":"x"}},
{"k":"note:k2","kind":"note","t":"Kept 2","s":null,"hub":false,"d":2,"h":3,"open":{"kind":"x"}},
{"k":"note:k3","kind":"note","t":"Kept 3","s":null,"hub":false,"d":2,"h":3,"open":{"kind":"x"}},
{"k":"note:k4","kind":"note","t":"Kept 4","s":null,"hub":false,"d":2,"h":1,"open":{"kind":"x"}},
{"k":"note:k5","kind":"note","t":"Kept 5","s":null,"hub":false,"d":2,"h":5,"open":{"kind":"x"}},
{"k":"note:k6","kind":"note","t":"Kept 6","s":"Biology","hub":false,"d":2,"h":10,"open":{"kind":"x"}},
{"k":"note:k7","kind":"note","t":"Kept 7","s":null,"hub":false,"d":2,"h":2,"open":{"kind":"x"}},
{"k":"note:k8","kind":"note","t":"Kept 8","s":null,"hub":false,"d":2,"h":3,"open":{"kind":"x"}},
{"k":"note:k9","kind":"note","t":"Kept 9","s":null,"hub":false,"d":2,"h":3,"open":{"kind":"x"}},
{"k":"note:k10","kind":"note","t":"Kept 10","s":null,"hub":false,"d":2,"h":1,"open":{"kind":"x"}},
{"k":"note:k11","kind":"note","t":"Kept 11","s":null,"hub":false,"d":2,"h":5,"open":{"kind":"x"}},
{"k":"note:k12","kind":"note","t":"Kept 12","s":"Biology","hub":false,"d":2,"h":10,"open":{"kind":"x"}},
{"k":"note:k13","kind":"note","t":"Kept 13","s":null,"hub":false,"d":2,"h":2,"open":{"kind":"x"}}]}
"""#

    private func check(_ got: BrainLinks.Placement, _ want: [(Double, Double, Double, String)], _ tray: [Double]) {
        XCTAssertEqual(got.pos.count, want.count)
        for (i, (p, w)) in zip(got.pos, want).enumerated() {
            XCTAssertEqual(p.x, w.0, accuracy: 0.001, "x of \(i)")
            XCTAssertEqual(p.y, w.1, accuracy: 0.001, "y of \(i)")
            XCTAssertEqual(p.r, w.2, accuracy: 0.001, "r of \(i)")
            XCTAssertEqual(p.hue, w.3, "hue of \(i)")
        }
        guard let t = got.tray else { return XCTFail("no tray") }
        for (a, b) in zip([t.x, t.y, t.w, t.h, Double(t.n)], tray) { XCTAssertEqual(a, b, accuracy: 0.001, "the tray") }
    }

    // The numbers in the next two were printed by the laptop's own mapdraw.ts (nexus claude/project-thread-uklyhg, Dec 28 2026) in node.

    func testLayoutIsTheLaptops() throws {
        check(BrainLinks.layout(try graph()), [
            (-19.18985, -222.78837, 3.84853, "ws:Economics HL"),
            (7.10379, 243.01357, 3.60000, "ws:Math AA"),
            (-29.58084, -223.70646, 1.80000, "ws:Economics HL"),
            (-155.88621, -14.38555, 1.80000, "person"),
            (-7.50000, 367.51357, 1.80000, "alone"),
            (-157.71790, -26.97759, 3.84853, "person"),
            (-7.12992, -216.02254, 1.80000, "ws:Economics HL"),
            (-15.75333, -225.72407, 3.84853, "ws:Economics HL"),
            (41.76737, 221.82707, 3.60000, "ws:Math AA"),
            (0.00000, -188.14045, 3.84853, "ws:Economics HL"),
            (0.00000, 188.14045, 3.84853, "ws:Math AA"),
            (7.50000, 367.51357, 1.80000, "alone"),
            (-19.36941, -213.83803, 1.80000, "ws:Economics HL"),
        ], [-22, 353.01357, 44, 29, 2])
    }

    func testACrowdJoinedInATallPane() throws {
        let read = try XCTUnwrap(BrainLinks.Graph.read(parse(Self.crowdText)))
        let (g, stands) = BrainLinks.joined(read)
        XCTAssertEqual(stands, ["topic:Biology":"ws:bio"])
        XCTAssertEqual(g.nodes.map(\.d), [8, 3, 4, 2, 3, 1, 2, 2, 1, 2, 0, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2])
        XCTAssertEqual(g.nodes.map(\.h), [-1, -1, -1, -1, -1, -1, -1, -1, -1, 0, -1, -1, -1, 9, 0, 2, 2, 1, 4, 9, 0, 2, 2, 1, 4, 9, 0])
        XCTAssertEqual(g.edges.count, 37)
        let root = BrainLinks.rootsOf(g)
        XCTAssertEqual(root, [0, 1, 2, 3, 4, 5, 6, 7, 8, 0, -1, -1, -1, 0, 0, 2, 2, 1, 4, 0, 0, 2, 2, 1, 4, 0, 0])
        XCTAssertEqual(BrainLinks.between(g, root).map { [$0.a, $0.b, $0.n] }, [[0, 4, 2], [2, 4, 3], [2, 3, 1], [6, 7, 1], [1, 6, 1], [1, 5, 1], [7, 8, 1], [0, 2, 3], [1, 2, 1], [0, 1, 2], [1, 4, 2]])
        let p = BrainLinks.layout(g, pane: true)
        check(p, [
            (-2.25329, 184.09106, 4.69706, "ws:Biology"),
            (1.79877, -186.86615, 4.03923, "ws:Art"),
            (134.11424, -68.77246, 4.20000, "topic"),
            (104.78648, 13.49016, 3.84853, "topic"),
            (-75.86028, -0.92099, 4.03923, "person"),
            (-151.94769, -38.21706, 3.60000, "person"),
            (-113.18832, 73.82648, 3.84853, "college"),
            (29.74813, 47.63991, 3.84853, "project"),
            (-12.42259, -55.74594, 3.60000, "place"),
            (52.40328, 200.35456, 3.84853, "ws:Biology"),
            (-7.50000, 358.70287, 1.80000, "alone"),
            (7.50000, 358.70287, 1.80000, "alone"),
            (-48.47487, 63.22692, 1.80000, "note"),
            (64.06668, 190.87002, 1.80000, "ws:Biology"),
            (-32.72434, 130.64622, 1.80000, "ws:Biology"),
            (123.97260, -52.55857, 1.80000, "topic"),
            (143.50106, -60.48113, 1.80000, "topic"),
            (54.73837, -188.16366, 1.80000, "ws:Art"),
            (-74.69730, -9.17051, 1.80000, "person"),
            (42.45400, 204.02718, 1.80000, "ws:Biology"),
            (7.33542, 234.20287, 1.80000, "ws:Biology"),
            (130.81252, -76.00243, 1.80000, "topic"),
            (120.30073, -65.04104, 1.80000, "topic"),
            (20.93857, -209.75807, 1.80000, "ws:Art"),
            (-62.42453, 6.98392, 1.80000, "person"),
            (38.24985, 208.94118, 1.80000, "ws:Biology"),
            (-34.36517, 146.72169, 1.80000, "ws:Biology"),
        ], [-22, 344.20287, 44, 29, 2])
        let reach: [Double] = [66, 58.38478, 20, 15, 17.07107, 15, 15, 15, 15, 18.66025, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15]
        for (a, b) in zip(p.reach, reach) { XCTAssertEqual(a, b, accuracy: 0.001) }

        // everything linked is in sight, a hub comes with what is around it, and its page lights what is under it
        let cam = BrainLinks.whole(p, g, root, width: 600, height: 700)
        for (i, a) in p.pos.enumerated() where g.nodes[i].d > 0 {
            let at = cam.toScreen(a, width: 600, height: 700)
            XCTAssertTrue((0...600).contains(at.x) && (50...666).contains(at.y), "\(i) is out of sight")
        }
        XCTAssertEqual(BrainLinks.onto(p, 0, width: 600, height: 700).toScreen(p.pos[0], width: 600, height: 700).x, 300, accuracy: 0.001)
        XCTAssertTrue(BrainLinks.family(g, 0).isSuperset(of: g.nodes.indices.filter { root[$0] == 0 }))
        XCTAssertFalse(BrainLinks.family(g, 0).contains(10))
        XCTAssertLessThanOrEqual(BrainLinks.curves(g, root).count, 14)
    }

    /// The same graph, nothing joined: nothing is copied and no key stands for another.
    func testNothingToJoin() throws {
        let g = try graph(), j = BrainLinks.joined(g)
        XCTAssertTrue(j.stands.isEmpty)
        XCTAssertEqual(j.graph, g)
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
        let placed = BrainLinks.layout(try graph()).pos, w = 390.0, h = 600.0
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
