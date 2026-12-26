import Foundation

/// Translate, without its screen or its network: a port of the laptop's backend `translate.rs` (Dec 24 2026), the two held to the
/// same answers by nexus `dev/shared/translate-words.json` (TranslationTests). Google Translate's free endpoint: no key, no account,
/// no Claude tokens; the app asks it (Sources/Translate/GoogleTranslate.swift), only on a press.
///
/// Text is counted and cut by Unicode scalar, as Rust's `char`, never by Swift's Character, so both apps cut in the same place.
public enum PhraseTranslation {
    /// Something to tell the person, in the laptop's words.
    public struct Failure: Error, LocalizedError, Equatable {
        public var message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// Some words in another language: `from` is the language Google found.
    public struct Said: Equatable, Sendable {
        public var text: String
        public var from: String
        public var to: String
        public init(text: String, from: String, to: String) { self.text = text; self.from = from; self.to = to }
    }

    public struct Card: Equatable, Sendable {
        public var front: String
        public var back: String
        public init(front: String, back: String) { self.front = front; self.back = back }
    }

    /// One piece asked of Google: the text, the language it is in ("auto": find it) and the one it goes into.
    public typealias Ask = @Sendable (_ text: String, _ from: String, _ to: String) async throws -> (text: String, from: String)

    /// longer than this is refused, and it goes in pieces no longer than `piece`
    static let most = 20_000
    static let piece = 3000
    /// the most cards offered from one picture, and how many of them may be whole short lines
    static let cardsMost = 24
    static let linesMost = 6

    // MARK: languages

    /// The languages offered (Google's codes), in the laptop's order; any other one it finds is named too.
    public static let languages = ["en", "es", "fr", "de", "hi", "it", "pt", "zh-CN", "ja", "ko", "ar"]

    /// "es" -> "Spanish"
    public static func name(_ code: String) -> String {
        if code == "zh-CN" { return "Chinese" }
        if code.isEmpty { return "Another language" }
        return Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
    }

    /// The language it goes into: `to`, or with `swap` the other way round when the words are in it already.
    public static func way(from: String, to: String, swap: Bool) -> String {
        if !swap || from != to { return to }
        return to == "en" ? "es" : "en"
    }

    /// The Spanish side of a translation and the language its meanings are in; nil when neither side is Spanish.
    public static func spanish(of text: String, _ said: Said) -> (text: String, to: String)? {
        if said.from == "es" { return (text, said.to) }
        if said.to == "es" { return (said.text, said.from) }
        return nil
    }

    // MARK: asking

    /// The address and the form one ask posts to it (the laptop's `ask`).
    public static func request(_ text: String, from: String, to: String) -> (url: URL, body: Data) {
        let url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=\(form(from))&tl=\(form(to))&dt=t&ie=UTF-8&oe=UTF-8"
        return (URL(string: url)!, Data("q=\(form(text))".utf8))
    }

    private static func form(_ s: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }

    public static let unreachable = Failure("Google Translate can't be reached. Check the internet and try again.")

    /// What came back: its words, or what went wrong said plainly.
    public static func answer(status: Int, body: String) throws -> (text: String, from: String) {
        switch status {
        case 200...299:
            guard let r = read(body) else { throw Failure("Google Translate sent an answer Nexus can't read. Try again.") }
            return r
        case 429: throw Failure("Google Translate has had too many asks from here. Try again in a few minutes.")
        default: throw Failure("Google Translate refused that (\(status)). Try again in a minute.")
        }
    }

    /// Its answer: `[[[translated, original, ...], ...], null, "es", ...]`
    static func read(_ body: String) -> (text: String, from: String)? {
        guard let v = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [Any], let parts = v.first as? [Any] else { return nil }
        let text = parts.compactMap { ($0 as? [Any])?.first as? String }.joined()
        guard text.unicodeScalars.contains(where: { !$0.properties.isWhitespace }) else { return nil }
        return (text, v.count > 2 ? v[2] as? String ?? "" : "")
    }

    /// The words into `to`; `swap`: words already in it go into the other one instead, which is the first press's way.
    public static func translate(_ text: String, from: String = "auto", to: String, swap: Bool = false, ask: Ask) async throws -> Said {
        let r = try await whole(text, from: from, to: to, ask: ask)
        let into = way(from: r.from, to: to, swap: swap)
        if into == to { return Said(text: r.text, from: r.from, to: to) }
        return Said(text: try await whole(text, from: r.from, to: into, ask: ask).text, from: r.from, to: into)
    }

