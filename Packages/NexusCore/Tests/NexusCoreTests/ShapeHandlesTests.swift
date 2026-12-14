import XCTest
@testable import NexusCore

/// The points a picked shape is dragged by: the same as the laptop's (nexus desktop/tests/boards.mjs "a dot on each point").
final class ShapeHandlesTests: XCTestCase {
    func testALineHasItsTwoEndsAndAnEndMoves() throws {
        let line = ShapeHandles.along([SIMD2(150, 200), SIMD2(450, 200)])
        let h = try XCTUnwrap(ShapeHandles.of(line))
        XCTAssertEqual(h.points.count, 2)
        let moved = h.moved(1, to: SIMD2(450, 320))
        XCTAssertEqual(moved.points[0], SIMD2(150, 200))
        XCTAssertEqual(moved.points[1], SIMD2(450, 320))
        XCTAssertEqual(moved.outline.last, SIMD2(450, 320))
    }

    func testABoxHasFourCornersAndOneMovesAlone() throws {
        let box = ShapeHandles.along([SIMD2(150, 400), SIMD2(350, 400), SIMD2(350, 520), SIMD2(150, 520), SIMD2(150, 400)])
        let h = try XCTUnwrap(ShapeHandles.of(box))
        XCTAssertEqual(h.points.count, 4)
        let moved = h.moved(0, to: SIMD2(120, 380))
        // the start and the end are one corner: both move, the shape stays closed
        XCTAssertEqual(moved.outline.first, SIMD2(120, 380))
        XCTAssertEqual(moved.outline.last, SIMD2(120, 380))
        XCTAssertEqual(moved.points[2], SIMD2(350, 520))
    }

    func testAnArrowKeepsItsHeadAndAnOvalStretches() throws {
        let arrow = ShapeHandles.arrow(SIMD2(0, 0), SIMD2(200, 0)).outline
        guard case .arrow(let a, let b)? = ShapeHandles.of(arrow) else { return XCTFail("an arrow is read as an arrow") }
        XCTAssertEqual(a, SIMD2(0, 0)); XCTAssertEqual(b, SIMD2(200, 0))
        let oval = ShapeHandles.ellipse(SIMD4(0, 0, 200, 100)).outline
        guard case .ellipse(let box)? = ShapeHandles.of(oval) else { return XCTFail("an oval is read as an oval") }
        XCTAssertEqual(box.z, 200, accuracy: 0.5)
        guard case .ellipse(let wider) = ShapeHandles.ellipse(box).moved(1, to: SIMD2(300, 50)) else { return XCTFail() }
        XCTAssertEqual(wider.z, 300, accuracy: 0.01)
    }

    func testHandInkHasNone() {
        // typed step by step: as one expression the compiler gave up type-checking it (train 15 run 1)
        let wavy: [SIMD2<Double>] = (0..<50).map { (i: Int) -> SIMD2<Double> in
            let d = Double(i)
            let x: Double = 120 + d * 9
            let y: Double = 200 + sin(d / 4) * 14
            return SIMD2<Double>(x, y)
        }
        XCTAssertNil(ShapeHandles.of(wavy))
    }

    func testShiftKeepsALineLevel() throws {
        let h = try XCTUnwrap(ShapeHandles.of(ShapeHandles.along([SIMD2(0, 0), SIMD2(100, 0)])))
        let moved = h.moved(1, to: SIMD2(200, 9), even: true)
        XCTAssertEqual(moved.points[1].y, 0, accuracy: 0.001)
    }
}
