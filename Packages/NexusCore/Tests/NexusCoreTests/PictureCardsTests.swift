import XCTest
@testable import NexusCore

/// Picture cards made on the iPad read back as the laptop writes and reads them (picture, masks, ask), and a session asks them
/// turned over and only the forward way.
final class PictureCardsTests: XCTestCase {
    func testOneCardPerCoveredPart() throws {
        let deck = "# made on boards\ntitle: Pictures\ncards: []\n"
        let parts = [PictureCards.Part(box: [0.1, 0.2, 0.333333, 0.1], answer: " aorta "), PictureCards.Part(box: [0.5, 0.5, 0.2, 0.2]),
                     PictureCards.Part(box: [0.5, 0.5, 0, 0.2])]
        let r = try PictureCards.add(deck, title: "The heart", picture: "notebooks/Bio/H.board/assets/Cards.png", from: "notebooks/Bio/H.board",
                                     parts: parts, day: "2026-12-03")
        XCTAssertEqual(r.ids.count, 2, "a part with no size is left out")
        XCTAssertTrue(r.text.hasPrefix("# made on boards\n"), r.text)
        XCTAssertTrue(r.text.contains("masks: [[0.1, 0.2, 0.3333, 0.1], [0.5, 0.5, 0.2, 0.2]]"), r.text)
        let d = try XCTUnwrap(StudyDeck.parse(r.text, fileId: "pictures").deck)
        XCTAssertEqual(d.cards.count, 2)
        XCTAssertEqual(d.cards[0].front, "The heart · part 1 of 2")
        XCTAssertEqual(d.cards[0].back, "aorta")
        XCTAssertEqual(d.cards[0].ask, 0)
        XCTAssertEqual(d.cards[1].ask, 1)
        XCTAssertTrue(d.cards[1].bareBack)
        XCTAssertFalse(d.cards[0].bareBack)
        XCTAssertEqual(d.cards[1].masks, [[0.1, 0.2, 0.3333, 0.1], [0.5, 0.5, 0.2, 0.2]])
        XCTAssertEqual(d.cards[0].picture, "notebooks/Bio/H.board/assets/Cards.png")
        XCTAssertTrue(d.cards[0].isPicture)
        XCTAssertThrowsError(try PictureCards.add(deck, title: "", picture: "p.png", from: "", parts: [], day: ""))
    }

    func testCardsMadeOnABoardGoToItsSubjectsDeck() {
        let decks = [PictureCards.DeckChoice(path: "classes/bio/study/decks/cells.yaml", subject: "bio"),
                     PictureCards.DeckChoice(path: "classes/chem/study/decks/ions.yaml", subject: "chem"),
                     PictureCards.DeckChoice(path: "classes/chem/study/decks/pictures.yaml", subject: "chem")]
        // the last deck used is in another subject: the board's subject's deck
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: "chem", last: "classes/bio/study/decks/cells.yaml"), "classes/chem/study/decks/ions.yaml")
        // the last deck used is in the board's subject: that one
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: "chem", last: "classes/chem/study/decks/pictures.yaml"), "classes/chem/study/decks/pictures.yaml")
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: "chem", last: ""), "classes/chem/study/decks/ions.yaml")
        // a subject with no deck: none (the sheet offers a new one)
        XCTAssertNil(PictureCards.pickDeck(decks, subject: "econ", last: "classes/bio/study/decks/cells.yaml"))
        // a board in no subject: the last deck used, else the first
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: nil, last: "classes/chem/study/decks/pictures.yaml"), "classes/chem/study/decks/pictures.yaml")
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: nil, last: "gone.yaml"), "classes/bio/study/decks/cells.yaml")
        XCTAssertEqual(PictureCards.pickDeck(decks, subject: "", last: ""), "classes/bio/study/decks/cells.yaml")
        XCTAssertNil(PictureCards.pickDeck([], subject: nil, last: ""))
    }

    func testANewDeckNamedForTheSubject() throws {
        let taken: Set<String> = ["classes/econ/study/decks/economics-hl.yaml"]
        XCTAssertEqual(PictureCards.newDeckPath(folder: "classes/chem", name: "Chemistry HL", exists: { taken.contains($0) }),
                       "classes/chem/study/decks/chemistry-hl.yaml")
        XCTAssertEqual(PictureCards.newDeckPath(folder: "classes/econ", name: "Economics HL", exists: { taken.contains($0) }),
                       "classes/econ/study/decks/economics-hl-2.yaml")
        XCTAssertEqual(PictureCards.fileName("  Maths: AA (HL) "), "maths-aa-hl")
        XCTAssertEqual(PictureCards.fileName("Español B"), "espanol-b")
        XCTAssertEqual(PictureCards.fileName("—"), "cards")
        let text = PictureCards.newDeckText(title: "Chemistry HL")
        XCTAssertEqual(text, "title: Chemistry HL\ncards: []\n")
        let r = try PictureCards.add(text, title: "Ions", picture: "p.png", from: "b.board", parts: [PictureCards.Part(box: [0.1, 0.1, 0.2, 0.2])], day: "2026-12-07")
        let d = try XCTUnwrap(StudyDeck.parse(r.text, fileId: "chemistry-hl").deck)
        XCTAssertEqual(d.title, "Chemistry HL")
        XCTAssertEqual(d.cards.count, 1)
    }

    func testTheLaptopsCardsAndASession() throws {
        let text = "reversible: true\ncards:\n  - {id: a, front: Heart · part 1 of 2, back: aorta, picture: n/H.board/assets/C.png, masks: [[0.1, 0.2, 0.3, 0.1], [0.5, 0.5, 0.2, 0.2], [1.5, 0, 0.1, 0.1]], ask: 1}\n  - {id: b, front: x, back: y}\n"
        let d = try XCTUnwrap(StudyDeck.parse(text, fileId: "p").deck)
        XCTAssertEqual(d.cards[0].masks.count, 2, "a part off the picture is dropped")
        XCTAssertEqual(StudySession.cardIds(d, tag: "", dir: .reverse), ["b"], "a picture card isn't asked the reverse way")
        XCTAssertEqual(StudySession.cardIds(d, tag: ""), ["a", "b"])
        let s = try XCTUnwrap(StudySession(deck: d, dir: .forward, mode: .type, newLimit: 20, states: [:], now: 1_000_000))
        if s.card?.id == "a" { XCTAssertEqual(s.cardMode, .flip, "a picture card is turned over") } else { XCTAssertEqual(s.cardMode, .type) }
    }
}