    /// The words and short lines of a Spanish text worth a card, each with its meaning in `to`.
    public static func cards(_ text: String, to: String, ask: Ask) async throws -> [Card] {
        let fronts = pickWords(text)
        if fronts.isEmpty { return [] }
        // one a line in one ask; a line lost on the way (rare) and each is asked on its own
        var backs = lines(try await whole(fronts.joined(separator: "\n"), from: "es", to: to, ask: ask).text).map(trim)
        if backs.count != fronts.count {
            backs = []
            for f in fronts { backs.append(try await whole(f, from: "es", to: to, ask: ask).text) }
        }
        // (a word that means itself, "hotel", teaches nothing)
        var out: [Card] = []
        for (f, b) in zip(fronts, backs) where !b.isEmpty && bare(f) != bare(b) { out.append(Card(front: f, back: b)) }
        return out
    }

    private static func whole(_ text: String, from: String, to: String, ask: Ask) async throws -> (text: String, from: String) {
        let text = trim(text)
        if text.isEmpty { throw Failure("There are no words to translate.") }
        if text.unicodeScalars.count > most { throw Failure("That is too much text to translate at once: take a smaller part.") }
        var out = "", lang = from
        for p in pieces(text, piece) {
            // (every piece after the first is in the language found in the first)
            let r = try await ask(p.text, lang, to)
            out += r.text + p.gap
            if lang == "auto" { lang = r.from }
        }
        return (trim(out), lang)
    }

    // MARK: cutting

    private static func string(_ s: some Sequence<Unicode.Scalar>) -> String {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: s)
        return String(v)
    }

    private static func trim(_ s: String) -> String {
        let u = s.unicodeScalars
        guard let a = u.firstIndex(where: { !$0.properties.isWhitespace }), let b = u.lastIndex(where: { !$0.properties.isWhitespace }) else { return "" }
        return String(u[a...b])
    }

    /// Rust's `lines`: "\n" or "\r\n" ends one, and a last empty one isn't a line.
    private static func lines(_ s: String) -> [String] {
        var out = s.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { l in
            string(l.last == "\r" ? l.dropLast() : l)
        }
        if out.last == "" { out.removeLast() }
        return out
    }

    /// The text in pieces of `most` scalars or fewer, cut at a line's end, else a sentence's, else a space; with each, the space cut
    /// away after it.
    static func pieces(_ text: String, _ most: Int) -> [(text: String, gap: String)] {
        let ends: Set<Unicode.Scalar> = [".", "!", "?", "。", "।"]
        var out: [(text: String, gap: String)] = []
        var rest = Array(text.unicodeScalars)[...]
        while rest.count > most {
            let head = rest.prefix(most)
            let found = head.lastIndex(of: "\n") ?? head.lastIndex(where: ends.contains).map { $0 + 1 } ?? head.lastIndex(of: " ")
            let cut = found.flatMap { $0 > rest.startIndex ? $0 : nil } ?? head.endIndex
            let after = rest[cut...].firstIndex { !$0.properties.isWhitespace } ?? rest.endIndex
            out.append((string(rest[..<cut]), string(rest[cut..<after])))
            rest = rest[after...]
        }
        if !rest.isEmpty { out.append((string(rest), "")) }
        return out
    }

    // MARK: words worth a card

    /// Without its article and in small letters, to tell "el hotel" from "hotel" from "the hotel".
    static func bare(_ t: String) -> String {
        let l = trim(t).lowercased()
        for p in ["el ", "la ", "los ", "las ", "the ", "a "] where l.hasPrefix(p) { return String(l.dropFirst(p.count)) }
        return l
    }

    /// the little words, and the commonest verbs' forms, that make no card
    private static let little: Set<String> = Set("""
    el la los las un una unos unas lo al del de a en y e o u que se su sus mi mis tu tus me te le les nos os no si sí ya con por para sin sobre \
    entre hasta desde como cómo pero más mas muy es son era eran fue fueron ser estar está están estoy estamos estaba hay haber ha han he hemos has había qué quién quien cual \
    cuál cuando cuándo donde dónde este esta esto estos estas ese esa eso esos esas aquel aquella yo tú él ella usted ustedes nosotros ellos ellas también tan todo toda todos todas otro otra otros \
    otras nuestro nuestra nuestros nuestras cada porque pues así solo sólo bien ahora aquí ahí allí ni nada algo tiene tienen tengo hace hacer hacen va van voy ir vamos puede pueden soy eres somos \
    durante según hacia ante tras mucho mucha muchos muchas poco poca unos dos tres cuatro cinco seis siete ocho nueve diez
    """.split(separator: " ").map(String.init))

