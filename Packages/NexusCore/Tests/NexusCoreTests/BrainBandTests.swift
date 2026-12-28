import XCTest
@testable import NexusCore

/// The Brain's band (BrainBand): the same clusters and places as the laptop's mapdraw.ts, whose own answers for this small graph
/// are the numbers here.
final class BrainBandTests: XCTestCase {
    private let answer = """
    {"nodes":[{"k":"ws:chem","kind":"subject","t":"Chemistry HL","s":"Chemistry HL","hub":true,"d":3,"h":-1},
    {"k":"ws:chem/u1","kind":"unit","t":"Unit 1","s":"Chemistry HL","hub":true,"d":2,"h":0},
    {"k":"file:brain/a.md","kind":"kept","t":"A","s":null,"hub":false,"d":2,"h":1},
    {"k":"file:brain/b.md","kind":"kept","t":"B","s":null,"hub":false,"d":1,"h":4},
    {"k":"person:rao","kind":"person","t":"Ms Rao","s":null,"hub":true,"d":2,"h":-1},
    {"k":"topic:chemistry hl","kind":"topic","t":"chemistry hl","s":null,"hub":true,"d":1,"h":-1},
    {"k":"topic:sleep","kind":"topic","t":"Sleep (habits)","s":null,"hub":true,"d":1,"h":-1},
    {"k":"file:brain/c.md","kind":"kept","t":"C","s":null,"hub":false,"d":0,"h":-1}],
    "edges":[[1,0,0],[2,1,0],[3,4,0],[2,4,0],[2,5,0],[3,6,0]]}
    """
    private func item(_ id: String, _ added: String, _ topic: String) -> Brain.Item {
        Brain.parseItem(path: "brain/\(id).md", text: "---\nid: \(id)\ntitle: \(id)\nadded: \"\(added)\"\ntopics: [\(topic)]\n---\n\nWords.\n")
    }
    private func small() throws -> [BrainBand.Cluster] {
        let items = [item("a", "2026-12-20T09:00", "Ms Rao"), item("b", "2026-11-01T09:00", "Sleep (habits)"), item("c", "2026-12-12T10:00", "chemistry hl")]
        return BrainBand.clusters(BrainBand.Graph(try JSONValue.parse(answer)), items: items, since: "2026-12-10")
    }

    func testClustersAsTheLaptopGroupsThem() throws {
        let c = try small()
        // the topic called what the subject is called is the subject's cluster
        XCTAssertEqual(c.map(\.key), ["ws:chem", "person:rao", "topic:sleep"])
        XCTAssertEqual(c.map(\.count), [2, 2, 1])
        XCTAssertEqual(c.map(\.items), [["a", "c"], ["a", "b"], ["b"]])
        XCTAssertEqual(c[0].hue, .subject("Chemistry HL"))
        XCTAssertEqual(c[1].hue, .kind("person"))
        XCTAssertEqual(c[2].short, "Sleep")
        XCTAssertEqual(c[0].points[0].x, 0.5581505342527286, accuracy: 1e-9)
        XCTAssertEqual(c[0].points[0].y, 0.7852199439513691, accuracy: 1e-9)
        XCTAssertTrue(c[1].points[1].fresh)
        XCTAssertFalse(c[1].points[0].fresh)
    }

    func testPlacesAsTheLaptopPutsThem() throws {
        let at = BrainBand.pack(try small(), w: 900, h: 270) { Double($0.count) * 7 + 18 }
        XCTAssertEqual(at.map(\.cluster.key), ["topic:sleep", "ws:chem", "person:rao"])
        for (p, want) in zip(at, [(341.0, 150.891674461811), (534.5, 56.5), (534.5, 191.5)]) {
            XCTAssertEqual(p.x, want.0, accuracy: 1e-9)
            XCTAssertEqual(p.y, want.1, accuracy: 1e-9)
        }
    }

    /// No dot nor name over another, all inside the band, on an iPad, an iPhone and in large text.
    func testNothingTouches() {
        var list: [BrainBand.Cluster] = []
        for i in 0..<30 {
            list.append(BrainBand.Cluster(key: "topic:\(i)", title: "Topic number \(i)", kind: "topic", hue: .kind("topic"), count: 1 + (i * 37) % 90, items: [], points: [], near: [:]))
        }
        for (w, h, name, top) in [(1000.0, 250.0, 22.0, 72.0), (810.0, 160.0, 22.0, 42.0), (343.0, 156.0, 22.0, 72.0), (343.0, 120.0, 22.0, 28.0), (343.0, 210.0, 40.0, 72.0)] {
            let at = BrainBand.pack(list, w: w, h: h, name: name, top: top) { Double($0.count) * 7 }
            XCTAssertGreaterThan(at.count, h < 130 ? 1 : 2)
            // the room each takes: its dots and the name under them
            let boxes: [CGRect] = at.map { p in
                let half = max(p.r, p.width / 2)
                return CGRect(x: p.x - half, y: p.y - p.r, width: 2 * half, height: 2 * p.r + name)
            }
            for (i, a) in boxes.enumerated() {
                XCTAssertTrue(a.minX >= -0.01 && a.maxX <= w + 0.01 && a.minY >= -0.01 && a.maxY <= h + 0.01, "\(at[i].cluster.title) leaves the band: \(a)")
                for b in boxes[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 0.01, dy: 0.01).intersects(b), "\(a) over \(b)") }
            }
        }
    }

    /// The band a third lower (Dec 27 2026) holds as many as it did: its discs are smaller, not fewer.
    func testALowerBandHoldsAsMany() {
        let list: [BrainBand.Cluster] = (0..<13).map { i in
            BrainBand.Cluster(key: "topic:\(i)", title: "Common App", kind: "topic", hue: .kind("topic"), count: i == 0 ? 40 : 1 + i % 7, items: [], points: [], near: [:])
        }
        func held(_ w: Double, _ h: Double, _ top: Double) -> Int { BrainBand.pack(list, w: w, h: h, top: top) { Double($0.count) * 7 }.count }
        XCTAssertGreaterThanOrEqual(held(810, 160, 42), held(810, 218, 72))
        XCTAssertGreaterThanOrEqual(held(343, 120, 28), held(343, 142, 72))
    }

    func testKeptByDayInOnePass() {
        let g = Brain.byDay([item("a", "2026-12-20T09:00", ""), item("b", "2026-12-20T08:00", ""), item("c", "2026-12-12T10:00", "")])
        XCTAssertEqual(g.map(\.day), ["2026-12-20", "2026-12-12"])
        XCTAssertEqual(g[0].items.map(\.id), ["a", "b"])
    }
}
