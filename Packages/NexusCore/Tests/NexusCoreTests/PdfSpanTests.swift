import XCTest
@testable import NexusCore

/// The bank's question pictures stop at a few pages (Dec 15 2026: a textbook question sorted over most of the book crashed the
/// iPad's physics bank).
final class PdfSpanTests: XCTestCase {
    /// A4 pages: height over width
    private let a4: Double = 297.0 / 210.0

    func testAQuestionOnOnePageIsDrawnAsItIs() {
        let got = PdfSpan.parts(pageCount: 10, aspect: { _ in self.a4 }, from: (page: 2, y: 0.3), to: (page: 2, y: 0.6), width: 900)
        XCTAssertFalse(got.cut)
        XCTAssertEqual(got.parts.count, 1)
        XCTAssertEqual(got.parts[0].page, 2)
        XCTAssertEqual(got.parts[0].top, 0.29, accuracy: 0.0001, "a little above its place, as before")
        XCTAssertEqual(got.parts[0].bottom, 0.6, accuracy: 0.0001)
    }

    func testAQuestionOverTwoPagesIsWhole() {
        let got = PdfSpan.parts(pageCount: 10, aspect: { _ in self.a4 }, from: (page: 4, y: 0.5), to: (page: 5, y: 0.4), width: 900)
        XCTAssertFalse(got.cut)
        XCTAssertEqual(got.parts.map(\.page), [4, 5])
        XCTAssertEqual(got.parts[1].top, 0)
        XCTAssertEqual(got.parts[1].bottom, 0.4, accuracy: 0.0001)
    }

    func testAPartEndingAtAPagesTopEndsOnThePageBefore() {
        let got = PdfSpan.parts(pageCount: 10, aspect: { _ in self.a4 }, from: (page: 1, y: 0.2), to: (page: 2, y: 0), width: 900)
        XCTAssertFalse(got.cut)
        XCTAssertEqual(got.parts.map(\.page), [1])
    }

    /// his textbook: one question sorted from page 3 to page 400 of the book
    func testAQuestionOverHundredsOfPagesIsCut() {
        var asked: Int = 0
        let got = PdfSpan.parts(pageCount: 600, aspect: { _ in asked += 1; return self.a4 }, from: (page: 3, y: 0.1), to: (page: 400, y: 0.5), width: 900)
        XCTAssertTrue(got.cut)
        XCTAssertLessThanOrEqual(got.parts.count, PdfSpan.maxPages)
        var height: Double = 0
        for (k, p) in got.parts.enumerated() { height += (p.bottom - p.top) * a4 * 900 + (k == 0 ? 0 : PdfSpan.gap) }
        XCTAssertLessThanOrEqual(height, PdfSpan.maxHeight * 900 + 0.001, "never taller than the cap, so the picture stays small")
        XCTAssertLessThan(asked, 10, "the pages after the cap aren't even looked at")
    }

    func testThreeShortPagesStillFitThenTheFourthIsCut() {
        // wide pages (a slide deck): three fit under the height cap, the fourth is past the page cap
        let got = PdfSpan.parts(pageCount: 10, aspect: { _ in 0.5 }, from: (page: 0, y: 0), to: (page: 5, y: 1), width: 900)
        XCTAssertTrue(got.cut)
        XCTAssertEqual(got.parts.map(\.page), [0, 1, 2])
    }

    func testPagesThatCantBeReadOrAreOutOfTheBookAreSkipped() {
        let got = PdfSpan.parts(pageCount: 3, aspect: { $0 == 1 ? nil : self.a4 }, from: (page: 0, y: 0.8), to: (page: 9, y: 0.5), width: 900)
        XCTAssertEqual(got.parts.map(\.page), [0, 2], "page 1 has no size; the span stops at the book's last page")
        XCTAssertTrue(PdfSpan.parts(pageCount: 3, aspect: { _ in self.a4 }, from: (page: 5, y: 0), to: (page: 6, y: 1), width: 900).parts.isEmpty)
        XCTAssertTrue(PdfSpan.parts(pageCount: 0, aspect: { _ in self.a4 }, from: (page: 0, y: 0), to: (page: 0, y: 1), width: 900).parts.isEmpty)
        XCTAssertEqual(PdfSpan.parts(pageCount: 5, aspect: { _ in self.a4 }, from: (page: -2, y: 0.5), to: (page: 0, y: 0.5), width: 900).parts.map(\.page), [0], "a page before the first is the first")
    }
}
