import Foundation

/// Adding a card to a Spanish deck (Add to vocab on a word, the tutor's card offers, Add a card): Claude's draft, the card rules checked
/// (shown, never enforced), and the deck file with one more card at the end of `cards:`, its comments and other cards left as they were.
/// A port of the laptop's spanishcore.js draftCard, cardWarnings, cardId and addCardText.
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

    public static func cardId(_ front: String, taken: [String] = []) -> String {
        var base = JS.replace(article, JS.strip(front).lowercased(), "", ci: true)
        base = JS.replace("[^a-z0-9]+", base, "-")
        base = JS.replace("^-+|-+$", base, "")
        base = String(base.prefix(40))
        if base.isEmpty { base = "card" }
        let set = Set(taken)
        var id = base, n = 2
        while set.contains(id) { id = "\(base)-\(n)"; n += 1 }
        return id
    }

    /// The deck file with one more card at the end of `cards:`; the file's comments, settings and other cards stay as they were.
    /// Throws when the deck does not parse (nothing is written then).
    /// A picture card (made from a board, as the laptop's boardPictureCards writes it) adds `from`, `picture`, `masks` (fractions of
    /// the picture, on one line) and `ask`.
    public struct Picture: Sendable {
        public var from: String
        public var picture: String
        public var masks: [[Double]]
        public var ask: Int
        public init(from: String, picture: String, masks: [[Double]], ask: Int) { self.from = from; self.picture = picture; self.masks = masks; self.ask = ask }
    }
    /// A number as the laptop writes it: at most 4 decimals, no trailing zeros ("0.25", "1", "0.3333").
    static func num(_ x: Double) -> String {
        var s = String(format: "%.4f", (x * 10000).rounded() / 10000)
        while s.contains("."), s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// `plainTags` keeps the tags as given (a class's cards: its unit), not as a Spanish card's grammar and skills; `from` says where
    /// a card was made (a class's page), as the laptop's add_card_text.
    public static func addCardText(_ text: String, front: String, back: String, tags: [String] = [], example: String = "", day: String? = nil,
                                   picture: Picture? = nil, plainTags: Bool = false, from: String = "") throws -> (text: String, id: String) {
        let src = text.isEmpty ? "cards: []\n" : text
        let parsed = try YValue.parse(src)
        let taken = (parsed["cards"]?.list ?? []).map { $0["id"]?.str ?? "" }
        let id = cardId(front, taken: taken)
        var seen = Set<String>()
        let clean = tags.map { plainTags ? $0.trimmed : Spanish.cleanTag($0) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        var fields: [String] = ["id: \(SpanishYAML.scalar(id))", "front: \(SpanishYAML.scalar(front.trimmed))", "back: \(SpanishYAML.scalar(back.trimmed))"]
        if !clean.isEmpty { fields.append("tags: [ \(clean.map(SpanishYAML.scalar).joined(separator: ", ")) ]") }
        if !example.trimmed.isEmpty { fields.append("example: \(SpanishYAML.scalar(example.trimmed))") }
        if picture == nil, !from.trimmed.isEmpty { fields.append("from: \(SpanishYAML.scalar(from.trimmed))") }
        if let p = picture {
            if !p.from.isEmpty { fields.append("from: \(SpanishYAML.scalar(p.from))") }
            fields.append("picture: \(SpanishYAML.scalar(p.picture))")
            var boxes: [String] = []
            for m in p.masks {
                let nums: [String] = m.map(num)
                boxes.append("[\(nums.joined(separator: ", "))]")
            }
            fields.append("masks: [\(boxes.joined(separator: ", "))]")
            fields.append("ask: \(p.ask)")
        }
        if let day, !day.isEmpty { fields.append("added: \(SpanishYAML.scalar(day))") }

        let out = try insert(src, [fields])
        // the result must read back with the new card in it
        guard StudyDeck.parse(out).deck?.cards.contains(where: { $0.id == id }) == true else {
            throw SpanishYAML.Failure(message: "the card could not be put in its cards: list")
        }
        return (out, id)
    }

    /// Many plain cards at once (a Quizlet set copied in, Dec 21 2026): the same lines `addCardText` writes for each, with tags as
    /// given, but the deck read once and the cards put in together, so a set of a thousand terms doesn't read the file a thousand times.
    /// `tight`: the tags without a space inside the brackets, as the laptop's Rust writes them.
    public static func addPlainCards(_ text: String, _ cards: [(front: String, back: String)], tags: [String] = [], from: String = "", day: String? = nil, tight: Bool = false) throws -> (text: String, ids: [String]) {
        if cards.isEmpty { return (text, []) }
        let src = text.isEmpty ? "cards: []\n" : text
        let parsed = try YValue.parse(src)
        var taken = (parsed["cards"]?.list ?? []).map { $0["id"]?.str ?? "" }
        var seen = Set<String>()
        let clean = tags.map(\.trimmed).filter { !$0.isEmpty && seen.insert($0).inserted }
        var blocks: [[String]] = []
        var ids: [String] = []
        for c in cards {
            let id = cardId(c.front, taken: taken)
            taken.append(id)
            ids.append(id)
            var fields: [String] = ["id: \(SpanishYAML.scalar(id))", "front: \(SpanishYAML.scalar(c.front.trimmed))", "back: \(SpanishYAML.scalar(c.back.trimmed))"]
            if !clean.isEmpty {
                let list = clean.map(SpanishYAML.scalar).joined(separator: ", ")
                fields.append(tight ? "tags: [\(list)]" : "tags: [ \(list) ]")
            }
            if !from.trimmed.isEmpty { fields.append("from: \(SpanishYAML.scalar(from.trimmed))") }
            if let day, !day.isEmpty { fields.append("added: \(SpanishYAML.scalar(day))") }
            blocks.append(fields)
        }
        let out = try insert(src, blocks)
        // the result must read back with every new card in it
        let back = Set((StudyDeck.parse(out).deck?.cards ?? []).map(\.id))
        guard ids.allSatisfy(back.contains) else {
            throw SpanishYAML.Failure(message: "the cards could not be put in its cards: list")
        }
        return (out, ids)
    }

    /// The deck's text with `cards` (each a card's fields, `id:` first) at the end of its `cards:` list.
    static func insert(_ src: String, _ cards: [[String]]) throws -> String {
        var lines = src.components(separatedBy: "\n")
        let endsWithNewline = lines.last == ""
        if endsWithNewline { lines.removeLast() }
        func card(_ indent: String) -> [String] {
            cards.flatMap { fields in [indent + "- " + fields[0]] + fields.dropFirst().map { indent + "  " + $0 } }
        }
        if let k = lines.firstIndex(where: { JS.test(#"^cards:\s*(\[\s*\])?\s*(#.*)?$"#, $0) }) {
            let flowEmpty = JS.test(#"^cards:\s*\[\s*\]"#, lines[k])
            if flowEmpty {
                lines[k] = "cards:"
                lines.insert(contentsOf: card("  "), at: k + 1)
            } else {
                // the block under cards: runs while lines are indented, list items, comments or blank
                var end = k + 1, indent: String?
                while end < lines.count {
                    let l = lines[end]
                    if l.trimmed.isEmpty || l.hasPrefix(" ") || l.hasPrefix("-") || l.hasPrefix("#") || l.hasPrefix("\t") {
                        if indent == nil, let m = JS.match(#"^(\s*)- "#, l) { indent = m[1] }
                        end += 1
                    } else { break }
                }
                // after the last card, before any blank lines or comments that close the block
                var at = end
                while at > k + 1, lines[at - 1].trimmed.isEmpty || lines[at - 1].hasPrefix("#") { at -= 1 }
                lines.insert(contentsOf: card(indent ?? "  "), at: at)
            }
        } else if JS.test(#"^cards:"#, src) || lines.contains(where: { $0.hasPrefix("cards:") }) {
            // cards written as a flow list with cards in it: not changed by hand here
            throw SpanishYAML.Failure(message: "its cards are written on one line ([ … ]); add this card on the laptop")
        } else {
            lines.append("cards:")
            lines += card("  ")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
