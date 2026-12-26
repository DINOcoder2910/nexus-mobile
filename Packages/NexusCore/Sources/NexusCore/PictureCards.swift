import Foundation

/// Picture cards (image occlusion) made from a box of a board, as the laptop's `boardPictureCards` (nexus
/// desktop/backend/src/boardstudy.rs) writes them: one card per covered part, every card covering all the parts and asking one;
/// its front and back are words too ("<name> · part 2 of 5", the typed answer or "part 2 uncovered on the picture").
public enum PictureCards {
    public struct Part: Equatable, Sendable {
        /// x, y, w, h: fractions of the picture
        public var box: [Double]
        public var answer: String
        public init(box: [Double], answer: String = "") { self.box = box; self.answer = answer }
    }

    /// a fraction kept to 4 decimals, within 0...1
    static func clamp(_ x: Double) -> Double {
        let r: Double = (x * 10000).rounded() / 10000
        return Swift.min(1, Swift.max(0, r))
    }

    /// The deck file with the cards added at the end of its `cards:` (the rest kept as it was), and their ids.
    public static func add(_ text: String, title: String, picture: String, from: String, parts: [Part], day: String) throws -> (text: String, ids: [String]) {
        var kept: [Part] = []
        for p in parts {
            let box: [Double] = p.box.map(Self.clamp)
            if box.count == 4, box[2] > 0, box[3] > 0 { kept.append(Part(box: box, answer: p.answer.trimmed)) }
        }
        guard !kept.isEmpty else { throw PictureCardsError("Cover at least one part of the picture") }
        let name = title.trimmed.isEmpty ? "Picture" : String(title.trimmed.prefix(80))
        let masks: [[Double]] = kept.map { (p: Part) -> [Double] in p.box }
        var out = text, ids: [String] = []
        for (i, p) in kept.enumerated() {
            let back = p.answer.isEmpty ? "part \(i + 1) uncovered on the picture" : p.answer
            let r = try SpanishCards.addCardText(out, front: "\(name) · part \(i + 1) of \(kept.count)", back: back, day: day,
                                                 picture: .init(from: from, picture: picture, masks: masks, ask: i))
            out = r.text
            ids.append(r.id)
        }
        return (out, ids)
    }

    // MARK: which deck

    /// A deck cards can go to: its path and the subject (workstream id) whose Study folder holds it.
    public struct DeckChoice: Equatable, Sendable {
        public var path: String
        public var subject: String
        public init(path: String, subject: String) { self.path = path; self.subject = subject }
    }

    /// The deck to offer first for cards made on a board of `subject` (the laptop's rule, round 1 of Dec 7): the last deck used when
    /// it is in that subject, else the subject's first deck, else nil (the sheet then offers a new deck named for the subject). A
    /// board in no subject takes the last deck used, else the first deck.
    public static func pickDeck(_ decks: [DeckChoice], subject: String?, last: String) -> String? {
        guard let subject, !subject.isEmpty else {
            if let l = decks.first(where: { $0.path == last }) { return l.path }
            return decks.first?.path
        }
        var own: [DeckChoice] = []
        for d in decks where d.subject == subject { own.append(d) }
        if let l = own.first(where: { $0.path == last }) { return l.path }
        return own.first?.path
    }

    /// Where a new deck named for a subject goes: `<folder>/study/decks/<name as a file name>.yaml`, a number added while taken.
    public static func newDeckPath(folder: String, name: String, exists: (String) -> Bool) -> String {
        let base: String = folder + "/study/decks/" + fileName(name)
        var path: String = base + ".yaml"
        var n = 2
        while exists(path) {
            path = "\(base)-\(n).yaml"
            n += 1
        }
        return path
    }

    /// A new deck's file before its first card: its title and no cards (the cards go in with `add`).
    public static func newDeckText(title: String) -> String {
        SpanishRules.yamlText(.object([("title", .string(title.trimmed)), ("cards", .array([]))]))
    }

    /// "Chemistry HL" -> "chemistry-hl": lower case letters and digits (accents dropped), a dash for anything else.
    static func fileName(_ name: String) -> String {
        var out = ""
        var dash = false
        for ch in name.folding(options: .diacriticInsensitive, locale: nil).lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                out.append(ch)
                dash = false
            } else if !out.isEmpty && !dash {
                out.append("-")
                dash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "cards" : out
    }
}

public struct PictureCardsError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
