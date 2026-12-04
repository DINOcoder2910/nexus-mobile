import XCTest
import CoreGraphics
@testable import NexusCore

/// A paper's board opening its markscheme at the question in view (nexus desktop/src/board pdfview.tsx MsButtons, Board.tsx paperSpot).
final class MarkschemeAtTests: XCTestCase {
    private let pages = [
        BoardFiles.PdfSegment(page: 0, x: 0, y: 0, w: 600, h: 800, top: 0, bottom: 1),
        BoardFiles.PdfSegment(page: 1, x: 0, y: 820, w: 600, h: 800, top: 0, bottom: 1),
    ]

    func testTheSpotIsAThirdOfTheWayDownTheView() throws {
        // the view's third is at y 400 on page 0: half way down it
        let s = try XCTUnwrap(MarkschemeAt.spot(pages, visible: CGRect(x: 0, y: 0, width: 600, height: 1200)))
        XCTAssertEqual(s.page, 0)
        XCTAssertEqual(s.y, 0.5, accuracy: 0.001)
        // in the gap between pages: the page above, at its foot
        let g = try XCTUnwrap(MarkschemeAt.spot(pages, visible: CGRect(x: 0, y: 810 - 100, width: 600, height: 300)))
        XCTAssertEqual(g.page, 0)
        XCTAssertEqual(g.y, 1, accuracy: 0.001)
        XCTAssertNil(MarkschemeAt.spot([], visible: .zero))
    }

    func testTheAnswerIsTheQuestionStartingAboveTheSpot() throws {
        let map = try JSONValue.parse("""
        {"path": "p.pdf", "paper": [
          {"q": "1", "from": {"page": 0, "y": 0.1}, "ms": {"q": "1", "page": 0, "y": 0.2}},
          {"q": "2a", "from": {"page": 0, "y": 0.6}, "ms": {"q": "2a", "page": 1, "y": 0.4}},
          {"q": "3", "from": {"page": 1, "y": 0.3}}
        ], "ms": {"path": "p MS.pdf", "same": false, "spots": []}}
        """)
        XCTAssertEqual(MarkschemeAt.answer(map, page: 0, y: 0.7), .init(path: "p MS.pdf", page: 1, y: 0.4, q: "2a"))
        XCTAssertEqual(MarkschemeAt.answer(map, page: 0, y: 0.05)?.q, "1", "above every question: the first")
        XCTAssertNil(MarkschemeAt.answer(map, page: 1, y: 0.9), "question 3's answer wasn't found: the markscheme's start")
        XCTAssertNil(MarkschemeAt.answer(try JSONValue.parse("{\"path\": \"p.pdf\", \"paper\": [], \"ms\": null}"), page: 0, y: 0))
        XCTAssertNil(MarkschemeAt.answer(nil, page: 0, y: 0))
    }
}
