import XCTest
@testable import NexusCore

/// A Quizlet set copied into its own flip deck, as the laptop's webQuizlet writes it (nexus desktop/backend/src/webstudy.rs test
/// a_quizlet_set_is_copied_word_for_word_into_its_own_deck).
final class QuizletTests: XCTestCase {
    func testASetIsCopiedWordForWordIntoItsOwnDeck() throws {
        let url = "https://quizlet.com/in/631811653/ib-spanish-b-identidades-salud-y-bienestar-flash-cards/?funnelUUID=x"
        let title = "IB Spanish B: Identidades - Salud y bienestar Flashcards | Quizlet"
        let terms = [Quizlet.Term(term: "el bienestar", def: "well-being"), Quizlet.Term(term: "la salud", def: "health"), Quizlet.Term(term: "  ", def: "no term")]
        let first = try Quizlet.copy(terms, url: url, title: title, folder: "classes/chemistry", before: "", day: "2026-12-21")
        XCTAssertEqual(first.added, 2)
        XCTAssertEqual(first.skipped, 0)
        XCTAssertEqual(first.deck, "IB Spanish B: Identidades - Salud y bienestar")
        XCTAssertEqual(first.path, "classes/chemistry/study/decks/quizlet-631811653.yaml")
        let text = try XCTUnwrap(first.text)
        let deck = try XCTUnwrap(StudyDeck.parse(text, fileId: "quizlet-631811653").deck, "the deck parses: \(text)")
        XCTAssertEqual(deck.title, "IB Spanish B: Identidades - Salud y bienestar")
        XCTAssertTrue(deck.flip, "a flip deck")
        XCTAssertEqual(deck.sources.first?.url, url, "linked to its set")
        XCTAssertEqual(deck.cards.map(\.front), ["el bienestar", "la salud"], "word for word")
        XCTAssertEqual(deck.cards.map(\.back), ["well-being", "health"])
        XCTAssertEqual(deck.cards.first?.tags, ["quizlet"])

        // the same set again (one new term): only the new one goes in
        let again = [Quizlet.Term(term: "La  salud", def: "health"), Quizlet.Term(term: "el estrés", def: "stress")]
        let second = try Quizlet.copy(again, url: url, title: title, folder: "classes/chemistry", before: text, day: "2026-12-21")
        XCTAssertEqual(second.added, 1)
        XCTAssertEqual(second.skipped, 1)
        let more = try XCTUnwrap(second.text)
        XCTAssertTrue(more.hasPrefix(text.trimmingCharacters(in: .newlines)), "the first copy's lines stay as they were")
        XCTAssertEqual(StudyDeck.parse(more).deck?.cards.map(\.front), ["el bienestar", "la salud", "el estrés"])
        // every term there already: nothing to write
        let none = try Quizlet.copy(again, url: url, title: title, folder: "classes/chemistry", before: more, day: "2026-12-21")
        XCTAssertNil(none.text)
        XCTAssertEqual(none.skipped, 2)

        XCTAssertThrowsError(try Quizlet.copy([Quizlet.Term(term: "", def: "")], url: url, title: title, folder: "x", before: "", day: "2026-12-21"), "no terms, said plainly")
        XCTAssertEqual(Quizlet.setKey(url: "https://quizlet.com/308298235/el-cuerpo-flash-cards/", title: ""), "308298235")
        XCTAssertEqual(Quizlet.setKey(url: "https://example.com/x", title: "Mi set: el cuerpo"), "mi-set-el-cuerpo")
    }

    /// A big set goes in at once, with an id for each card even where the fronts would make the same one.
    func testManyTermsAndTheSameIdTwice() throws {
        let terms = (1...300).map { Quizlet.Term(term: "term \($0)", def: "meaning \($0)") } + [Quizlet.Term(term: "term-1", def: "dash")]
        let r = try Quizlet.copy(terms, url: "https://quizlet.com/12345/x/", title: "Big", folder: "", before: "", day: "2026-12-21")
        XCTAssertEqual(r.added, 301)
        let cards = StudyDeck.parse(r.text ?? "").deck?.cards ?? []
        XCTAssertEqual(cards.count, 301)
        XCTAssertEqual(Set(cards.map(\.id)).count, 301, "every card has its own id")
    }

    func testTheBarOffersItOnASetOnly() {
        XCTAssertTrue(Quizlet.isSet("https://quizlet.com/308298235/el-cuerpo-flash-cards/"))
        XCTAssertTrue(Quizlet.isSet("https://quizlet.com/in/631811653/ib-spanish/"))
        XCTAssertFalse(Quizlet.isSet("https://quizlet.com/latest"))
        XCTAssertFalse(Quizlet.isSet("https://example.com/308298235/x/"))
        XCTAssertEqual(Quizlet.setTitle("El cuerpo Flashcards | Quizlet"), "El cuerpo")
        let p = Quizlet.page(#"{"url":"https://quizlet.com/1234/x/","title":"Set","terms":[{"term":"a","def":"b"}]}"#)
        XCTAssertEqual(p.terms, [Quizlet.Term(term: "a", def: "b")])
        XCTAssertEqual(Quizlet.page(#"{"error":"boom"}"#).error, "boom")
    }
}
