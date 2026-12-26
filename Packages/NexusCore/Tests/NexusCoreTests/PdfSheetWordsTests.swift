import XCTest
@testable import NexusCore

final class PdfSheetWordsTests: XCTestCase {
    func testFrontsAndBacks() {
        let all = PdfBooklet.sides(8)
        XCTAssertEqual(PdfSheetSides.both.pick(all), all)
        XCTAssertEqual(PdfSheetSides.fronts.pick(all).map(\.sheet), [0, 1])
        XCTAssertTrue(PdfSheetSides.backs.pick(all).allSatisfy(\.back))
    }

    func testWords() {
        XCTAssertEqual(PdfSheetWords.booklet(pages: 8, sheets: 2, sides: .both, fold: 0), "8 pages on 2 sheets, folded in the middle and stapled")
        XCTAssertEqual(PdfSheetWords.booklet(pages: 20, sheets: 5, sides: .both, fold: 2), "20 pages on 5 sheets, in 3 folds put one after another")
        XCTAssertEqual(PdfSheetWords.booklet(pages: 1, sheets: 1, sides: .fronts, fold: 2), "1 page on 1 sheet. Print these, put them back in the tray, then print the backs")
        XCTAssertTrue(PdfSheetWords.poster(page: 0, cols: 2, rows: 3).hasPrefix("Page 1 over 6 sheets, 2 across and 3 down."))
    }
}
