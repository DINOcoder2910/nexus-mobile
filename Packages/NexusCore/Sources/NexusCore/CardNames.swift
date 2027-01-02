import Foundation

/// A card, or a topic's page, by the id its chip keeps (backend `cardNames`): what @ finds and what a chip says.
public struct CardName: Equatable, Identifiable, Sendable {
    public let id: String, title: String
    public let tags: [String]
    /// when its file last changed, in milliseconds
    public let at: Double
    public let page: Bool
    public let path: String?
    let low: String

    public init(id: String, title: String, tags: [String] = [], at: Double = 0, page: Bool = false, path: String? = nil) {
        self.id = id; self.title = title; self.tags = tags; self.at = at; self.page = page; self.path = path
        low = CardNames.fold(title)
    }
    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, !id.isEmpty else { return nil }
        self.init(id: id, title: v["title"]?.string ?? "", tags: (v["tags"]?.array ?? []).compactMap(\.string), at: v["at"]?.number ?? 0,
                  page: v["page"]?.bool == true, path: v["path"]?.string)
    }
}

/// Finding a card for @ (nexus desktop/src/brain/names.ts), and the links to cards in a note's words.
public enum CardNames {
    public static func list(_ v: JSONValue) -> [CardName] { (v["cards"]?.array ?? []).compactMap(CardName.init) }

