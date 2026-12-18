import Foundation

/// Claude's replies cut into blocks (the laptop's Md.tsx mdBlocks, read the same way): paragraphs, headings, bullet and numbered
/// lists (one level in), tables, quotes and rules, read line by line, so a sentence followed by a table or a list with no blank
/// line between them is still both. Inline marks (**bold**, *italic*, `code`) stay in the strings for the view's AttributedString.
/// Dec 16 2026: the Spanish tutor's tables showed as rows of pipes.
public enum MarkdownBlocks {
    public struct Item: Equatable, Sendable {
        public var text: String
        public var sub: Bool
        public init(text: String, sub: Bool) { self.text = text; self.sub = sub }
    }
    public enum Align: Equatable, Sendable { case leading, trailing, center, plain }
    public enum Block: Equatable, Sendable {
        case paragraph([String])
        case heading(level: Int, text: String)
        case list(ordered: Bool, start: Int, items: [Item])
        case table(head: [String], align: [Align], rows: [[String]])
        case quote(String)
        case rule
    }

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let bullet = re(#"^(\s*)[-*•+]\s+(.*)$"#)
    private static let number = re(#"^(\s*)(\d+)[.)]\s+(.*)$"#)
    private static let ruleRe = re(#"^\s*(-{3,}|\*{3,}|_{3,})\s*$"#)
    private static let headRe = re(#"^\s*(#{1,6})\s+(.*?)\s*#*\s*$"#)
    private static let sep = re(#"^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$"#)
    private static let pipedRe = re(#"^\s*\|.*\|\s*$"#)
    private static let quoteRe = re(#"^\s*>"#)

    /// the groups of a whole-line match, or nil ("" for a group that took nothing)
    private static func match(_ r: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let g = m.range(at: i)
            return g.location == NSNotFound ? "" : ns.substring(with: g)
        }
    }
    private static func test(_ r: NSRegularExpression, _ s: String) -> Bool { match(r, s) != nil }
    private static func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    /// a table row's cells: the outer pipes dropped, `\|` kept as a pipe inside a cell
    public static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var out: [String] = [], cur = "", prev: Character = " "
        for c in t {
            if c == "|" && prev != "\\" { out.append(cur); cur = "" } else { cur.append(c) }
            prev = c
        }
        out.append(cur)
        return out.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "|") }
    }

    private static func align(_ cell: String) -> Align {
        let l = cell.hasPrefix(":"), r = cell.hasSuffix(":")
        return l && r ? .center : r ? .trailing : l ? .leading : .plain
    }

    public static func parse(_ text: String) -> [Block] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        var out: [Block] = []
        var i = 0
        var broke = true
        func line(_ k: Int) -> String { k < lines.count ? lines[k] : "" }
        while i < lines.count {
            let l = line(i)
            if blank(l) { broke = true; i += 1; continue }
            let next = line(i + 1)
            // a table: a header row with a |---| line under it, or a run of two or more |rows| (some replies leave the line out)
            if l.contains("|") && test(sep, next) && !test(sep, l) {
                let head = cells(l)
                let al = cells(next).map(align)
                var rows: [[String]] = []
                i += 2
                while i < lines.count && line(i).contains("|") && !blank(line(i)) {
                    if !test(sep, line(i)) { rows.append(cells(line(i))) }
                    i += 1
                }
                out.append(.table(head: head, align: al, rows: rows)); broke = true; continue
            }
            if test(pipedRe, l) && test(pipedRe, next) {
                var rows: [[String]] = []
                while i < lines.count && test(pipedRe, line(i)) {
                    if !test(sep, line(i)) { rows.append(cells(line(i))) }
                    i += 1
                }
                out.append(.table(head: rows.first ?? [], align: [], rows: Array(rows.dropFirst()))); broke = true; continue
            }
            if let h = match(headRe, l) { out.append(.heading(level: h[1].count, text: h[2])); broke = true; i += 1; continue }
            if test(ruleRe, l) { out.append(.rule); broke = true; i += 1; continue }
            if test(quoteRe, l) {
                var q: [String] = []
                while i < lines.count && test(quoteRe, line(i)) {
                    q.append(line(i).replacingOccurrences(of: #"^\s*>\s?"#, with: "", options: .regularExpression))
                    i += 1
                }
                out.append(.quote(q.joined(separator: "\n"))); broke = true; continue
            }
            let b = match(bullet, l), n = match(number, l)
            if b != nil || n != nil {
                let ordered = b == nil
                let base = (b ?? n ?? [""])[1].count
                var items: [Item] = []
                while i < lines.count {
                    let x = line(i)
                    if let bb = match(bullet, x) { items.append(Item(text: bb[2], sub: bb[1].count > base + 1)); i += 1; continue }
                    if let nn = match(number, x) { items.append(Item(text: nn[3], sub: nn[1].count > base + 1)); i += 1; continue }
                    // a line indented under an item carries on that item; a blank line ends the list unless the same kind follows
                    if !blank(x), x.first == " " || x.first == "\t", !items.isEmpty {
                        items[items.count - 1].text += " " + x.trimmingCharacters(in: .whitespaces); i += 1; continue
                    }
                    if blank(x) {
                        let after = line(i + 1)
                        if (!ordered && test(bullet, after)) || (ordered && test(number, after)) { i += 1; continue }
                    }
                    break
                }
                out.append(.list(ordered: ordered, start: n.flatMap { Int($0[2]) } ?? 1, items: items)); broke = true; continue
            }
            if !broke, case .paragraph(var ls)? = out.last {
                ls.append(l); out[out.count - 1] = .paragraph(ls)
            } else {
                out.append(.paragraph([l]))
            }
            broke = false
            i += 1
        }
        return out
    }
}
