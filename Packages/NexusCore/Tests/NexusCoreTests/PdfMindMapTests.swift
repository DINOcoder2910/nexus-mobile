import XCTest
@testable import NexusCore

/// The mind map's places and changes (the laptop's maptree.ts) and a booklet's order (its printing.rs, whose own examples these are).
final class PdfMindMapTests: XCTestCase {
    private typealias Node = PdfMindMap.Node
    private let measure: PdfMindMap.Measure = { s, size, _ in Double(s.count) * size * 0.5 }

    /// a subject, five branches of three points of two details
    private var map: PdfMindMap {
        var id = 0
        func next() -> Int { id += 1; return id }
        let branches = (1...5).map { b -> Node in
            let points = (1...3).map { p -> Node in
                let details = (1...2).map { Node(id: next(), text: "Detail \(b).\(p).\($0) of some length", page: b) }
                return Node(id: next(), text: "Point \(b).\(p) with a few more words than fit", page: b, kids: details)
            }
            return Node(id: next(), text: "Branch \(b)", page: b, kids: points)
        }
        return PdfMindMap(root: Node(id: 0, text: "Kinetics", kids: branches), at: 1, read: 5, of: 5)
    }

    func testNoPointIsOverAnother() {
        for folded in [Set<Int>(), map.startFolded(measure: measure, w: 390, h: 700)] {
            let l = map.laid(folded: folded, measure: measure)
            for (i, a) in l.spots.enumerated() {
                for b in l.spots[(i + 1)...] {
                    let apart = a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y
                    XCTAssertTrue(apart, "\(a.text) is over \(b.text)")
                }
            }
            XCTAssertEqual(l.lines.count, l.spots.count - 1)
        }
    }

    func testBranchesGoBothSidesEachInItsColour() {
        let l = map.laid(folded: [], measure: measure)
        let branches = l.spots.filter { $0.level == 1 }
        XCTAssertEqual(branches.map(\.colour), [0, 1, 2, 3, 4])
        XCTAssertTrue(branches.contains { $0.side > 0 } && branches.contains { $0.side < 0 })
        XCTAssertEqual(l.spots.first { $0.level == 2 }?.colour, 0)
    }

    func testASmallScreenStartsWithTheBranchesOnly() {
        let phone = map.startFolded(measure: measure, w: 390, h: 700)
        let l = map.laid(folded: phone, measure: measure)
        XCTAssertEqual(l.spots.count, 6)
        XCTAssertEqual(l.spots.first { $0.level == 1 }?.hides, 9)
        XCTAssertEqual(map.startFolded(measure: measure, w: 6000, h: 6000), [])
    }

    func testChangingIt() {
        let first = map.root.kids[0]
        XCTAssertEqual(map.rewording(first.id, "Rate").find(first.id)?.node.text, "Rate")
        XCTAssertNil(map.removing(first.id).find(first.id))
        XCTAssertEqual(map.removing(0), map)
        let (more, id) = map.adding(under: first.id)
        XCTAssertEqual(more.root.kids[0].kids.last, Node(id: id, text: "", page: 1))
        XCTAssertNil(map.find(id))
    }

    func testOutline() {
        let m = PdfMindMap(root: Node(id: 1, text: "Kinetics", kids: [Node(id: 2, text: "Rate", page: 1, kids: [Node(id: 3, text: "Rate law", page: 2)]), Node(id: 4, text: "Mine")]))
        XCTAssertEqual(m.outline(), "# Kinetics\n\n- Rate (p. 1)\n  - Rate law (p. 2)\n- Mine")
    }

    func testReadsTheLaptopsMap() throws {
        let s = #"{"root":{"id":1,"text":"K","page":null,"kids":[{"id":2,"text":"Rate","page":1,"kids":[]}]},"at":1766600000000.0,"read":2,"of":2}"#
        let m = try JSONDecoder().decode(PdfMindMap.self, from: Data(s.utf8))
        XCTAssertEqual(m.root.kids[0].page, 1)
    }

    func testLongWordsAreCutToTheLabel() {
        XCTAssertEqual(PdfMindMap.wrap("one two three", 7) { Double($0.count) }, ["one two", "three"])
        XCTAssertEqual(PdfMindMap.wrap("abcdefghij", 4) { Double($0.count) }, ["abcd", "efgh", "ij"])
        XCTAssertEqual(PdfMindMap.wrap("", 4) { Double($0.count) }, [""])
    }

    // MARK: booklet

    private func sides(_ n: Int, _ right: Bool, _ fold: Int) -> [[Int]] {
        PdfBooklet.sides(n, right: right, fold: fold).map { [($0.left ?? -1) + 1, ($0.right ?? -1) + 1] }
    }

    func testABookletReadsInOrderOnceFolded() {
        XCTAssertEqual(sides(4, false, 0), [[4, 1], [2, 3]])
        XCTAssertEqual(sides(5, false, 0), [[0, 1], [2, 0], [0, 3], [4, 5]])
        XCTAssertEqual(sides(8, false, 0), [[8, 1], [2, 7], [6, 3], [4, 5]])
        XCTAssertEqual(sides(0, false, 0), [])
        XCTAssertEqual(PdfBooklet.sides(8).map(\.sheet), [0, 0, 1, 1])
        XCTAssertEqual(PdfBooklet.sides(8).map(\.back), [false, true, false, true])
    }

    func testABookletBoundOnTheRight() {
        XCTAssertEqual(sides(4, true, 0), [[1, 4], [3, 2]])
        XCTAssertEqual(sides(5, true, 0), [[1, 0], [0, 2], [3, 0], [5, 4]])
    }

    func testAThickBookletGoesIntoSeveralFolds() {
        XCTAssertEqual(sides(13, false, 2), [[8, 1], [2, 7], [6, 3], [4, 5], [0, 9], [10, 0], [0, 11], [12, 13]])
        for n in 1..<40 {
            for fold in 0..<6 {
                let all = PdfBooklet.sides(n, fold: fold).flatMap { [$0.left, $0.right] }.compactMap { $0 }.sorted()
                XCTAssertEqual(all, Array(0..<n))
            }
        }
    }
}
