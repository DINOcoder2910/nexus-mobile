import Foundation

/// A line of the text editor's markdown as words to draw, without the editor: bold, italics, code and links, and its chips (a date, a
/// place, a task). The laptop's desktop/src/parts/Words/inline.tsx, the same marks in the same order. The app's Sources/Writing/
/// WrittenLine.swift draws it. A one-line note (an exam's, a study session's, a project log line) is stored this way.
public enum WrittenWords {
    public struct Span: Equatable {
        public var text: String
        public var bold = false, italic = false, strike = false, code = false, underline = false, lit = false
        /// what a press opens, as written: a web address, or a chip's `nexus-date:2026-12-26`, `nexus-place:…`, `nexus-task:…`
        public var href: String?
        /// "date", "place", "task"…: drawn as a chip
        public var chip: String? {
            guard let href, href.hasPrefix("nexus-"), let end = href.firstIndex(of: ":") else { return nil }
            return String(href[href.index(href.startIndex, offsetBy: 6)..<end])
        }
        public init(_ text: String) { self.text = text }
    }

    private static let inline = try! NSRegularExpression(pattern:
        #"\\[\\`*_{}\[\]()#+\-.!~|<>$=]|`([^`\n]+)`|\[((?:\\.|[^\]\\])+)\]\((?:<([^>\n]*)>|([^)\s]+))\)|==(\S(?:[^=]*?\S)?)==|\*\*(\S(?:.*?\S)?)\*\*|~~(\S(?:.*?\S)?)~~|(?<![\w\\])_(\S(?:.*?\S)?)_(?!\w)|\*([^*\s](?:[^*]*[^*\s])?)\*|<(u|b|i|s|em|strong|del|sup|sub)>(.*?)</\10>|(https?://[^\s<>)]+[^\s<>).,;:!?])"#)
    private static let escaped = try! NSRegularExpression(pattern: #"\\([\\`*_{}\[\]()#+\-.!~|<>$=])"#)
    private static let marks = CharacterSet(charactersIn: "\\`[=*~_<:")

    static func unescape(_ s: String) -> String {
        s.contains("\\") ? escaped.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "$1") : s
    }

    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        read(text, Span(""), into: &out)
        return out
    }

    private static func read(_ s: String, _ base: Span, into out: inout [Span]) {
        func add(_ words: String, _ change: (inout Span) -> Void = { _ in }) {
            guard !words.isEmpty else { return }
            var x = base
            x.text = words
            change(&x)
            // words around an escaped mark are one run
            if let last = out.last, x.href == nil, last.href == nil {
                var same = last
                same.text = x.text
                if same == x { out[out.count - 1].text += words; return }
            }
            out.append(x)
        }
        guard s.rangeOfCharacter(from: marks) != nil else { add(s); return }
        let ns = s as NSString
        var at = 0
        for m in inline.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            func inner(_ words: String, _ change: (inout Span) -> Void) { var b = base; change(&b); read(words, b, into: &out) }
            add(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            at = NSMaxRange(m.range)
            if let code = group(1) { add(code) { $0.code = true } }
            else if let href = group(3) ?? group(4) { add(chipWords(href, unescape(group(2) ?? ""))) { $0.href = href } }
            else if let w = group(5) { inner(w) { $0.lit = true } }
            else if let w = group(6) { inner(w) { $0.bold = true } }
            else if let w = group(7) { inner(w) { $0.strike = true } }
            else if let w = group(8) ?? group(9) { inner(w) { $0.italic = true } }
            else if let tag = group(10) {
                inner(group(11) ?? "") {
                    switch tag {
                    case "u": $0.underline = true
                    case "b", "strong": $0.bold = true
                    case "i", "em": $0.italic = true
                    case "s", "del": $0.strike = true
                    default: break
                    }
                }
            }
            else if let url = group(12) { add(url) { $0.href = url } }
            else { add(String(ns.substring(with: m.range).dropFirst())) }
        }
        add(ns.substring(from: at))
    }

    /// A date chip's words: the day itself. One kept before Dec 24 2026 may still say "Tomorrow", which is wrong the day after (the laptop's
    /// renderer/src/board/richday.js, chipWords and chipDay, the same rule).
    static func chipWords(_ href: String, _ words: String, year: String = String(Days.today().prefix(4))) -> String {
        guard href.hasPrefix("nexus-date:"), ["today", "tomorrow", "yesterday"].contains(words.lowercased()) else { return words }
        let day = String(href.dropFirst(11))
        let bits = day.split(separator: "-")
        guard Days.isIso(day), bits.count == 3, let m = Int(bits[1]), let d = Int(bits[2]), (1...12).contains(m) else { return day }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(Days.shortDay(day)) \(d) \(months[m - 1])" + (bits[0] == year ? "" : " " + bits[0])
    }

    /// The words alone, for a label VoiceOver reads, a notification, a file name: "Ask by Fri 26 Dec", no marks and no addresses.
    public static func plain(_ text: String) -> String { spans(text).map(\.text).joined() }

    /// The address a press opens: a date's day in the Calendar, a place in Google Maps, a task or a card; a web, mail or Nexus link as it is.
    public static func url(_ href: String) -> URL? {
        func after(_ p: String) -> String? { href.hasPrefix(p) ? String(href.dropFirst(p.count)).trimmingCharacters(in: .whitespaces) : nil }
        var unreserved = CharacterSet.alphanumerics
        unreserved.insert(charactersIn: "-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }
        if let day = after("nexus-date:") {
            let d = String(day.prefix(10))
            return Days.isIso(d) ? URL(string: "nexus://calendar/\(d)") : nil
        }
        if let place = after("nexus-place:") { return place.isEmpty ? nil : URL(string: "https://www.google.com/maps/search/?api=1&query=\(enc(place))") }
        if let ref = after("nexus-card:") { return ref.isEmpty ? nil : URL(string: "nexus://card/\(enc(CardLink.id(ref)))") }
        if let id = after("nexus-task:") { return id.isEmpty ? nil : URL(string: "nexus://task/\(enc(id))") }
        guard let u = URL(string: href), ["https", "http", "mailto", "tel", "nexus"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return u
    }
}
