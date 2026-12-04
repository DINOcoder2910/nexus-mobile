import Foundation

/// The words inside PDFs, for Search boards (the laptop's desktop/backend/src/pdftext.rs and find.rs): each PDF's words page by
/// page as read once (PDFKit, in the app), kept by the file's size and time; a search finds the PDFs holding every word typed
/// (at the start of a word; case and accents don't matter), each at the first page holding them all, with the line there.
public enum PdfFind {
    /// A PDF's words as read, kept in the app's caches (one file per PDF).
    public struct Kept: Codable, Sendable {
        public var path: String
        public var size: Int64
        public var time: Double
        public var pages: [String]
        public init(path: String, size: Int64, time: Double, pages: [String]) { self.path = path; self.size = size; self.time = time; self.pages = pages }
    }

    /// A PDF ready to search: its pages' words folded.
    public struct Doc: Sendable {
        public let path: String
        public let pages: [String]
        public init(path: String, pages: [String]) { self.path = path; self.pages = pages.map(PdfFind.fold) }
    }

    /// A PDF found: its path, the page (from 0) and how well it matched.
    public struct Hit: Sendable, Equatable, Identifiable {
        public let path: String
        public let page: Int
        public let score: Int
        public var id: String { path }
        public init(path: String, page: Int, score: Int) { self.path = path; self.page = page; self.score = score }
    }

    /// At most this many pages and this much text of a PDF are kept.
    public static let maxPages = 3000
    public static let maxText = 4_000_000

    public static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// The words typed, folded (anything not a letter or digit splits).
    public static func words(_ q: String) -> [String] {
        fold(q).split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    /// How often `w` starts a word in `hay` (up to `cap`).
    static func starts(_ w: String, in hay: String, cap: Int = 50) -> Int {
        var n = 0
        var from = hay.startIndex
        while n < cap, let r = hay.range(of: w, range: from..<hay.endIndex) {
            var atStart = r.lowerBound == hay.startIndex
            if !atStart {
                let c = hay[hay.index(before: r.lowerBound)]
                atStart = !(c.isLetter || c.isNumber)
            }
            if atStart { n += 1 }
            from = r.upperBound
        }
        return n
    }

    /// The PDFs holding every word (in any of their pages), best first: one page holding them all before words spread over
    /// pages, then more of the words, then the path. `skip`: PDFs found by their names already.
    public static func search(_ q: String, in docs: [Doc], skip: Set<String> = [], limit: Int = 12) -> [Hit] {
        let ws = words(q)
        guard !ws.isEmpty else { return [] }
        var hits: [Hit] = []
        for d in docs where !skip.contains(d.path) {
            var counts = [Int](repeating: 0, count: ws.count)
            var together: Int?
            var firstOfFirst: Int?
            for (k, p) in d.pages.enumerated() {
                let c = ws.map { starts($0, in: p, cap: 10) }
                for i in c.indices { counts[i] += c[i] }
                if together == nil, c.allSatisfy({ $0 > 0 }) { together = k }
                if firstOfFirst == nil, c[0] > 0 { firstOfFirst = k }
            }
            guard counts.allSatisfy({ $0 > 0 }) else { continue }
            let score = (together != nil ? 100 : 0) + counts.reduce(0) { $0 + min($1, 6) }
            hits.append(Hit(path: d.path, page: together ?? firstOfFirst ?? 0, score: score))
        }
        return Array(hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.path < $1.path }.prefix(limit))
    }

    /// The line around the first word found on a page as written (about `width` characters), on one line.
    public static func snippet(_ page: String, words ws: [String], width: Int = 140) -> String {
        let flat = page.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard let w = ws.first, let r = flat.range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(flat.prefix(width)) }
        let before = flat.distance(from: flat.startIndex, to: r.lowerBound)
        let start = flat.index(flat.startIndex, offsetBy: max(0, before - width / 3))
        let end = flat.index(start, offsetBy: width, limitedBy: flat.endIndex) ?? flat.endIndex
        return (start > flat.startIndex ? "…" : "") + String(flat[start..<end]) + (end < flat.endIndex ? "…" : "")
    }

    /// The kept file's name for a PDF: a short key made from its path (FNV-1a, the laptop's too).
    public static func keepName(_ path: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in path.utf8 { h ^= UInt64(b); h = h &* 0x0100_0000_01b3 }
        return String(format: "%016llx", h) + ".json"
    }
}
