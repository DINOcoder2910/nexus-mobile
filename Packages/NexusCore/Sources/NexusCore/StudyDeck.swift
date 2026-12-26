import Foundation
import NexusRust

/// A memorize deck (`<workstream>/study/decks/<id>.yaml`, nexus docs/data-format.md "Study"): its cards, the sides each way,
/// typed-answer checking (SO4 2-, SO4^2- and SO₄²⁻ all count) and the multiple-choice options. The rules are the laptop's own, in the
/// shared Rust core (nexus core/src/study/deck.rs, through core/ffi/src/study.rs); this file only carries the deck across. Pure: no
/// disk, no clock. The decks are the user's files and the iPhone and iPad only read them.
public struct StudyDeck: Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String
    /// Each card can also be asked back to front, with its own schedule.
    public let reversible: Bool
    /// A Spanish deck: one schedule per card, either side shown first, graded by yourself.
    public let flip: Bool
    public let language: String
    public let kind: String
    public let unit: String
    public let columns: [Column]
    public let groups: [Group]
    public let sources: [Source]
    public let cards: [Card]
    /// Practice classifying: items to sort into the deck's options (never in FSRS).
    public let practice: [PracticeItem]

    /// The deck in the core, which answers what a list or a session asks of it.
    let core: StudyDeckCore

    /// One item of a deck's `practice:` list (HCl → strong acid), with the rule card that explains it.
    public struct PracticeItem: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var formula: String
        public var answer: String
        public var rule: String
        /// required, common or extra.
        public var level: String
        public var note: String
    }

    public struct Column: Equatable, Sendable { public var key: String; public var label: String }
    public struct Group: Equatable, Sendable { public var id: String; public var title: String }
    public struct Source: Equatable, Sendable { public var title: String; public var url: String }

    public struct Card: Equatable, Sendable, Identifiable {
        public var id: String
        public var group: String
        /// required, common or extra.
        public var level: String
        public var fields: [String: String]
        public var front: String
        public var back: String
        public var accept: [String]
        public var acceptReverse: [String]
        /// The card's own multiple-choice options (two or more), or nil.
        public var options: [String]?
        public var note: String
        /// A rule card's members (shown under it, never asked).
        public var covers: [String]
        public var tags: [String]
        public var example: String
        public var added: String
        /// A picture card (image occlusion, made from a box of a board): the picture (a data folder path), the parts covered on
        /// it ([x, y, w, h], fractions of the picture) and the one this card asks; the others stay covered on both sides.
        public var picture: String
        public var masks: [[Double]]
        public var ask: Int?

        public init(id: String, group: String = "", level: String = "required", fields: [String: String] = [:], front: String, back: String,
                    accept: [String] = [], acceptReverse: [String] = [], options: [String]? = nil, note: String = "", covers: [String] = [],
                    tags: [String] = [], example: String = "", added: String = "", picture: String = "", masks: [[Double]] = [], ask: Int? = nil) {
            self.id = id; self.group = group; self.level = level; self.fields = fields; self.front = front; self.back = back
            self.accept = accept; self.acceptReverse = acceptReverse; self.options = options; self.note = note; self.covers = covers
            self.tags = tags; self.example = example; self.added = added
            self.picture = picture; self.masks = masks; self.ask = ask
        }
        public var isPicture: Bool { !picture.isEmpty && !masks.isEmpty }
        /// the words a picture card's back has when nothing was typed for its part
        public var bareBack: Bool { back.range(of: #"^part \d+ uncovered on the picture$"#, options: .regularExpression) != nil }
    }

    public enum Direction: String, CaseIterable, Sendable {
        case forward, reverse
        var back: Bool { self == .reverse }
    }

    public struct Parsed: Sendable {
        public var deck: StudyDeck?
        /// Why the deck could not be read ("does not parse: …", "has no cards: list").
        public var error: String?
        /// Cards left out: "card 3 (sulfate) repeats an id".
        public var problems: [String]
    }

    // MARK: reading a deck

    public static func parse(_ text: String, fileId: String = "") -> Parsed {
        let r = studyDeckRead(text: text, fileId: fileId)
        return Parsed(deck: r.deck.flatMap { d in r.core.map { StudyDeck(d, $0) } }, error: r.error, problems: r.problems)
    }

    init(_ d: StudyDeckRecord, _ core: StudyDeckCore) {
        id = d.id; title = d.title; description = d.description; reversible = d.reversible; flip = d.flip; language = d.language; kind = d.kind; unit = d.unit
        columns = d.columns.map { Column(key: $0.id, label: $0.label) }
        groups = d.groups.map { Group(id: $0.id, title: $0.label) }
        sources = d.sources.map { Source(title: $0.title, url: $0.url) }
        cards = d.cards.map { Card($0) }
        practice = d.practice.map { PracticeItem(id: $0.id, name: $0.name, formula: $0.formula, answer: $0.answer, rule: $0.rule, level: $0.level, note: $0.note) }
        self.core = core
    }

    public static func == (a: StudyDeck, b: StudyDeck) -> Bool {
        a.core === b.core || (a.id == b.id && a.title == b.title && a.description == b.description && a.reversible == b.reversible && a.flip == b.flip
            && a.language == b.language && a.kind == b.kind && a.unit == b.unit && a.columns == b.columns && a.groups == b.groups
            && a.sources == b.sources && a.cards == b.cards && a.practice == b.practice)
    }

    /// The deck's sections for its list: the deck's groups in order, then cards with no (or an unknown) group.
    public func sections() -> [(id: String, title: String, cards: [Card])] {
        core.sections().map { s in (id: s.id, title: s.title, cards: s.cards.map { cards[Int($0)] }) }
    }

    /// A list cell: the front, the back or one of the card's fields.
    public static func cell(_ card: Card, _ key: String) -> String {
        key == "$front" ? card.front : key == "$back" ? card.back : card.fields[key] ?? ""
    }

    /// The tags on the cards, most used first.
    public func tags() -> [(tag: String, n: Int)] { core.tags().map { (tag: $0.tag, n: Int($0.n)) } }

    // MARK: a card's sides

    /// A card as asked: the prompt, the answer, and what else counts when typed.
    public struct Side: Equatable, Sendable {
        public var prompt: String
        public var answer: String
        public var accept: [String]
        /// A flip deck's card shown back first.
        public var flipped = false
        init(_ s: StudySideRecord) { prompt = s.prompt; answer = s.answer; accept = s.accept; flipped = s.flipped }
    }

    /// A card in a direction. Reverse (back to front) only where the deck says reversible; its answer is the front, and its other
    /// names (fields.name, fields.other, "oxonium (hydronium)" gives both) count.
    public static func side(_ card: Card, _ dir: Direction) -> Side { Side(studySide(card: card.face, reverse: dir.back)) }

    public enum Show: String, CaseIterable, Sendable {
        case es, en, mix
        public var label: String { self == .es ? "Spanish first" : self == .en ? "English first" : "Mixed" }
    }

    /// A flip deck's card as shown: the front first, the back first, or each card one way picked by the seed. The schedule is the
    /// card's one (forward) whichever side is shown.
    public static func flipSide(_ card: Card, _ show: Show, seed: String) -> Side {
        Side(studyFlipSide(card: card.face, show: show.rawValue, seed: seed))
    }

    // MARK: multiple choice

    /// The card's own options (the right one among them), else the answers of other cards (its group's first). A list several
    /// cards share (strong acid / weak acid / strong base / weak base) keeps its order; anything else is shuffled by the seed.
    public func choices(_ card: Card, _ dir: Direction, seed: String, n: Int = 4) -> (options: [String], correct: Int) {
        let c = core.choices(card: card.id, reverse: dir.back, seed: seed, n: UInt32(clamping: n))
        return (c.options, Int(c.correct))
    }

    // MARK: typed answers

    public enum Verdict: String, Sendable {
        case right
        /// Right but for capitals in a formula.
        case `case`
        case wrong
        case empty
        init(_ v: StudyVerdict) {
            switch v { case .right: self = .right; case .`case`: self = .`case`; case .wrong: self = .wrong; case .empty: self = .empty }
        }
    }

    /// A formula answer is checked as a formula: its body and its charge must both be there (OH for OH⁻ is wrong); capitals alone wrong
    /// are `.case`. Words: case, spaces, hyphens, end punctuation and a last "ion" do not matter; sulphate = sulfate. An answer written
    /// with marks (**bold**, a date chip) is also right as the plain words it shows.
    public static func check(_ typed: String, _ answer: String, accept: [String] = []) -> Verdict {
        Verdict(studyCheck(typed: typed, answer: answer, accept: accept))
    }

    /// One token with a capital letter (element symbols, digits, brackets), maybe a charge after it ("ClO -", "SO4^2-", "OH⁻", "HCl").
    public static func looksFormula(_ s: String) -> Bool { studyLooksFormula(text: s) }
}

extension StudyDeck.Card {
    init(_ c: StudyCardRecord) {
        self.init(id: c.id, group: c.group, level: c.level, fields: c.fields, front: c.front, back: c.back, accept: c.accept, acceptReverse: c.acceptReverse,
                  options: c.options, note: c.note, covers: c.covers, tags: c.tags, example: c.example, added: c.added, picture: c.picture, masks: c.masks,
                  ask: c.ask.map(Int.init))
    }
    /// what of it decides its two sides
    var face: StudyFace {
        StudyFace(id: id, front: front, back: back, accept: accept, acceptReverse: acceptReverse, name: fields["name"], other: fields["other"])
    }
}

/// JavaScript's default string order (UTF-16 code units), which the laptop's sorts use.
func jsLess(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

extension String {
    /// JavaScript's trim(): white space and line ends at both ends.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
