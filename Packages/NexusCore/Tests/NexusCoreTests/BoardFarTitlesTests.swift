import XCTest
@testable import NexusCore

/// The titles of a board zoomed out, by the cases of the laptop's dev/unit-boardfar.mjs; lining up by a side, and the grid.
final class BoardFarTitlesTests: XCTestCase {
    typealias F = BoardFarTitles
    private let wide: (String) -> Double = { Double($0.count) * 0.5 }
    private func t(_ id: String, _ b: [Double], _ text: String = "A title", head: Bool = true, at: [Double]? = nil, over: Bool = false) -> F.Named {
        F.Named(id: id, text: text, box: box(b), at: at.map(box), head: head, over: over)
    }
    private func box(_ b: [Double]) -> F.Box { F.Box(b[0], b[1], b[2], b[3]) }
    private func place(_ l: [F.Named], _ z: Double = 0.25, _ taken: [[Double]] = []) -> [F.Placed] { F.place(l, z: z, taken: taken.map(box), wide: wide) }

    func testWhichShow() {
        XCTAssertEqual(place([t("small", [10, 0, 410, 200]), t("big", [0, 10, 900, 800])]).map(\.id), ["big"])
        XCTAssertEqual(place([t("a", [0, 0, 400, 200]), t("b", [420, 0, 820, 200])]).map(\.id), ["a", "b"])
        XCTAssertEqual(place([t("a", [0, 0, 150, 200])]), [])
        let words = [t("low", [0, 0, 400, 60], "some words", head: false), t("tall", [500, 0, 900, 400], "some words", head: false)]
        XCTAssertEqual(place(words).map(\.id), ["tall"])
    }

    func testWhere() {
        let map = t("map", [0, 400, 1200, 800], "Factors that change a rate", over: true)
        XCTAssertEqual(place([map]).map { $0.y + $0.h }, [98])
        XCTAssertEqual(place([t("map", [0, 400, 1200, 800], "Factors", over: true)], 0.25, [[0, 80, 100, 99]]), [])
        XCTAssertEqual(place([t("a", [0, 0, 800, 400], "Short")], 0.25, [[120, 0, 220, 20]]).first?.y, 21)
        XCTAssertEqual(place([t("a", [0, 0, 480, 400])], 0.25, [[0, -4, 100, 21]]).first?.y, 22)
        let root = place([t("map", [0, 0, 1200, 800], "Root", at: [400, 300, 1200, 800])]).first
        XCTAssertEqual([root?.x, root?.y], [100, 75])
    }

    func testLongOnes() throws {
        let long = "A long title that would never fit on one line of this"
        let p = try XCTUnwrap(place([t("a", [0, 0, 480, 400], long)]).first)
        XCTAssertLessThanOrEqual(p.w, 120)
        XCTAssertEqual(p.text + " " + p.rest, long)
        XCTAssertFalse(p.rest.isEmpty)
        XCTAssertEqual(place([t("a", [0, 0, 480, 50], long), t("b", [0, 100, 480, 170], "B")]).map(\.rest), ["", ""])
        XCTAssertEqual(F.cut("Rates of reaction", font: 10, room: 60) { Double($0.count) }, "Rates…")
        XCTAssertEqual(F.cut("Rates", font: 10, room: 60) { Double($0.count) }, "Rates")
    }

    func testNoTwoOfManyCoverEachOther() {
        let long = "A long title that would never fit on one line of this"
        let many: [F.Named] = (0..<300).map { i in
            let x = Double((i * 137) % 5000), y = Double((i * 71) % 3000)
            return t("t\(i)", [x, y, x + 200 + Double(i % 7) * 60, y + 60 + Double(i % 5) * 50], String(long.prefix(8 + i % 40)))
        }
        for z in [0.15, 0.25, 0.4] {
            let l: [F.Placed] = place(many, z)
            XCTAssertGreaterThan(l.count, 10)
            for (i, a) in l.enumerated() {
                for b in l[(i + 1)...] {
                    XCTAssertFalse(a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y, "\(a.id) and \(b.id) at \(z)")
                }
            }
        }
    }

    func testWhatABlockIsCalled() {
        XCTAssertEqual(BoardContents.called("\n## Rates of **reaction**\nwords")?.text, "Rates of reaction")
        XCTAssertEqual(BoardContents.called("## Rates")?.head, true)
        XCTAssertEqual(BoardContents.called("**Rates**")?.head, true)
        XCTAssertEqual(BoardContents.called("The rate goes up as it gets hotter")?.head, false)
        XCTAssertEqual(BoardContents.blockTitle("The rate goes up as it gets hotter"), "The rate goes up as it gets…")
        XCTAssertNil(BoardContents.called(" \n"))
    }

    func testSizedByASide() {
        let o = BoardCards.Box(x: 100, y: 0, w: 300, h: 100), b = BoardCards.Box(x: 97, y: 200, w: 299, h: 100)
        // (its left edge is nearer to the other's, but only the right one is in the hand)
        let s = BoardCards.snap(b, to: [o], reach: 6, can: [.right, .bottom])
        XCTAssertEqual([s.dx, s.dy], [4, 0])
        XCTAssertEqual(s.guides, [.init(vertical: true, at: 400, from: 0, to: 300)])
    }

    func testTheGrid() {
        let b = BoardCards.Box(x: 50, y: 35, w: 100, h: 60)
        let free = BoardCards.snap(b, to: [], reach: 6)
        XCTAssertEqual([free.dx, free.dy], [0, 0])
        let s = BoardCards.snap(b, to: [], reach: 6, grid: 24)
        XCTAssertEqual([s.dx, s.dy], [-2, -11])
        XCTAssertTrue(s.guides.isEmpty)
        let sized = BoardCards.snap(b, to: [], reach: 6, can: [.right, .bottom], grid: 24)
        XCTAssertEqual([sized.dx, sized.dy], [-6, 1])
        // a neighbour in reach wins over the grid
        let near = BoardCards.snap(b, to: [.init(x: 53, y: 300, w: 80, h: 80)], reach: 6, grid: 24)
        XCTAssertEqual([near.dx, near.dy], [3, -11])
    }
}
