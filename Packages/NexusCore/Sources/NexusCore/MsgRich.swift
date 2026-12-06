import Foundation

/// A message's text as the chat shows it, the same as the laptop's `messages/format.tsx`: links, and the marks people
/// type in chats: *bold*, _italic_, ~struck~, `code` and ```a block```, ||a spoiler|| (hidden until tapped) and $maths$
/// (shown as its TeX, like code: no KaTeX here). Marks only between links, so a link's own _ stays.
public enum MsgRich {
    public struct Span: Equatable {
        public var text: String
        public var bold = false, italic = false, strike = false, code = false
        public var link: String? = nil
        public var spoiler = false
        public init(_ text: String, bold: Bool = false, italic: Bool = false, strike: Bool = false, code: Bool = false, link: String? = nil, spoiler: Bool = false) {
            self.text = text; self.bold = bold; self.italic = italic; self.strike = strike; self.code = code; self.link = link; self.spoiler = spoiler
        }
    }

    static let block = #"```\n?([\s\S]*?)```"#
    static let inline = #"`([^`\n]+)`"#
    static let spoilRe = #"\|\|(?=\S)([^\n]*?\S)\|\|"#
    // $$a block$$ or $inline$ hugging its text, so "$5 and $10" stays money (the laptop's MATH)
    static let mathRe = #"\$\$([^$]+?)\$\$|(?<![\\\w$])\$(?=[^\s$])([^$\n]*?[^\s$\\])\$(?![\w$])"#
    static let linkRe = #"(https?://[^\s<>"')\]]*[^\s<>"')\].,!?;:])"#
    static let markRe = try! NSRegularExpression(pattern: #"(^|[\s(\["'])([*_~])(?=\S)([^\n]*?\S)\2(?=$|[\s.,!?;:)\]"'])"#)

    /// like JavaScript's split with one capture group: text, captured, text, captured, …, text
    static func split(_ s: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [s] }
        let ns = s as NSString
        var out: [String] = [], at = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            let g = m.range(at: 1)
            out.append(g.location == NSNotFound ? "" : ns.substring(with: g))
            at = m.range.location + m.range.length
        }
        out.append(ns.substring(from: at))
        return out
    }

    static func marks(_ s: String, _ base: Span, into out: inout [Span]) {
        let ns = s as NSString
        var at = 0
        for m in markRe.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let lead = m.range(at: 1).length, mark = ns.substring(with: m.range(at: 2)), body = ns.substring(with: m.range(at: 3))
            let start = m.range.location + lead
            if start > at { var t = base; t.text = ns.substring(with: NSRange(location: at, length: start - at)); out.append(t) }
            var inner = base
            if mark == "*" { inner.bold = true } else if mark == "_" { inner.italic = true } else { inner.strike = true }
            marks(body, inner, into: &out)
            at = start + 2 + (body as NSString).length
        }
        if at < ns.length { var t = base; t.text = ns.substring(from: at); out.append(t) }
    }

    /// the spans of a message's text, empty ones left out
    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        for (i, part) in split(text, block).enumerated() {
            if i % 2 == 1 { out.append(Span(part.hasSuffix("\n") ? String(part.dropLast()) : part, code: true)); continue }
            for (j, bit) in split(part, inline).enumerated() {
                if j % 2 == 1 { out.append(Span(bit, code: true)); continue }
                for (h, piece) in split(bit, spoilRe).enumerated() {
                    maths(piece, Span("", spoiler: h % 2 == 1), into: &out)
                }
            }
        }
        return out.filter { !$0.text.isEmpty }
    }

    /// maths as its TeX (code-like), links and marks in the rest
    static func maths(_ s: String, _ base: Span, into out: inout [Span]) {
        guard let re = try? NSRegularExpression(pattern: mathRe) else { return }
        let ns = s as NSString
        var at = 0
        func words(_ w: String) {
            for (k, seg) in split(w, linkRe).enumerated() {
                if k % 2 == 1 { var t = base; t.text = seg; t.link = seg; out.append(t) } else { marks(seg, base, into: &out) }
            }
        }
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            words(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            let g = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
            var t = base; t.text = ns.substring(with: g); t.code = true; out.append(t)
            at = m.range.location + m.range.length
        }
        words(ns.substring(from: at))
    }

    /// the text without its marks, for one-line previews
    public static func plain(_ text: String) -> String {
        var out = "", inSpoiler = false
        for s in spans(text) {
            if s.spoiler { if !inSpoiler { out += "▒▒▒" }; inSpoiler = true } else { out += s.text; inSpoiler = false }
        }
        return out
    }

    /// the web links in a text, in order
    public static func links(_ text: String) -> [String] { spans(text).compactMap(\.link) }

    /// the spans as an AttributedString: links tap open, marks show as such; with `hide`, a spoiler is a bar of ▒
    public static func attributed(_ text: String, hide: Bool = false) -> AttributedString {
        var out = AttributedString()
        for s in spans(text) {
            if hide && s.spoiler { out += AttributedString(String(repeating: "▒", count: min(max(s.text.count, 3), 16))); continue }
            var a = AttributedString(s.text)
            var intent: InlinePresentationIntent = []
            if s.bold { intent.insert(.stronglyEmphasized) }
            if s.italic { intent.insert(.emphasized) }
            if s.strike { intent.insert(.strikethrough) }
            if s.code { intent.insert(.code) }
            if !intent.isEmpty { a.inlinePresentationIntent = intent }
            if let l = s.link, let u = URL(string: l) { a.link = u }
            out += a
        }
        return out
    }
}
