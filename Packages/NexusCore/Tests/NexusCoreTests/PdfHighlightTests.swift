import XCTest
@testable import NexusCore

/// A PDF's highlights as cards (PdfHighlight.swift) and a card being dragged (CardDrag.swift), as the laptop's pdf/cards.tsx has them.
final class PdfHighlightTests: XCTestCase {
    private func card(_ id: String, _ text: String, page: Int, mark: String? = nil) -> CardNote {
        CardNote(id: id, path: "brain/\(id).md", title: id, text: text, source: "Drop/R.pdf", page: page, mark: mark)
    }

    func testAHighlightFindsItsCard() {
        let cards = [card("a", "> Oxidation is loss", page: 1), card("b", "> Oxidation is loss", page: 2, mark: "m1"), card("c", "> Other words", page: 2, mark: "m2")]
        XCTAssertEqual(PdfHighlight(page: 0, quote: "oxidation  is\nloss").card(in: cards)?.id, "a")
        XCTAssertEqual(PdfHighlight(mark: "m1", page: 1, quote: "Oxidation is loss").card(in: cards)?.id, "b")
        XCTAssertNil(PdfHighlight(page: 2, quote: "Oxidation is loss").card(in: cards), "the same words on another page are another highlight")
        XCTAssertNil(PdfHighlight(mark: "m2", page: 1, quote: "Moved to new words").card(in: cards))
        XCTAssertNil(PdfHighlight(page: 0, quote: "").card(in: [card("p", "a photo", page: 1)]))
    }

    func testWhatACardIsMadeOf() {
        let l = PdfHighlight(mark: "m1", page: 2, quote: "The anode is where\noxidation happens.", note: "exam!", color: "#ffd54f")
        XCTAssertEqual(l.make(source: "Drop/R.pdf", name: "R"),
                       CardDrag.Make(title: "The anode is where oxidation happens", text: "> The anode is where oxidation happens.\n\nexam!", color: "yellow",
                                     source: "Drop/R.pdf", page: 3, mark: "m1"))
        let away = l.make(source: nil, name: "R")
        XCTAssertEqual(away.text, "> The anode is where oxidation happens.\n\nexam!\n\nFrom R, page 3")
        XCTAssertNil(away.source)
        XCTAssertNil(away.page)
        XCTAssertNil(away.mark)
    }

    func testOrder() {
        let all = [PdfHighlight(page: 1, top: 700, quote: "c"), PdfHighlight(page: 0, top: 100, quote: "b"), PdfHighlight(page: 0, top: 600, quote: "a")]
        XCTAssertEqual(PdfHighlight.inOrder(all).map(\.quote), ["a", "b", "c"])
    }

    func testWhereWordsStand() throws {
        let page = "Redox 😀 notes\nThe anode is where oxi\u{AD}\ndation happens.\nMore"
        let r = try XCTUnwrap(PdfHighlight.range(of: "the anode is where oxidation  happens.", in: page))
        XCTAssertEqual((page as NSString).substring(with: r), "The anode is where oxi\u{AD}\ndation happens.")
        XCTAssertNil(PdfHighlight.range(of: "the cathode", in: page))
        XCTAssertNil(PdfHighlight.range(of: " ", in: page))
        XCTAssertNil(PdfHighlight.range(of: "anode", in: ""))
    }

    func testADragIsReadBack() throws {
        let had = CardDrag(card("a", "", page: 1))
        XCTAssertEqual(CardDrag(data: had.data), had)
        XCTAssertEqual(try JSONValue.parse(String(decoding: had.data, as: UTF8.self))["path"]?.string, "brain/a.md")
        let new = CardDrag(make: .init(title: "T", text: "> w", color: "green", source: "Drop/R.pdf", page: 3))
        XCTAssertEqual(CardDrag(data: new.data), new)
        // as the laptop writes them
        XCTAssertEqual(CardDrag(data: Data(#"{"make":{"title":"T","text":"> w","color":""}}"#.utf8))?.make?.title, "T")
        XCTAssertNil(CardDrag(data: Data("{}".utf8)))
        XCTAssertNil(CardDrag(data: Data("words".utf8)))
    }
}