    /// without its accents
    static func bare(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in s.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch c.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            default: out.append(c)
            }
        }
        return String(out)
    }
    /// Letters alone, for finding: "Átomo" is found by "atomo".
    public static func fold(_ s: String) -> String { bare(s).lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    /// `q` stands in it as a word (or words) of its own: "le" in "le chatelier", not in "leaching"
    private static func wholeWord(_ low: String, _ q: String) -> Bool {
        guard !q.isEmpty else { return false }
        var from = low.startIndex
        while let r = low.range(of: q, options: .literal, range: from..<low.endIndex) {
            let before = r.lowerBound > low.startIndex ? low[low.index(before: r.lowerBound)] : " "
            let after = r.upperBound < low.endIndex ? low[r.upperBound] : " "
            if !(before.isLetter || before.isNumber), !(after.isLetter || after.isNumber) { return true }
            from = low.index(after: r.lowerBound)
        }
        return false
    }
    /// How well a card's title fits the words typed (both folded); 0: not at all.
    public static func fits(_ low: String, _ q: String) -> Int {
        if low == q { return 6 }
        if wholeWord(low, q) { return 5 }
        if low.hasPrefix(q) { return 4 }
        if low.contains(" \(q)") { return 3 }
        let words = q.split(whereSeparator: \.isWhitespace), has = " \(low)"
        if words.allSatisfy({ has.contains(" \($0)") }) { return 2 }
        return q.utf16.count > 1 && words.allSatisfy { low.contains($0) } ? 1 : 0
    }
    /// The cards that fit, best first; nothing typed: those last changed or mentioned (`mentioned`: when, in milliseconds, by id).
    public static func find(_ typed: String, in list: [CardName], mentioned: [String: Double] = [:]) -> [CardName] {
        let q = fold(typed)
        let hits = list.compactMap { c -> (c: CardName, s: Int, at: Double)? in
            if c.page && c.tags.isEmpty { return nil }
            let s = q.isEmpty ? 1 : fits(c.low, q)
            return s > 0 ? (c, s, q.isEmpty ? max(c.at, mentioned[c.id] ?? 0) : c.at) : nil
        }
        let sorted = hits.enumerated().sorted { a, b in
            a.element.s != b.element.s ? a.element.s > b.element.s : a.element.at != b.element.at ? a.element.at > b.element.at : a.offset < b.offset
        }
        return sorted.prefix(q.isEmpty ? 4 : 6).map(\.element.c)
    }

    private static let sentence = try! NSRegularExpression(pattern: #"[.,;:!](\s|$)"#)
    private static let time = try! NSRegularExpression(pattern: #"^\d{1,2}([:.]\d\d)?\s?[ap]\.?m\.?$"#, options: .caseInsensitive)
    private static func hits(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// Can these words after @ be a new card's title? (Not a time, "@5pm", nor a sentence he goes on writing.)
    public static func newCardOk(_ typed: String) -> Bool {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.utf16.count > 1 && t.contains(where: \.isLetter) && !hits(sentence, t) && !hits(time, t)
    }
}

extension CardNames {
    private static let leads: [(NSRegularExpression, String)] = [
        (#"^(?:>\s*)+"#, ""), (#"^#{1,6}\s+"#, ""), (#"^(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?"#, "• "), (#"!\[[^\]]*\]\([^)]*\)"#, ""),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
    private static let empty = try! NSRegularExpression(pattern: #"^(?:[-*_]{3,}|```.*|\$\$|\|?[\s:|-]+\|?)$"#)

    /// A card's first lines for a small look at it, without the marks of headings, lists and boxes, its pictures, or a heading that is
    /// only its title again (nexus desktop/src/brain/quicklook.tsx firstLines).
    public static func firstLines(_ text: String, title: String, most: Int = 5) -> [String] {
        var out: [String] = []
        for raw in text.components(separatedBy: "\n") {
            var l = raw.trimmingCharacters(in: .whitespaces)
            for (lead, with) in leads { l = lead.stringByReplacingMatches(in: l, range: NSRange(l.startIndex..., in: l), withTemplate: with) }
            l = l.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || empty.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) != nil || (out.isEmpty && l == title) { continue }
            out.append(l)
            if out.count == most { break }
        }
        return out
    }
}

/// `[Title](nexus-card:<id>)` in a note's words. The title there is the one the card had when it was mentioned.
public struct CardLink: Equatable {
    public let title: String, id: String
    public let range: Range<String.Index>

    // (the id as it is or percent-encoded; a path with spaces or brackets is an id too, and a link may carry a "title" after it)
    private static let shape = try! NSRegularExpression(
        pattern: #"\[((?:\\.|[^\\\[\]\n]|\[[^\[\]\n]*\])*)\]\(\s*<?nexus-card:/*((?:\\.|[^()<>\\\n]|\([^()\n]*\))+?)>?(?:\s+"[^"\n]*")?\s*\)"#)
    private static let plainId = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789;,/?:@&=+$-_.!~*'#")

    /// The words that mention a card.
    public static func make(_ title: String, id: String) -> String {
        "[\(escaped(title))](nexus-card:\(id.addingPercentEncoding(withAllowedCharacters: plainId) ?? id))"
    }
    static func escaped(_ s: String) -> String {
        var out = ""
        for c in s.unicodeScalars {
            if c == "[" || c == "]" || c == "\\" { out += "\\" }
            if c == "\n" || c == "\r" { out += " " } else { out.unicodeScalars.append(c) }
        }
        return out
    }
    private static func unescaped(_ s: Substring) -> String {
        var out = "", after = false
        for c in s {
            if after { if !(c.isASCII && (c.isPunctuation || c.isSymbol)) { out += "\\" }; out.append(c); after = false } else if c == "\\" { after = true } else { out.append(c) }
        }
        return after ? out + "\\" : out
    }
    /// An id as a chip or a link holds it, percent-encoded or not.
    public static func id(_ ref: String) -> String { ref.removingPercentEncoding ?? ref }

    /// Every link to a card, in order.
    public static func all(in words: String) -> [CardLink] {
        guard words.contains("nexus-card:") else { return [] }
        return shape.matches(in: words, range: NSRange(words.startIndex..., in: words)).compactMap { m in
            guard let range = Range(m.range, in: words), let t = Range(m.range(at: 1), in: words), let i = Range(m.range(at: 2), in: words) else { return nil }
            return CardLink(title: unescaped(words[t]), id: id(words[i].trimmingCharacters(in: .whitespaces)), range: range)
        }
    }
    /// The words with each link made again by `with` (nil leaves one as it is): for a title that changed, or a card not made after all.
    public static func rewrite(_ words: String, _ with: (CardLink) -> String?) -> String {
        var out = words
        for l in all(in: words).reversed() { if let to = with(l) { out.replaceSubrange(l.range, with: to) } }
        return out
    }
    /// The words with every link saying its card's title as it is now (nil: not known, left as it is).
    public static func retitled(_ words: String, _ title: (String) -> String?) -> String {
        rewrite(words) { l in title(l.id).flatMap { $0 == l.title ? nil : make($0, id: l.id) } }
    }
}
