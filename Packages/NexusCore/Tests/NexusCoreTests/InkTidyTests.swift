import XCTest
@testable import NexusCore

/// Scratch out, the straight highlighter and turning lassoed ink (the laptop's scratch.ts / markline.ts rules, same numbers).
final class InkTidyTests: XCTestCase {
    typealias Pt = SIMD2<Double>

    /// a back-and-forth over x0...x1 around y, `passes` runs, n points a run, drifting down by `drift` each run
    func zigzag(_ x0: Double, _ x1: Double, y: Double, passes: Int, n: Int = 8, drift: Double = 2) -> [Pt] {
        var out: [Pt] = []
        for r in 0..<passes {
            for k in 0...n {
                let f = Double(k) / Double(n)
                let x: Double = r % 2 == 0 ? x0 + (x1 - x0) * f : x1 - (x1 - x0) * f
                out.append(Pt(x, y + Double(r) * drift + f * drift))
            }
        }
        return out
    }

    func line(_ a: Pt, _ b: Pt, _ n: Int = 20) -> [Pt] {
        var out: [Pt] = []
        for i in 0...n {
            let f = Double(i) / Double(n)
            out.append(Pt(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f))
        }
        return out
    }

    func testAZigzagIsAScratch() {
        let s = zigzag(100, 160, y: 100, passes: 6)
        let box = InkTidy.scratchBox(s, z: 1)
        XCTAssertNotNil(box)
        XCTAssertEqual(box?.x0, 100)
        XCTAssertEqual(box?.x1, 160)
    }

    func testWritingIsNeverAScratch() {
        // "www": three dips, wider than tall but few passes
        var w: [Pt] = []
        for k in 0..<3 {
            let x = 100 + Double(k) * 20
            w += line(Pt(x, 100), Pt(x + 5, 115), 4) + line(Pt(x + 5, 115), Pt(x + 10, 100), 4)
                + line(Pt(x + 10, 100), Pt(x + 15, 115), 4) + line(Pt(x + 15, 115), Pt(x + 20, 100), 4)
        }
        XCTAssertNil(InkTidy.scratchBox(w, z: 1), "www written across is no scratch")
        XCTAssertNil(InkTidy.scratchBox(line(Pt(0, 0), Pt(200, 0)), z: 1), "a line is no scratch")
        XCTAssertNil(InkTidy.scratchBox(zigzag(100, 160, y: 100, passes: 3), z: 1), "three passes is too few")
        XCTAssertNil(InkTidy.scratchBox(zigzag(100, 106, y: 100, passes: 6, n: 4, drift: 0.5), z: 1), "too small on screen")
        XCTAssertNotNil(InkTidy.scratchBox(zigzag(100, 106, y: 100, passes: 6, n: 4, drift: 0.5), z: 4), "the same zoomed in is one")
    }

    func testAScratchTakesTheInkUnderIt() {
        let box = InkTidy.Box(100, 100, 160, 112)
        let word = line(Pt(105, 104), Pt(150, 108))
        let farWord = line(Pt(300, 104), Pt(350, 108))
        let long = line(Pt(0, 106), Pt(400, 106)) // runs through but is far wider than the scribble
        let half = line(Pt(130, 106), Pt(220, 106)) // only a third under it
        XCTAssertEqual(InkTidy.scratched(box, [word, farWord, long, half, []], z: 1), [0])
    }

    func testAStraightishHighlightIsLaidStraight() {
        var pts = line(Pt(10, 50), Pt(210, 52), 30)
        for i in pts.indices { pts[i].y += sin(Double(i)) * 1.2 }
        let s = InkTidy.straightMark(pts, z: 1)
        XCTAssertEqual(s?.count, pts.count)
        // within 4 degrees of level: level, at the average height
        let ys = Set(s?.map(\.y) ?? [])
        XCTAssertEqual(ys.count, 1)
        XCTAssertEqual(s?.first?.x, 10)
        XCTAssertEqual(s?.last?.x, 210)
    }

    func testASlopedHighlightKeepsItsSlope() {
        let s = InkTidy.straightMark(line(Pt(0, 0), Pt(100, 40), 20), z: 1)
        XCTAssertNotNil(s)
        XCTAssertEqual(s?.last?.y, 40)
    }

    func testCirclesTicksAndShortMarksStayAsWritten() {
        var circle: [Pt] = []
        for i in 0...40 { let a = Double(i) / 40 * 2 * Double.pi; circle.append(Pt(100 + 40 * cos(a), 100 + 40 * sin(a))) }
        XCTAssertNil(InkTidy.straightMark(circle, z: 1))
        XCTAssertNil(InkTidy.straightMark(line(Pt(0, 0), Pt(20, 20), 10) + line(Pt(20, 20), Pt(60, -30), 10), z: 1), "a tick bends")
        XCTAssertNil(InkTidy.straightMark(line(Pt(0, 0), Pt(10, 0)), z: 1), "too short")
        XCTAssertNil(InkTidy.straightMark(line(Pt(0, 0), Pt(100, 0)) + line(Pt(100, 0), Pt(60, 0)), z: 1), "runs back")
    }

    func testTurnAndSize() {
        let c = Pt(100, 100)
        let p = InkTidy.turn(Pt(110, 100), about: c, angle: Double.pi / 2, scale: 2)
        XCTAssertEqual(p.x, 100, accuracy: 1e-9)
        XCTAssertEqual(p.y, 120, accuracy: 1e-9)
        XCTAssertEqual(InkTidy.turn(Pt(130, 70), about: c, angle: 0, scale: 1), Pt(130, 70))
    }

    func testGripsSnapAndClamp() {
        let c = Pt(0, 0)
        // 88 degrees snaps to 90, 80 stays 80
        let a88 = 88 * Double.pi / 180, a80 = 80 * Double.pi / 180
        XCTAssertEqual(InkTidy.gripAngle(from: Pt(10, 0), to: Pt(10 * cos(a88), 10 * sin(a88)), about: c), Double.pi / 2, accuracy: 1e-9)
        XCTAssertEqual(InkTidy.gripAngle(from: Pt(10, 0), to: Pt(10 * cos(a80), 10 * sin(a80)), about: c), a80, accuracy: 1e-9)
        XCTAssertEqual(InkTidy.gripScale(from: Pt(10, 0), to: Pt(25, 0), about: c), 2.5, accuracy: 1e-9)
        XCTAssertEqual(InkTidy.gripScale(from: Pt(10, 0), to: Pt(1000, 0), about: c), 6)
        XCTAssertEqual(InkTidy.gripScale(from: Pt(10, 0), to: Pt(0.5, 0), about: c), 0.2)
    }

    func testNotes() {
        XCTAssertEqual(InkTidy.scratchText(count: 1), "Scratched out 1 stroke")
        XCTAssertEqual(InkTidy.turnText(count: 3, angle: Double.pi / 2, scale: 1), "Turned 3 strokes 90°")
        XCTAssertEqual(InkTidy.turnText(count: 1, angle: 0, scale: 1.5), "Made 1 stroke 150%")
        XCTAssertEqual(InkTidy.turnText(count: 2, angle: -Double.pi / 12, scale: 0.5), "Turned 2 strokes -15° and made them 50%")
    }
}
