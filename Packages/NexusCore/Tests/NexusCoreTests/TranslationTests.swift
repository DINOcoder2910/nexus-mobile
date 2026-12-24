import XCTest
@testable import NexusCore

/// Translate's rules (Translation.swift): the answers nexus dev/shared/translate-words.json holds the laptop's translate.rs to, and
/// what only the app does here: the ask, the errors' words, the deck.
final class TranslationTests: XCTestCase {
    private func cases(_ rule: String) throws -> [JSONValue] {
        let dir = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let all = try JSONValue.parse(String(contentsOf: dir.appendingPathComponent("shared/translate-words.json"), encoding: .utf8))
        let out = all[rule]?.array ?? []
        XCTAssertFalse(out.isEmpty, "no cases for \(rule)")
        return out
    }
    private func text(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
    /// (by scalar: Swift calls two spellings of é equal)
    private func same(_ a: [String], _ b: [String], _ about: String) {
        XCTAssertEqual(a.map { Array($0.unicodeScalars) }, b.map { Array($0.unicodeScalars) }, "\(about): \(a)")
    }

    func testTheSharedCases() throws {
        for x in try cases("read") {
            let got = PhraseTranslation.read(text(x, "body"))
            XCTAssertEqual(got?.text, x["expect"]?["text"]?.string, text(x, "about"))
            XCTAssertEqual(got?.from, x["expect"]?["from"]?.string, text(x, "about"))
        }
        for x in try cases("pieces") {
            let got = PhraseTranslation.pieces(text(x, "text"), Int(x["most"]?.number ?? 0))
            let want = x["expect"]?.array ?? []
            same(got.map(\.text), want.map { $0.array?.first?.string ?? "?" }, text(x, "about"))
            same(got.map(\.gap), want.map { $0.array?.last?.string ?? "?" }, text(x, "about"))
        }
        for x in try cases("way") {
            XCTAssertEqual(PhraseTranslation.way(from: text(x, "from"), to: text(x, "to"), swap: x["swap"]?.bool == true), text(x, "expect"), text(x, "about"))
        }
        for x in try cases("bare") { XCTAssertEqual(PhraseTranslation.bare(text(x, "text")), text(x, "expect")) }
        for x in try cases("words") {
            same(PhraseTranslation.pickWords(text(x, "text")), (x["expect"]?.array ?? []).map { $0.string ?? "?" }, text(x, "about"))
        }
    }

    func testTheFirstPressGoesTheOtherWayRound() async throws {
        let ask: PhraseTranslation.Ask = { t, from, to in ("\(t)>\(to)", from == "auto" ? "en" : from) }
        let a = try await PhraseTranslation.translate(" Hello ", to: "en", swap: true, ask: ask)
        XCTAssertEqual(a, .init(text: "Hello>es", from: "en", to: "es"))
        let b = try await PhraseTranslation.translate("Hello", to: "fr", swap: true, ask: ask)
        XCTAssertEqual(b, .init(text: "Hello>fr", from: "en", to: "fr"))
        XCTAssertEqual(PhraseTranslation.spanish(of: "Hello", a)?.text, "Hello>es")
        XCTAssertEqual(PhraseTranslation.spanish(of: "Hola", .init(text: "Hello", from: "es", to: "en"))?.text, "Hola")
        XCTAssertNil(PhraseTranslation.spanish(of: "Hello", b))
    }

    func testALongTextGoesInPiecesInTheLanguageFoundFirst() async throws {
        let long = String(repeating: "Una frase corta. ", count: 400)
        let r = try await PhraseTranslation.translate(long, to: "en") { t, from, _ in
            XCTAssertLessThanOrEqual(t.unicodeScalars.count, 3000)
            XCTAssertEqual(from, t.hasPrefix("Una") && from == "auto" ? "auto" : "es")
            return (t, "es")
        }
        XCTAssertEqual(r.text, long.trimmingCharacters(in: .whitespaces))
        for (text, words) in [("  \n", "no words"), (String(repeating: "a", count: 20_001), "too much text")] {
            do {
                _ = try await PhraseTranslation.translate(text, to: "en") { t, _, _ in (t, "es") }
                XCTFail("it was asked")
            } catch { XCTAssertTrue(error.localizedDescription.contains(words), error.localizedDescription) }
        }
    }

    func testCardsLeaveOutAWordThatMeansItself() async throws {
        let one = try await PhraseTranslation.cards("El hotel y la salida de la", to: "en") { _, _, _ in ("the hotel\nthe exit", "es") }
        XCTAssertEqual(one, [.init(front: "la salida", back: "the exit")])
        // a line lost: each on its own
        let two = try await PhraseTranslation.cards("El gato y la salida de la", to: "en") { t, _, _ in (t.contains("\n") ? "lost" : "[\(t)]", "es") }
        XCTAssertEqual(two.map(\.back), ["[el gato]", "[la salida]"])
        let none = try await PhraseTranslation.cards("de la", to: "en") { _, _, _ in throw PhraseTranslation.unreachable }
        XCTAssertEqual(none, [])
    }

    func testTheAskAndItsErrors() throws {
        let r = PhraseTranslation.request("¿Sí & no?+", from: "auto", to: "zh-CN")
        XCTAssertEqual(r.url.absoluteString, "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=zh-CN&dt=t&ie=UTF-8&oe=UTF-8")
        XCTAssertEqual(String(decoding: r.body, as: UTF8.self), "q=%C2%BFS%C3%AD%20%26%20no%3F%2B")
        for (status, words) in [(200, "can't read"), (429, "too many asks"), (503, "refused that (503)")] {
            XCTAssertThrowsError(try PhraseTranslation.answer(status: status, body: "<html>")) { XCTAssertTrue($0.localizedDescription.contains(words)) }
        }
    }

    func testNames() {
        XCTAssertEqual(PhraseTranslation.languages.map(PhraseTranslation.name),
                       ["English", "Spanish", "French", "German", "Hindi", "Italian", "Portuguese", "Chinese", "Japanese", "Korean", "Arabic"])
        XCTAssertEqual(PhraseTranslation.name("ca"), "Catalan")
        XCTAssertEqual(PhraseTranslation.spanishFirst(["Chemistry", "Spanish ab initio"]) { $0 }, ["Spanish ab initio"])
        XCTAssertEqual(PhraseTranslation.spanishFirst(["Chemistry", "History"]) { $0 }.count, 2)
    }

    /// The deck exactly as the laptop writes it (webstudy.rs `words_from_a_screenshot_go_in_their_own_deck_once`), then only new words.
    func testTheDeck() throws {
        let one = try PhraseTranslation.add([.init(front: "la biblioteca", back: "the library"), .init(front: "cierra", back: "closes")], before: "", day: "2026-12-24")
        XCTAssertEqual(one.text, """
        id: screenshots
        title: From screenshots
        description: Words you saved from screenshots you translated.
        flip: true
        cards:
          - id: biblioteca
            front: la biblioteca
            back: the library
            tags: [screenshot]
            added: 2026-12-24
          - id: cierra
            front: cierra
            back: closes
            tags: [screenshot]
            added: 2026-12-24

        """)
        let deck = try XCTUnwrap(one.text)
        XCTAssertEqual(PhraseTranslation.addedWords(one, to: "Spanish"), "Added 2 cards to Spanish › From screenshots")
        let two = try PhraseTranslation.add([.init(front: "La biblioteca ", back: "the library"), .init(front: "el colegio", back: "the school")], before: deck, day: "2026-12-25")
        XCTAssertEqual([two.added, two.skipped], [1, 1])
        XCTAssertTrue(try XCTUnwrap(two.text).hasPrefix(deck))
        XCTAssertEqual(PhraseTranslation.addedWords(two, to: "Spanish"), "Added 1 card to Spanish › From screenshots (1 already there)")
        let none = try PhraseTranslation.add([.init(front: "cierra", back: "closes")], before: deck, day: "2026-12-25")
        XCTAssertNil(none.text)
        XCTAssertEqual(PhraseTranslation.addedWords(none, to: "Spanish"), "Spanish has that word already")
        XCTAssertEqual(StudyDeck.parse(deck).deck?.flip, true)
    }
}
