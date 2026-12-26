import Foundation

/// Adding a card to a Spanish deck (Add to vocab on a word, the tutor's card offers, Add a card): Claude's draft, the card rules checked
/// (shown, never enforced), and the deck file with one more card at the end of `cards:`, its comments and other cards left as they were.
/// What a card offers and warns of is as the laptop's screens say it (spanishcore.js draftCard, cardWarnings); writing one is its Rust (SpanishRules).
public enum SpanishCards {
    public struct Draft: Equatable, Sendable {
        public var front: String
        public var back: String
        public var deck: String
        public var tags: [String]
        public var example: String
        public init(front: String = "", back: String = "", deck: String = "es-nucleo", tags: [String] = [], example: String = "") {
            self.front = front; self.back = back; self.deck = deck; self.tags = tags; self.example = example
        }
    }

    static let article = #"^(el|la|los|las|un|una|unos|unas)\s"#

    /// A draft from a checked word ({ word, lemma, form, meaning }): a noun gets its article from the form Claude gave
    /// ("feminine singular noun"); the base form is singular (la maleta for "maletas"), only a word with no base form keeps its number.
    public static func draft(word: String, lemma: String = "", form: String = "", meaning: String = "", example: String = "", deck: String = "es-nucleo") -> Draft {
        let f = form.lowercased()
        var front = (lemma.isEmpty ? word : lemma).trimmed
        var tags: [String] = []
        if JS.test(#"\bnoun|sustantivo"#, f) {
            tags.append("pos::sustantivo")
            if !JS.test(article, front, ci: true) {
                let fem = JS.test("feminine|femenin", f), pl = lemma.isEmpty && JS.test("plural", f)
                if fem || JS.test("masculine|masculin", f) { front = (fem ? (pl ? "las " : "la ") : (pl ? "los " : "el ")) + front }
            }
        } else if JS.test(#"\bverb|verbo|infinitive"#, f) { tags.append("pos::verbo") }
        else if JS.test("adjective|adjetivo", f) { tags.append("pos::adjetivo") }
        else if JS.test("adverb", f) { tags.append("pos::adverbio") }
        else if JS.test("connector|conjunction", f) { tags.append("pos::conector") }
        return Draft(front: front, back: meaning.trimmed, deck: deck, tags: tags, example: example.trimmed)
    }

    /// A card already in a deck, for the "already a card" rule.
    public struct Existing: Equatable, Sendable {
        public var front, back, deck: String
        public init(front: String, back: String, deck: String) { self.front = front; self.back = back; self.deck = deck }
    }

    /// What breaks the card rules (shown, never enforced: the user decides).
    public static func warnings(front: String, back: String, tags: [String], existing: [Existing] = []) -> [String] {
        var out: [String] = []
        let f = front.trimmed, b = back.trimmed
        if f.isEmpty || b.isEmpty { out.append("A card needs both sides.") }
        if tags.contains("pos::sustantivo") && !f.isEmpty && !JS.test(article, f, ci: true) { out.append("Nouns carry their article (el, la, los, las).") }
        if JS.test("[,;/]", f) && JS.split("[,;/]", f).count > 2 { out.append("One thing per card: this looks like a list.") }
        func bare(_ s: String) -> String { JS.replace(article, JS.strip(s).lowercased(), "", ci: true).trimmed }
        let key = bare(f)
        if !f.isEmpty, let dup = existing.first(where: { bare($0.front) == key }) {
            out.append("Already a card\(dup.deck.isEmpty ? "" : " in " + dup.deck): \(dup.front) = \(dup.back).")
        }
        return out
    }

    /// A picture card's extra keys (boardPictureCards): the board and block it came from, the picture, its covered parts and the one asked.
    public struct Picture: Sendable {
        public var from: String
        public var picture: String
        public var masks: [[Double]]
        public var ask: Int
        public init(from: String, picture: String, masks: [[Double]], ask: Int) { self.from = from; self.picture = picture; self.masks = masks; self.ask = ask }
    }

    private static func add(_ text: String, _ cards: [JSONValue], spanish: Bool, day: String?) throws -> (text: String, ids: [String]) {
        let r = try SpanishRules.attempt("addCards", .object([("text", .string(text)), ("cards", .array(cards)), ("spanish", .bool(spanish)), ("day", .string(day ?? ""))]))
        return (r.said("text"), r.saidAll("ids"))
    }

    /// A deck's file with one more card at the end of its `cards:`: its comments and other cards stay. A Spanish deck's tags are its grammar
    /// and skills (any other goes); `plainTags` keeps them as they are. Throws when the deck does not parse.
    public static func addCardText(_ text: String, front: String, back: String, tags: [String] = [], example: String = "", day: String? = nil,
                                   picture: Picture? = nil, plainTags: Bool = false, from: String = "") throws -> (text: String, id: String) {
        var c: [(String, JSONValue)] = [("front", .string(front)), ("back", .string(back)), ("tags", .texts(tags)), ("example", .string(example)), ("from", .string(picture?.from ?? from))]
        if let p = picture {
            let short = { (x: Double) in JSONValue.number((x * 10000).rounded() / 10000) }
            c += [("picture", .string(p.picture)), ("masks", .array(p.masks.map { .array($0.map(short)) })), ("ask", .int(p.ask))]
        }
        let r = try add(text, [.object(c)], spanish: !plainTags, day: day)
        return (r.text, r.ids.first ?? "")
    }

    /// The same for many plain cards at once (a Quizlet set, a screenshot's words).
    public static func addPlainCards(_ text: String, _ cards: [(front: String, back: String)], tags: [String] = [], from: String = "", day: String? = nil) throws -> (text: String, ids: [String]) {
        if cards.isEmpty { return (text, []) }
        return try add(text, cards.map { .object([("front", .string($0.front)), ("back", .string($0.back)), ("tags", .texts(tags)), ("from", .string(from))]) }, spanish: false, day: day)
    }
}
