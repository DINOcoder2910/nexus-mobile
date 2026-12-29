import Foundation

/// A mind map's words: lists in and out, and a node's `**bold**`, `*slanted*`, `==marked==` and `$maths$`.
extension MindMap {
    // MARK: a node's words

    public struct Piece: Equatable, Sendable {
        public enum Kind: String, Sendable { case plain, bold, slanted, marked, maths }
        public var kind: Kind
        public var text: String
    }
    private static let piecesRx = rx(#"\*\*([^*\n]+)\*\*|\*([^*\s][^*\n]*)\*|==([^=\n]+)==|\$([^\s$][^$\n]*)\$(?!\d)"#)
    public static func pieces(_ s: String) -> [Piece] {
        let ns = s as NSString
        let kinds: [Piece.Kind] = [.bold, .slanted, .marked, .maths]
        var out: [Piece] = []
        var from = 0
        for m in piecesRx.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > from {
                out.append(Piece(kind: .plain, text: ns.substring(with: NSRange(location: from, length: m.range.location - from))))
            }
            for (i, k) in kinds.enumerated() where m.range(at: i + 1).location != NSNotFound {
                out.append(Piece(kind: k, text: ns.substring(with: m.range(at: i + 1))))
            }
            from = m.range.location + m.range.length
        }
        if from < ns.length { out.append(Piece(kind: .plain, text: ns.substring(from: from))) }
        return out
    }
    /// A node's words without their marks (VoiceOver, a title).
    public static func plain(_ s: String) -> String { pieces(s).map(\.text).joined() }

    // MARK: out

    private static func oneLine(_ s: String) -> String {
        s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// A branch as an indented markdown list.
    public static func asList(_ n: MapNode, name: (MapNode) -> String = { $0.text }) -> String {
        var out: [String] = []
        walk(n) { x, level in
            let words: String = oneLine(name(x))
            out.append(String(repeating: "  ", count: level) + "- " + (words.isEmpty ? "Untitled" : words))
        }
        return out.joined(separator: "\n")
    }

    // MARK: in

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let fence = rx(#"^\s*```"#), rule = rx(#"^\s*([-*_])(\s*\1){2,}\s*$"#)
    private static let heading = rx(#"^\s{0,3}(#{1,6})\s+(.*?)\s*#*$"#)
    private static let entry = rx(#"^(\s*)(?:[-*+•◦▪–]|\d{1,3}[.)]|[a-z][.)])\s+(.*)$"#)
    private static let tick = rx(#"^\[[ xX]\]\s+"#), escape = rx(#"\\([*_#\[\]$`\\-])"#), space = rx(#"^\s*"#)

    private static func groups(_ r: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
    }
    private static func swap(_ r: NSRegularExpression, _ s: String, _ with: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with)
    }

    /// An indented list, a markdown list or an outline under headings as branches; plain lines count too.
    public static func parseList(_ s: String, fresh: () -> String) -> [MapNode] {
        final class Made {
            let text: String
            var kids: [Made] = []
            init(_ t: String) { text = t }
        }
        var top: [Made] = []
        var stack: [(key: Int, n: Made)] = []
        var code = false
        let all: String = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in all.components(separatedBy: "\n") {
            let line: String = raw.replacingOccurrences(of: "\t", with: "    ")
            if groups(fence, line) != nil { code.toggle(); continue }
            if line.trimmingCharacters(in: .whitespaces).isEmpty || (!code && groups(rule, line) != nil) { continue }
            let head: [String]? = code ? nil : groups(heading, line)
            let item: [String]? = head == nil ? groups(entry, line) : nil
            let pad: Int = (groups(space, line)?[0] ?? "").utf16.count
            // (a list right after a line at the same indent is that line's)
            let key: Int = head.map { $0[1].utf16.count } ?? 100 + pad * 2 + (item == nil ? 0 : 1)
            var text: String = (head?[2] ?? item?[2] ?? line).trimmingCharacters(in: .whitespaces)
            text = swap(escape, swap(tick, text, ""), "$1")
            if text.isEmpty { continue }
            while let last = stack.last, last.key >= key { stack.removeLast() }
            let n = Made(text)
            if let up = stack.last?.n { up.kids.append(n) } else { top.append(n) }
            stack.append((key: key, n: n))
        }
        func node(_ m: Made) -> MapNode { MapNode(id: fresh(), text: m.text, kids: m.kids.map(node)) }
        return top.map(node)
    }
    /// Words as one map: their one heading or top line is the root, else a root of its own.
    public static func mapFrom(_ s: String, fresh: () -> String) -> MapNode? {
        let l: [MapNode] = parseList(s, fresh: fresh)
        if l.count == 1 { return l[0] }
        return l.isEmpty ? nil : MapNode(id: fresh(), text: "Mind map", kids: l)
    }
}

// MARK: chemistry

extension MindMap {
    private static let formulas = try! NSRegularExpression(pattern: #"[0-9A-Za-z()\[\]^+-]+(?=[\s.,;:!?}]|$)"#)
    private static let dollars = try! NSRegularExpression(pattern: #"\$[^$\n]+\$"#)

    /// Formulas written properly, as in a text block (H2O -> H₂O); what is inside $…$ stays.
    public static func chemistry(_ s: String) -> String {
        func written(_ part: String) -> String {
            var out: String = part
            let all = NSRange(location: 0, length: (part as NSString).length)
            for m in formulas.matches(in: part, range: all).reversed() {
                guard let c = Chem.before(part, to: m.range.location + m.range.length) else { continue }
                out = (out as NSString).replacingCharacters(in: NSRange(location: c.from, length: c.to - c.from), with: c.out)
            }
            return out
        }
        let ns = s as NSString
        var out = "", from = 0
        for m in dollars.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += written(ns.substring(with: NSRange(location: from, length: m.range.location - from))) + ns.substring(with: m.range)
            from = m.range.location + m.range.length
        }
        return out + written(ns.substring(from: from))
    }
}
