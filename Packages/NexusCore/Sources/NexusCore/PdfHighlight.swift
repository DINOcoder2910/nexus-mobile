import Foundation

/// A PDF's highlight, or words picked in it, as a card sees it (the laptop's Light, nexus desktop/src/pdf/lights.ts and cards.tsx).
public struct PdfHighlight: Equatable, Sendable {
    /// a mark of Nexus's: its own id. One from another app, or a plain highlight, has none here and is known by its page and words.
    public var mark: String?
    /// from 0
    public var page: Int
    /// its upper edge on the page, in points from the page's foot
    public var top: Double
    public var quote: String
    public var note: String
    /// "#ffd54f"
    public var color: String?

    public init(mark: String? = nil, page: Int, top: Double = 0, quote: String, note: String = "", color: String? = nil) {
        self.mark = mark; self.page = page; self.top = top; self.quote = quote; self.note = note; self.color = color
    }

    /// The card made from it: by the mark it remembers (while its words are still the same), else by its page and words.
    public func card(in cards: [CardNote]) -> CardNote? {
        let here = cards.filter { $0.page == page + 1 }
        if let mark {
            for c in here where c.mark == mark {
                let q = BoardCards.quoteOf(c.text)
                if quote.isEmpty || q.isEmpty || BoardCards.sameWords(q, quote) { return c }
            }
        }
        return here.first { BoardCards.sameWords(BoardCards.quoteOf($0.text), quote) }
    }

    /// What its card is made of. `source`: the PDF's path in the data folder; outside it (nil) the card keeps the name and page in words.
    public func make(source: String?, name: String) -> CardDrag.Make {
        let words = BoardCards.words(quote: quote, note: note), color = CardColor.nearest(self.color)?.rawValue, title = BoardCards.shortTitle(quote)
        if let source { return CardDrag.Make(title: title, text: words, color: color, source: source, page: page + 1, mark: mark) }
        let from = "From \(name), page \(page + 1)"
        return CardDrag.Make(title: title, text: words.isEmpty ? from : words + "\n\n" + from, color: color)
    }

    /// Page by page and down each page, the order their cards are made and put in.
    public static func inOrder(_ all: [PdfHighlight]) -> [PdfHighlight] {
        all.sorted { $0.page != $1.page ? $0.page < $1.page : $0.top > $1.top }
    }

    /// Where words stand in a page's text (UTF-16, for PDFKit), whatever its line breaks, spaces and capitals; nil when they aren't there.
    public static func range(of quote: String, in text: String) -> NSRange? {
        let want = bare(quote).map(\.0)
        let all = bare(text)
        guard !want.isEmpty, all.count >= want.count else { return nil }
        for i in 0...(all.count - want.count) where all[i].0 == want[0] {
            var k = 1
            while k < want.count, all[i + k].0 == want[k] { k += 1 }
            guard k == want.count else { continue }
            let last = all[i + k - 1]
            return NSRange(location: all[i].1, length: last.1 + last.2 - all[i].1)
        }
        return nil
    }

    /// each letter in small, without spaces and soft hyphens, with its place and length in UTF-16
    private static func bare(_ s: String) -> [(Unicode.Scalar, Int, Int)] {
        var out: [(Unicode.Scalar, Int, Int)] = []
        var at = 0
        for u in s.unicodeScalars {
            let n = u.value > 0xFFFF ? 2 : 1
            if u.value != 0xAD, !CharacterSet.whitespacesAndNewlines.contains(u) {
                for l in u.properties.lowercaseMapping.unicodeScalars { out.append((l, at, n)) }
            }
            at += n
        }
        return out
    }
}