    /// The words and short lines of a Spanish text worth a flashcard, in their order: a line of 2 to 5 words whole ("se ruega
    /// silencio"), then each word that isn't a little one or a name, a noun with its article when the text gives one.
    static func pickWords(_ text: String) -> [String] {
        let stops: Set<Unicode.Scalar> = [".", "!", "?", ":", "…"], opens: Set<Unicode.Scalar> = ["¿", "¡", "\"", "«", "“"]
        func real(_ w: String) -> Bool { w.unicodeScalars.count > 2 && !little.contains(w.lowercased()) }
        var whole: [String] = [], words: [String] = []
        var seen = Set<String>()
        for line in lines(text).map(trim) where !line.isEmpty {
            let parts = line.unicodeScalars.split(whereSeparator: \.properties.isWhitespace)
            // each word, and whether a sentence starts at it
            var toks: [(word: String, first: Bool)] = []
            var start = true
            for raw in parts {
                // an address or a number is no word
                if !raw.contains(where: { $0 == "@" || $0 == "/" || ("0"..."9").contains($0) }),
                   let a = raw.firstIndex(where: \.properties.isAlphabetic), let b = raw.lastIndex(where: \.properties.isAlphabetic) {
                    let w = raw[a...b]
                    if w.allSatisfy({ $0.properties.isAlphabetic || $0 == "-" }) { toks.append((string(w), start || opens.contains(raw.first!))) }
                }
                start = stops.contains(raw.last!)
            }
            let letters = line.unicodeScalars
            let shouted = letters.contains(where: \.properties.isAlphabetic) && !letters.contains(where: \.properties.isLowercase)
            if (2...5).contains(parts.count), toks.count == parts.count, !letters.contains(","), toks.contains(where: { real($0.word) }), whole.count < linesMost,
               // (a noun and its article is a word, below)
               !(parts.count == 2 && article(toks[0].word) != nil) {
                var t = letters[...]
                while let l = t.last, l == "." || l == ":" || l == ";" { t.removeLast() }
                let kept = shouted ? string(t).lowercased() : string(t)
                if seen.insert(kept.lowercased()).inserted { whole.append(kept) }
            }
            for (k, tok) in toks.enumerated() {
                let low = tok.word.lowercased()
                let name = !tok.first && !shouted && tok.word.unicodeScalars.first!.properties.isUppercase
                if name || !real(tok.word) || !seen.insert(low).inserted { continue }
                let art = k > 0 ? article(toks[k - 1].word) : nil
                words.append(art.map { "\($0) \(low)" } ?? low)
            }
        }
        return whole + words.prefix(cardsMost - whole.count)
    }

    /// the article a card's noun gets: "un" and "una" as el and la, which say its gender
    private static func article(_ w: String) -> String? {
        switch w.lowercased() {
        case "el", "un", "al", "del": return "el"
        case "la", "una": return "la"
        case "los", "unos": return "los"
        case "las", "unas": return "las"
        default: return nil
        }
    }

    // MARK: into flashcards

    public static let deck = "From screenshots"

    /// The class's deck of words kept from pictures, the one the laptop fills (webstudy.rs `webCardsAdd`, deck "screenshots").
    public static func deckPath(folder: String) -> String { (folder.isEmpty ? "" : folder + "/") + "study/decks/screenshots.yaml" }

    /// The cards into the deck's text as it is now ("" when there is none yet), without those it has already; `text` nil: nothing to write.
    public static func add(_ cards: [Card], before: String, day: String) throws -> (text: String?, added: Int, skipped: Int) {
        let start = before.trimmed.isEmpty
            ? "id: screenshots\ntitle: From screenshots\ndescription: Words you saved from screenshots you translated.\nflip: true\ncards: []\n" : before
        var have = Set((StudyDeck.parse(start).deck?.cards ?? []).map { $0.front.trimmed.lowercased() })
        let fresh = cards.filter { have.insert($0.front.trimmed.lowercased()).inserted }
        if fresh.isEmpty { return (nil, 0, cards.count) }
        do {
            let r = try SpanishCards.addPlainCards(start, fresh.map { (front: $0.front, back: $0.back) }, tags: ["screenshot"], day: day, tight: true)
            return (r.text, fresh.count, cards.count - fresh.count)
        } catch let e as SpanishYAML.Failure { throw Failure(e.message) }
    }

    /// What adding them did, in the laptop's words.
    public static func addedWords(_ r: (text: String?, added: Int, skipped: Int), to name: String) -> String {
        if r.added == 0 { return "\(name) has \(r.skipped == 1 ? "that word" : "those words") already" }
        return "Added \(count(r.added)) to \(name) › \(deck)" + (r.skipped > 0 ? " (\(r.skipped) already there)" : "")
    }

    public static func count(_ n: Int) -> String { "\(n) card\(n == 1 ? "" : "s")" }

    /// The classes the words can go into: the Spanish ones when there are any (one: straight into it), else all of them.
    public static func spanishFirst<T>(_ all: [T], name: (T) -> String) -> [T] {
        let es = all.filter { x in ["spanish", "español", "espanol"].contains { name(x).lowercased().contains($0) } }
        return es.isEmpty ? all : es
    }
}
