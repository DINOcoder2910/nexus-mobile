import Foundation

/// A few things the Spanish files share: regular expressions as JavaScript writes them (cached), and JavaScript's string pieces.
enum JS {
    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ p: String, _ ci: Bool = false) -> NSRegularExpression {
        let key = (ci ? "i:" : "-:") + p
        lock.lock(); defer { lock.unlock() }
        if let r = cache[key] { return r }
        let r = try! NSRegularExpression(pattern: p, options: ci ? [.caseInsensitive] : [])
        cache[key] = r
        return r
    }
    static func test(_ p: String, _ s: String, ci: Bool = false) -> Bool {
        re(p, ci).firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }
    /// The capture groups of the first match ([0] is the whole match; a group that did not take part is "").
    static func match(_ p: String, _ s: String, ci: Bool = false) -> [String]? {
        let ns = s as NSString
        guard let m = re(p, ci).firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in let r = m.range(at: i); return r.location == NSNotFound ? "" : ns.substring(with: r) }
    }
    /// Every match: its text and where it starts (UTF-16, as JavaScript's index).
    static func all(_ p: String, _ s: String, ci: Bool = false) -> [(text: String, at: Int)] {
        let ns = s as NSString
        return re(p, ci).matches(in: s, range: NSRange(location: 0, length: ns.length)).map { (text: ns.substring(with: $0.range), at: $0.range.location) }
    }
    static func replace(_ p: String, _ s: String, _ with: String, ci: Bool = false) -> String {
        re(p, ci).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with)
    }
    /// JavaScript's split with a regular expression (no captures).
    static func split(_ p: String, _ s: String) -> [String] {
        let ns = s as NSString
        var out: [String] = [], at = 0
        for m in re(p).matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.length == 0 { continue }
            out.append(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            at = NSMaxRange(m.range)
        }
        out.append(ns.substring(from: at))
        return out
    }
    /// s.slice(a, b) in UTF-16 units.
    static func slice(_ s: String, _ a: Int, _ b: Int? = nil) -> String {
        let ns = s as NSString
        let lo = max(0, min(a, ns.length)), hi = max(lo, min(b ?? ns.length, ns.length))
        return ns.substring(with: NSRange(location: lo, length: hi - lo))
    }
    static func len(_ s: String) -> Int { (s as NSString).length }
    /// s.indexOf(needle, from) in UTF-16 units, -1 when not there.
    static func indexOf(_ s: String, _ needle: String, from: Int = 0) -> Int {
        let ns = s as NSString
        guard from <= ns.length, !needle.isEmpty else { return needle.isEmpty ? min(from, ns.length) : -1 }
        let r = ns.range(of: needle, options: [.literal], range: NSRange(location: from, length: ns.length - from))
        return r.location == NSNotFound ? -1 : r.location
    }
    /// The letters without their accents (NFD, the combining marks taken off, NFC), as the laptop's strip().
    static func strip(_ s: String) -> String {
        let d = s.decomposedStringWithCanonicalMapping
        var out = String.UnicodeScalarView()
        for u in d.unicodeScalars where !(0x300...0x36F).contains(u.value) { out.append(u) }
        return String(out).precomposedStringWithCanonicalMapping
    }
    /// A local "YYYY-MM-DDTHH:MM:SS(.sss)" as JavaScript's Date.parse reads it (local time), in milliseconds; nil when it is not one.
    static func parseLocal(_ s: String) -> Double? {
        guard let m = match(#"^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?)?"#, s) else { return nil }
        var c = DateComponents()
        c.year = Int(m[1]); c.month = Int(m[2]); c.day = Int(m[3])
        c.hour = Int(m[4]) ?? 0; c.minute = Int(m[5]) ?? 0; c.second = Int(m[6]) ?? 0
        let ms = m[7].isEmpty ? 0 : Double(m[7].padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
        // a date alone is UTC to JavaScript; a date with a time is local
        var cal = Calendar(identifier: .gregorian)
        if m[4].isEmpty { cal.timeZone = TimeZone(identifier: "UTC")! } else { cal.timeZone = .current }
        guard let d = cal.date(from: c) else { return nil }
        return d.timeIntervalSince1970 * 1000 + ms
    }
    /// Math.round for the positive numbers used here (half up).
    static func round(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
}

extension String {
    /// JavaScript's trimEnd(): white space and line ends at the end only.
    var trimEnd: String {
        var s = Substring(self)
        while let c = s.last, c.isWhitespace || c.isNewline { s.removeLast() }
        return String(s)
    }
}
