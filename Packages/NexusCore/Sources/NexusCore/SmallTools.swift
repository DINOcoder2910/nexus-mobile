import Foundation

/// Go anywhere's small tools (Dec 24 2026; the laptop's Alt+Space, nexus `desktop/src/launcher/tools.ts`, rule for rule): what is
/// typed after a tool's word, or what was copied, turned into the answer a tap copies. No screen here (Sources/Search/GoTools.swift).
/// Both apps run nexus `dev/shared/launch-tools.json`. JavaScript's own ways (its white space, UTF-16 lengths, how it writes a
/// number) are kept on purpose, so an answer is the same letter for letter.
public enum SmallTools {
    public enum Tool: String, CaseIterable, Sendable {
        case qr, pick, flip, roll, upper, lower, title, sentence, lines, json, base64, unix, words, speed

        public var name: String {
            switch self {
            case .qr: return "QR code"
            case .pick: return "Pick one"
            case .flip: return "Flip a coin"
            case .roll: return "Roll dice"
            case .upper: return "Upper case"
            case .lower: return "Lower case"
            case .title: return "Title case"
            case .sentence: return "Sentence case"
            case .lines: return "Clean lines"
            case .json: return "JSON"
            case .base64: return "Base64"
            case .unix: return "Unix time"
            case .words: return "Word count"
            case .speed: return "Speed test"
            }
        }
        /// other words that name it (the laptop's scopes.ts), and "tools", which lists them all
        public var also: String {
            let own: String
            switch self {
            case .qr: own = "qrcode"
            case .pick: own = "choose random"
            case .flip: own = "toss"
            case .roll: own = "die"
            case .upper: own = "uppercase capitals caps"
            case .lower: own = "lowercase"
            case .title: own = "titlecase"
            case .sentence: own = "sentencecase"
            case .lines: own = "cleanlines dedupe"
            case .json: own = "minify tidy"
            case .base64: own = "b64 encode decode"
            case .unix: own = "epoch timestamp"
            case .words: own = "words wordcount"
            case .speed: own = "speedtest internet wifi bandwidth"
            }
            return own + " tools"
        }
        /// what its row says before it is used
        public var verb: String {
            switch self {
            case .qr: return "Make a QR code"
            case .pick: return "Pick one for me"
            case .flip: return "Flip a coin"
            case .roll: return "Roll the dice"
            case .upper: return "Make it UPPER CASE"
            case .lower: return "Make it lower case"
            case .title: return "Make It Title Case"
            case .sentence: return "Make it sentence case"
            case .lines: return "Clean up lines"
            case .json: return "Tidy or minify JSON"
            case .base64: return "To or from base64"
            case .unix: return "A unix time as a date, or back"
            case .words: return "Count the words"
            case .speed: return "Test this internet’s speed"
            }
        }
        public var hint: String {
            switch self {
            case .qr: return "a link or words, or what you copied"
            case .pick: return "what to pick from: tea, coffee, juice"
            case .flip: return "heads or tails"
            case .roll: return "a die, or say which: 2d6, d20"
            case .upper, .lower, .title, .sentence: return "words to change, or what you copied"
            case .lines: return "trims lines, drops blank and repeated ones, in what you copied"
            case .json: return "JSON, or what you copied"
            case .base64: return "words or base64, or what you copied"
            case .unix: return "a unix time or a date: 1766600000, 2026-12-24 18:30"
            case .words: return "words to count, or what you copied"
            case .speed: return "about 10 seconds"
            }
        }
        /// its SF Symbol
        public var icon: String {
            switch self {
            case .qr: return "qrcode"
            case .pick, .flip, .roll: return "dice"
            case .upper, .lower, .title, .sentence, .words: return "textformat"
            case .lines: return "list.bullet"
            case .json, .base64: return "curlybraces"
            case .unix: return "clock"
            case .speed: return "gauge.with.dots.needle.67percent"
            }
        }
        /// what the field holds once its row is chosen: its word, ready for more
        public var starts: String {
            switch self {
            case .flip: return "flip a coin"
            case .speed: return "speed test"
            case .lines: return "clean lines "
            default: return rawValue + " "
            }
        }
        /// those that take what was copied when nothing is typed
        public var usesClip: Bool { ![.pick, .flip, .roll, .speed].contains(self) }
        /// those that draw: each go is another answer
        public var draws: Bool { [.pick, .flip, .roll].contains(self) }
    }

    /// One answer: `text` is what is copied (shown whole when it is longer than its row).
    public struct Out: Equatable, Sendable {
        public var id: String
        public var title: String
        public var sub: String?
        public var text: String?
        public var bad: Bool
        public init(id: String, title: String, sub: String? = nil, text: String? = nil, bad: Bool = false) {
            self.id = id; self.title = title; self.sub = sub; self.text = text; self.bad = bad
        }
    }

    // MARK: JavaScript's ways

    /// JavaScript's `\s` as a class's inside (ICU's own leaves some out)
    static let S = "\\t\\n\\u000B\\f\\r \\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF"

    static func isSpace(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 9...13, 32, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
        default: return false
        }
    }
    static func trim(_ s: String) -> String {
        let u = s.unicodeScalars
        guard let a = u.firstIndex(where: { !isSpace($0) }), let b = u.lastIndex(where: { !isSpace($0) }) else { return "" }
        return String(u[a...b])
    }
    /// `s` without the space around it, as JavaScript's trim
    public static func trimmed(_ s: String) -> String { trim(s) }
    /// a pattern written with JavaScript's `\s` and `$`
    static func re(_ p: String, i: Bool = false) -> NSRegularExpression {
        var q = "", rest = Substring(p), inClass = false
        while let c = rest.first {
            rest = rest.dropFirst()
            if c == "\\", let n = rest.first {
                rest = rest.dropFirst()
                q += n == "s" ? (inClass ? S : "[\(S)]") : n == "S" ? "[^\(S)]" : "\\\(n)"
                continue
            }
            if c == "[" { inClass = true } else if c == "]" { inClass = false }
            q += c == "$" && !inClass ? "\\z" : String(c)
        }
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: q, options: i ? [.caseInsensitive] : [])
    }
    static func all(_ s: String) -> NSRange { NSRange(location: 0, length: (s as NSString).length) }
    static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: all(s)) != nil }
    /// the groups of the first match (0: the whole), nil for one that took no part
    static func groups(_ r: NSRegularExpression, _ s: String) -> [String?]? {
        guard let m = r.firstMatch(in: s, range: all(s)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : (s as NSString).substring(with: m.range(at: $0)) }
    }
    static func replace(_ r: NSRegularExpression, _ s: String, with f: (NSTextCheckingResult, NSString) -> String) -> String {
        let n = s as NSString
        var out = "", at = 0
        for m in r.matches(in: s, range: all(s)) {
            out += n.substring(with: NSRange(location: at, length: m.range.location - at)) + f(m, n)
            at = m.range.location + m.range.length
        }
        return out + n.substring(from: at)
    }
    static func split(_ r: NSRegularExpression, _ s: String) -> [String] {
        let n = s as NSString
        var out: [String] = [], at = 0
        for m in r.matches(in: s, range: all(s)) {
            out.append(n.substring(with: NSRange(location: at, length: m.range.location - at)))
            at = m.range.location + m.range.length
        }
        return out + [n.substring(from: at)]
    }
    /// words and the spaces between them in turn: a word (it may be empty), a space, a word…
    static func pieces(_ s: String) -> [String] {
        var out = [""], inSpace = false
        for u in s.unicodeScalars {
            if isSpace(u) != inSpace { inSpace.toggle(); out.append("") }
            out[out.count - 1].unicodeScalars.append(u)
        }
        if inSpace { out.append("") }
        return out
    }
    static func isLetter(_ u: Unicode.Scalar) -> Bool {
        switch u.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }
    static func isUpper(_ u: Unicode.Scalar) -> Bool { u.properties.generalCategory == .uppercaseLetter }
    /// small letters, a Greek word's last sigma as it is written there
    static func small(_ s: String) -> String {
        guard s.unicodeScalars.contains("\u{3A3}") else { return s.lowercased() }
        let u = Array(s.unicodeScalars)
        var out = ""
        for (k, c) in u.enumerated() {
            if c == "\u{3A3}", k > 0, isLetter(u[k - 1]), k + 1 == u.count || !isLetter(u[k + 1]) { out += "\u{3C2}" } else { out += c.properties.lowercaseMapping }
        }
        return out
    }

    /// 1,234 (the laptop's en-GB)
    static func grouped(_ n: Int) -> String {
        var out = ""
        for (k, c) in String(abs(n)).reversed().enumerated() { if k > 0 && k % 3 == 0 { out.append(",") }; out.append(c) }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }
    static func many(_ n: Int, _ w: String) -> String { "\(grouped(n)) \(w)\(n == 1 ? "" : "s")" }
    static func one(_ t: String, _ n: Int = 120) -> String {
        let s = trim(replace(spaces, t) { _, _ in " " }), u = Array(s.utf16)
        return u.count > n ? String(decoding: u.prefix(n - 1), as: UTF16.self) + "…" : s
    }

    // MARK: the word in front

    static let spaces = re(#"\s+"#)
    static let fronts: [(NSRegularExpression, Tool)] = [
        (re(#"^qr(?:\s*code)?(?=\s|$)"#, i: true), .qr),
        (re(#"^pick(?:\s+one)?(?=\s|$)"#, i: true), .pick),
        (re(#"^flip(?:\s+a)?(?:\s+coin)?$"#, i: true), .flip),
        (re(#"^roll(?=\s*$|\s+[0-9]*d[0-9]+\s*$|\s+[0-9]+\s*$|\s+(?:a\s+)?dice\s*$)(?:\s+(?:a\s+)?dice)?"#, i: true), .roll),
        (re(#"^upper(?:\s*case)?(?=\s|$)"#, i: true), .upper),
        (re(#"^lower(?:\s*case)?(?=\s|$)"#, i: true), .lower),
        (re(#"^title(?:\s*case)?(?=\s|$)"#, i: true), .title),
        (re(#"^sentence(?:\s*case)?(?=\s|$)"#, i: true), .sentence),
        (re(#"^clean\s*lines(?=\s|$)"#, i: true), .lines),
        (re(#"^json(?=\s|$|\[|\{)"#, i: true), .json),
        (re(#"^(?:base64|b64)(?=\s|$)"#, i: true), .base64),
        (re(#"^unix(?:\s*time)?(?=\s|$)"#, i: true), .unix),
        (re(#"^words(?=\s|$)|^word\s*count(?=\s|$)"#, i: true), .words),
        (re(#"^speed\s*test$"#, i: true), .speed),
    ]
    /// The tool a line starts with, and the words after it.
    public static func toolOf(_ q: String) -> (tool: Tool, rest: String)? {
        let t = trim(q)
        for (r, tool) in fronts {
            if let m = r.firstMatch(in: t, range: all(t)) { return (tool, trim((t as NSString).substring(from: m.range.length))) }
        }
        return nil
    }

    // MARK: letter case

    /// a word that keeps its own capitals: IB, NASA, iPad, McKay
    static func own(_ w: String) -> Bool {
        var seen = false
        for u in w.unicodeScalars {
            if seen && isUpper(u) { return true }
            if isLetter(u) { seen = true }
        }
        return false
    }
    static func shouted(_ t: String) -> Bool {
        t.unicodeScalars.contains(where: isUpper) && !t.unicodeScalars.contains { $0.properties.generalCategory == .lowercaseLetter }
    }
    static func lettered(_ s: String) -> Bool { s.unicodeScalars.contains(where: isLetter) }
    static func cap(_ w: String) -> String {
        var out = "", done = false
        for u in w.unicodeScalars {
            if !done && isLetter(u) { out += u.properties.uppercaseMapping; done = true } else { out.unicodeScalars.append(u) }
        }
        return out
    }
    static let little: Set<String> = Set("a an the and but or nor for so yet as at by in of off on per to up via with from into".split(separator: " ").map(String.init))
    static let capAt = re(#"(^[^\p{L}]*|[-/(“"])(\p{L})"#)
    static let afterStop = re(#"[:.!?–—]$"#)
    static let sentenceEnd = re(#"[.!?…]["”’)]*$"#)
    static let loneI = re(#"^i(?=$|['’.,!?;:])"#)

    static func linesOf(_ s: String) -> [String] {
        s.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    }

    /// Title Case: the little words small unless first or last of their line, a word's own capitals (IB, iPad) kept.
    public static func titleCase(_ text: String) -> String {
        let shout = shouted(text)
        return linesOf(text).map { line in
            let parts = pieces(line), at = parts.indices.filter { lettered(parts[$0]) }
            return parts.enumerated().map { k, p in
                if !lettered(p) || (!shout && own(p)) { return p }
                let low = small(p)
                let first = k == at.first || k == at.last || (k >= 2 && has(afterStop, parts[k - 2]))
                let bare = String(String.UnicodeScalarView(low.unicodeScalars.filter(isLetter)))
                if !first && little.contains(bare) { return low }
                return replace(capAt, low) { m, n in n.substring(with: m.range(at: 1)) + n.substring(with: m.range(at: 2)).uppercased() }
            }.joined()
        }.joined(separator: "\n")
    }

    /// Sentence case: small letters, a capital where a sentence or a line starts, "I" and a word's own capitals kept.
    public static func sentenceCase(_ text: String) -> String {
        let shout = shouted(text)
        var start = true
        return pieces(text).map { p in
            if p.unicodeScalars.allSatisfy(isSpace) { if p.unicodeScalars.contains("\n") { start = true }; return p }
            var w = !shout && own(p) ? p : small(p)
            if has(loneI, w) { w = cap(w) }
            if start && lettered(w) { if !own(w) { w = cap(w) }; start = false }
            if has(sentenceEnd, w) { start = true }
            return w
        }.joined()
    }

    // MARK: lines and counts

    /// Each line trimmed, blank and repeated ones gone (the first stays).
    public static func cleanLines(_ text: String) -> (text: String, from: Int, to: Int) {
        var u: [Unicode.Scalar] = []
        for c in text.unicodeScalars {
            if c == "\n", u.last == "\r" { u[u.count - 1] = "\n" } else { u.append(c) }
        }
        // (a lone return is a line's end too, once the pairs are one)
        u = u.map { $0 == "\r" ? "\n" : $0 }
        while u.last == "\n" { u.removeLast() }
        let was = u.split(separator: "\n", omittingEmptySubsequences: false)
        // (by its bytes: Swift calls "é" written two ways one string, JavaScript doesn't)
        var seen = Set<[UInt8]>(), out: [String] = []
        for l in was {
            let t = trim(String(String.UnicodeScalarView(l)))
            if !t.isEmpty && seen.insert(Array(t.utf8)).inserted { out.append(t) }
        }
        return (out.joined(separator: "\n"), trim(text).isEmpty ? 0 : was.count, out.count)
    }

    static let word = re(#"[\p{L}\p{N}]+(?:['’.,-][\p{L}\p{N}]+)*"#)
    static let lineEnd = re(#"\r\n?|\n"#)
    public static func countWords(_ text: String) -> (words: Int, chars: Int, bare: Int, lines: Int, minutes: Int) {
        let words = word.numberOfMatches(in: text, range: all(text)), t = trim(text)
        let u = text.unicodeScalars
        return (words, u.count, u.filter { !isSpace($0) }.count, t.isEmpty ? 0 : split(lineEnd, t).count, max(1, Int((Double(words) / 230 + 0.5).rounded(.down))))
    }

    // MARK: base64

    /// The words in a base64 text (the web's - and _ too), or nil when it isn't one or holds no words.
    public static func unbase64(_ t: String) -> String? {
        var s: [UInt8] = []
        for u in t.unicodeScalars where !isSpace(u) {
            guard u.isASCII else { return nil }
            s.append(u == "-" ? 43 : u == "_" ? 47 : UInt8(u.value))
        }
        while s.last == 61 { s.removeLast() }
        if s.isEmpty || s.count % 4 == 1 { return nil }
        var out: [UInt8] = [], bits: UInt32 = 0, n = 0
        for c in s {
            let v: UInt8
            switch c {
            case 65...90: v = c - 65
            case 97...122: v = c - 71
            case 48...57: v = c + 4
            case 43: v = 62
            case 47: v = 63
            default: return nil
            }
            bits = bits << 6 | UInt32(v); n += 6
            if n >= 8 { n -= 8; out.append(UInt8(truncatingIfNeeded: bits >> UInt32(n))) }
        }
        if out.starts(with: [0xEF, 0xBB, 0xBF]) { out.removeFirst(3) }
        guard !out.contains(where: { $0 < 9 || (14...31).contains($0) }) else { return nil }
        return String(data: Data(out), encoding: .utf8)
    }

    // MARK: unix time

    static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y - 1 : y, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        return era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    }
    static func date(_ days: Int) -> (y: Int, m: Int, d: Int) {
        let z = days + 719468, era = (z >= 0 ? z : z - 146096) / 146097, doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }
    static func p2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    static func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
    static func offset(_ s: Int, _ zone: TimeZone) -> Int { zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(s))) }

    /// "2026-12-24 18:30:00" in `zone`
    static func local(_ ms: Int, _ zone: TimeZone) -> String {
        let s = floorDiv(ms, 1000), l = s + offset(s, zone), day = floorDiv(l, 86400), t = l - day * 86400, x = date(day)
        return "\(x.y)-\(p2(x.m))-\(p2(x.d)) \(p2(t / 3600)):\(p2(t / 60 % 60)):\(p2(t % 60))"
    }
    /// JavaScript's toISOString, without ".000"
    static func iso(_ ms: Int) -> String {
        let s = floorDiv(ms, 1000), f = ms - s * 1000, day = floorDiv(s, 86400), t = s - day * 86400, x = date(day)
        func pad(_ n: Int, _ w: Int) -> String { let k = String(n); return String(repeating: "0", count: max(0, w - k.count)) + k }
        let y = (0...9999).contains(x.y) ? pad(x.y, 4) : (x.y < 0 ? "-" : "+") + pad(abs(x.y), 6)
        return "\(y)-\(p2(x.m))-\(p2(x.d))T\(p2(t / 3600)):\(p2(t / 60 % 60)):\(p2(t % 60))\(f == 0 ? "" : "." + pad(f, 3))Z"
    }

    public enum From: String, Sendable { case seconds, ms, date }
    static let secs = re(#"^-?[0-9]{9,11}$"#)
    static let millis = re(#"^-?[0-9]{12,14}$"#)
    static let dated = re(#"^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})(?:[T\s]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2})(?:\.[0-9]+)?)?)?(\s*(?:Z|[+-][0-9]{2}:?[0-9]{2}))?$"#, i: true)
    /// A unix time (seconds or milliseconds) or a date, as the moment it is (ms), else nil; a date with no zone is `zone`'s.
    public static func unixOf(_ t: String, zone: TimeZone = .current) -> (ms: Int, from: From)? {
        let s = trim(t)
        if has(secs, s), let n = Int(s) { return (n * 1000, .seconds) }
        if has(millis, s), let n = Int(s) { return (n, .ms) }
        guard let g = groups(dated, s) else { return nil }
        let v = (1...6).map { Int(g[$0] ?? "0") ?? 0 }
        let y = v[0] < 100 ? v[0] + 1900 : v[0], mo = v[1], d = v[2]
        guard (1...12).contains(mo), d >= 1, v[3] < 24, v[4] < 60, v[5] < 60 else { return nil }
        guard d <= days(mo == 12 ? y + 1 : y, mo == 12 ? 1 : mo + 1, 1) - days(y, mo, 1) else { return nil }
        let utc = days(y, mo, d) * 86400 + v[3] * 3600 + v[4] * 60 + v[5]
        if let z = g[7].map(trim), !z.isEmpty {
            let digits = z.filter(\.isNumber)
            let o = digits.isEmpty ? 0 : (z.hasPrefix("-") ? -1 : 1) * ((Int(digits.prefix(2)) ?? 0) * 60 + (Int(digits.suffix(2)) ?? 0))
            return ((utc - o * 60) * 1000, .date)
        }
        // (a clock change: the first of a time that comes twice, and one that never comes read by the clock before it)
        let before = offset(utc - 86400, zone), a = utc - before
        let after = offset(a, zone), b = utc - after
        return ((after == before || offset(b, zone) != after ? a : b) * 1000, .date)
    }

    // MARK: picks

    static let listed = re(#"[,;\n]+"#)
    static let ors = re(#"\s+or\s+"#, i: true)
    static let orFirst = re(#"^\s*or\s+"#, i: true)
    /// What there is to pick from: "a, b, c", "a or b", or a line each.
    public static func choices(_ t: String) -> [String] {
        var by = split(has(listed, t) ? listed : ors, t)
        if has(listed, t), let last = by.popLast() { by.append(replace(orFirst, last) { _, _ in "" }) }
        return by.map(trim).filter { !$0.isEmpty }
    }
    static let die = re(#"^([0-9]*)d([0-9]+)$"#, i: true)
    /// A random answer to `pick`, `flip` or `roll` (`rnd` from 0 up to 1), or what is missing; `n`: which go it is.
    public static func draw(_ tool: Tool, _ rest: String, n: Int, rnd: () -> Double) -> Out {
        let again = (n > 1 ? "Go \(n) · " : "") + "Enter goes again"
        if tool == .flip {
            let t = rnd() < 0.5 ? "Heads" : "Tails"
            return Out(id: "flip", title: t, sub: again, text: t)
        }
        if tool == .roll {
            let g = groups(die, rest)
            let count = Int(min(20, max(1, Double(g?[1] ?? "") ?? 1))), sides = Int(min(1000, max(2, Double(g?[2] ?? rest) ?? 6)))
            let got = (0..<count).map { _ in 1 + Int(rnd() * Double(sides)) }, sum = String(got.reduce(0, +))
            let each = count > 1 ? got.map(String.init).joined(separator: " + ") + " · \(count)" : "a"
            return Out(id: "roll", title: sum, sub: "\(each) \(sides)-sided \(count > 1 ? "dice" : "die") · \(again)", text: sum)
        }
        let from = choices(rest)
        if from.count < 2 { return Out(id: "pick", title: "Type what to pick from", sub: "pick tea, coffee, juice", bad: true) }
        let t = from[min(from.count - 1, Int(rnd() * Double(from.count)))]
        return Out(id: "pick", title: t, sub: "one of \(from.count) · \(again)", text: t)
    }

    // MARK: the answers

    static let marked = re(#"[=+/0-9]"#)
    /// A text tool's answers for `text` (typed, or copied); `now` in ms, for `unix`.
    public static func textTool(_ tool: Tool, _ text: String, now: Int, zone: TimeZone = .current) -> [Out] {
        let t = trim(text)
        if tool == .unix {
            var out: [Out] = []
            if let u = unixOf(t, zone: zone) {
                if u.from == .date {
                    let s = String(floorDiv(u.ms, 1000)), ms = String(u.ms)
                    out = [Out(id: "s", title: s, sub: "in seconds", text: s), Out(id: "ms", title: ms, sub: "in milliseconds", text: ms)]
                } else {
                    let l = local(u.ms, zone), i = iso(u.ms)
                    out = [Out(id: "local", title: l, sub: "here, from \(t)", text: l), Out(id: "utc", title: i, sub: "in UTC", text: i)]
                }
            }
            let s = String(floorDiv(now, 1000))
            return out + [Out(id: "now", title: s, sub: "the unix time now", text: s)]
        }
        if t.isEmpty { return [] }
        func changed(_ r: String) -> [Out] { [Out(id: tool.rawValue, title: one(r), text: r)] }
        switch tool {
        case .upper: return changed(text.uppercased())
        case .lower: return changed(small(text))
        case .title: return changed(titleCase(text))
        case .sentence: return changed(sentenceCase(text))
        case .lines:
            let r = cleanLines(text)
            return [Out(id: "lines", title: many(r.to, "line") + (r.to == r.from ? ", trimmed" : ", from \(grouped(r.from))"), text: r.text)]
        case .words:
            let c = countWords(text)
            return [Out(id: "words", title: many(c.words, "word"),
                        sub: "\(many(c.chars, "character")) (\(grouped(c.bare)) without spaces) · \(many(c.lines, "line")) · \(c.minutes) min to read", text: String(c.words))]
        case .json:
            do {
                let v = try ToolJSON.parse(t), min = v.written(indent: nil)
                return [Out(id: "tidy", title: "Tidy it", text: v.written(indent: 2)),
                        Out(id: "min", title: "Minify it", sub: "\(many(min.utf16.count, "character")), from \(grouped(t.utf16.count))", text: min)]
            } catch { return [Out(id: "bad", title: "That isn’t JSON", sub: (error as? ToolJSON.Problem)?.said, bad: true)] }
        case .base64:
            let e = Data(text.utf8).base64EncodedString(), enc = Out(id: "enc", title: e, sub: "as base64", text: e)
            guard let un = unbase64(t) else { return [enc] }
            let dec = Out(id: "dec", title: one(un), sub: "from base64", text: un)
            // (a plain word like "test" is base64 too: only a longer one, or one with its own marks, is read as that first)
            return t.utf16.count >= 12 || has(marked, t) ? [dec, enc] : [enc, dec]
        default: return []
        }
    }

    // MARK: the speed test's numbers

    /// Bytes over seconds as megabits a second, one decimal (whole from 100).
    public static func mbps(_ bytes: Int, _ secs: Double) -> Double {
        if secs <= 0 { return 0 }
        let v = Double(bytes) * 8 / secs / 1e6
        return v >= 100 ? v.rounded() : (v * 10).rounded() / 10
    }
    /// The ping: the middle of six asks in ms, one decimal under ten.
    public static func ping(_ ms: [Double]) -> Double {
        let s = ms.sorted()
        guard !s.isEmpty else { return 0 }
        let v = (s[(s.count - 1) / 2] + s[s.count / 2]) / 2
        return v < 10 ? (v * 10).rounded() / 10 : v.rounded()
    }
    public static func num(_ v: Double?) -> String {
        guard let v else { return "–" }
        return v >= 100 || v == v.rounded() ? String(Int(v.rounded())) : String(v)
    }
    /// what copying the test's answer gives
    public static func speedLine(down: Double?, up: Double?, ping: Double?) -> String {
        "\(num(down)) Mbps down · \(num(up)) Mbps up · \(num(ping)) ms ping"
    }
}

/// JSON read and written as JavaScript does it: a thing's order kept (whole-number names first, as there), the last of a name said
/// twice, numbers as JavaScript writes them. Foundation's own loses the order.
indirect enum ToolJSON {
    case null, bool(Bool), number(Double), string([UInt16]), array([ToolJSON]), object([(key: [UInt16], value: ToolJSON)])

    struct Problem: Error { let said: String }

    static func parse(_ s: String) throws -> ToolJSON {
        var p = Reader(u: Array(s.utf16))
        let v = try p.value(0)
        p.space()
        if p.at < p.u.count { throw p.problem() }
        return v
    }

    private struct Reader {
        let u: [UInt16]
        var at = 0
        init(u: [UInt16]) { self.u = u }

        func problem() -> Problem {
            guard at < u.count else { return Problem(said: "It ends too soon") }
            let before = u[..<at], line = before.filter { $0 == 10 }.count + 1, col = at - (before.lastIndex(of: 10).map { $0 + 1 } ?? 0) + 1
            let wide = UTF16.isLeadSurrogate(u[at]) && at + 1 < u.count
            let c = u[at] < 32 ? "a line end or a tab inside words" : "“\(String(decoding: u[at...(wide ? at + 1 : at)], as: UTF16.self))”"
            return Problem(said: "Unexpected \(c) at line \(line), column \(col)")
        }
        mutating func space() { while at < u.count, [32, 9, 10, 13].contains(u[at]) { at += 1 } }
        var c: UInt16 { at < u.count ? u[at] : 0 }
        mutating func take(_ x: Unicode.Scalar) throws { if at < u.count, c == UInt16(x.value) { at += 1 } else { throw problem() } }
        mutating func literal(_ w: String, _ v: ToolJSON) throws -> ToolJSON { for x in w.unicodeScalars { try take(x) }; return v }

        mutating func value(_ depth: Int) throws -> ToolJSON {
            if depth > 400 { throw Problem(said: "It has too many levels to read here") }
            space()
            switch c {
            case 0x7B:
                at += 1; space()
                var out: [(key: [UInt16], value: ToolJSON)] = [], where_: [[UInt16]: Int] = [:]
                if c == 0x7D { at += 1; return .object([]) }
                while true {
                    space()
                    let k = try string()
                    space(); try take(":")
                    let v = try value(depth + 1)
                    if let i = where_[k] { out[i].value = v } else { where_[k] = out.count; out.append((k, v)) }
                    space()
                    if c == 0x2C { at += 1; continue }
                    try take("}")
                    let nums = out.filter { ToolJSON.index($0.key) != nil }.sorted { ToolJSON.index($0.key)! < ToolJSON.index($1.key)! }
                    return .object(nums.isEmpty ? out : nums + out.filter { ToolJSON.index($0.key) == nil })
                }
            case 0x5B:
                at += 1; space()
                var out: [ToolJSON] = []
                if c == 0x5D { at += 1; return .array([]) }
                while true {
                    out.append(try value(depth + 1))
                    space()
                    if c == 0x2C { at += 1; continue }
                    try take("]")
                    return .array(out)
                }
            case 0x22: return .string(try string())
            case 0x74: return try literal("true", .bool(true))
            case 0x66: return try literal("false", .bool(false))
            case 0x6E: return try literal("null", .null)
            default: return .number(try number())
            }
        }

        mutating func digits() throws {
            guard (48...57).contains(c) else { throw problem() }
            while (48...57).contains(c) { at += 1 }
        }
        mutating func number() throws -> Double {
            let from = at
            if c == 0x2D { at += 1 }
            if c == 48 { at += 1 } else { try digits() }
            if c == 0x2E { at += 1; try digits() }
            if c == 0x65 || c == 0x45 { at += 1; if c == 0x2B || c == 0x2D { at += 1 }; try digits() }
            return strtod(String(decoding: u[from..<at], as: UTF16.self), nil)
        }
        mutating func string() throws -> [UInt16] {
            try take("\"")
            var out: [UInt16] = []
            while true {
                guard at < u.count, c >= 32 else { throw problem() }
                let x = c
                at += 1
                if x == 0x22 { return out }
                if x != 0x5C { out.append(x); continue }
                switch c {
                case 0x22, 0x5C, 0x2F: out.append(c)
                case 0x62: out.append(8)
                case 0x66: out.append(12)
                case 0x6E: out.append(10)
                case 0x72: out.append(13)
                case 0x74: out.append(9)
                case 0x75:
                    var v: UInt16 = 0
                    for _ in 0..<4 {
                        at += 1
                        guard at < u.count, let s = Unicode.Scalar(c), s.isASCII, let h = Character(s).hexDigitValue else { throw problem() }
                        v = v << 4 | UInt16(h)
                    }
                    out.append(v)
                default: throw problem()
                }
                at += 1
            }
        }
    }

    /// a name JavaScript keeps in number order: "0", "12", never "01"
    static func index(_ k: [UInt16]) -> Int? {
        guard !k.isEmpty, k.count <= 10, k.allSatisfy({ (48...57).contains($0) }), k.count == 1 || k[0] != 48 else { return nil }
        let n = k.reduce(0) { $0 * 10 + Int($1) - 48 }
        return n < 4_294_967_295 ? n : nil
    }

    func written(indent: Int?) -> String {
        var out: [UInt16] = []
        write(&out, indent, 0)
        return String(decoding: out, as: UTF16.self)
    }

    private func write(_ out: inout [UInt16], _ indent: Int?, _ level: Int) {
        func line(_ l: Int) { if let indent { out.append(10); out.append(contentsOf: repeatElement(32, count: indent * l)) } }
        switch self {
        case .null: out.append(contentsOf: "null".utf16)
        case .bool(let b): out.append(contentsOf: (b ? "true" : "false").utf16)
        case .number(let n): out.append(contentsOf: (n.isFinite ? ToolJSON.js(n) : "null").utf16)
        case .string(let s): ToolJSON.quote(s, &out)
        case .array(let a):
            if a.isEmpty { out.append(contentsOf: "[]".utf16); return }
            out.append(0x5B)
            for (k, v) in a.enumerated() { if k > 0 { out.append(0x2C) }; line(level + 1); v.write(&out, indent, level + 1) }
            line(level); out.append(0x5D)
        case .object(let o):
            if o.isEmpty { out.append(contentsOf: "{}".utf16); return }
            out.append(0x7B)
            for (k, v) in o.enumerated() {
                if k > 0 { out.append(0x2C) }
                line(level + 1)
                ToolJSON.quote(v.key, &out)
                out.append(0x3A)
                if indent != nil { out.append(32) }
                v.value.write(&out, indent, level + 1)
            }
            line(level); out.append(0x7D)
        }
    }

    private static func quote(_ s: [UInt16], _ out: inout [UInt16]) {
        func hex(_ x: UInt16) { let h = String(x, radix: 16); out.append(contentsOf: ("\\u" + String(repeating: "0", count: 4 - h.count) + h).utf16) }
        out.append(0x22)
        var k = 0
        while k < s.count {
            let x = s[k]
            switch x {
            case 0x22: out.append(contentsOf: "\\\"".utf16)
            case 0x5C: out.append(contentsOf: "\\\\".utf16)
            case 8: out.append(contentsOf: "\\b".utf16)
            case 9: out.append(contentsOf: "\\t".utf16)
            case 10: out.append(contentsOf: "\\n".utf16)
            case 12: out.append(contentsOf: "\\f".utf16)
            case 13: out.append(contentsOf: "\\r".utf16)
            case 0..<32: hex(x)
            case 0xD800...0xDFFF:
                // (half of a pair on its own is written out, as JavaScript does)
                if UTF16.isLeadSurrogate(x), k + 1 < s.count, UTF16.isTrailSurrogate(s[k + 1]) { out.append(x); out.append(s[k + 1]); k += 1 } else { hex(x) }
            default: out.append(x)
            }
            k += 1
        }
        out.append(0x22)
    }

    /// a number as JavaScript writes it: 1, 0.000001, 1e-7, 1e+21
    static func js(_ v: Double) -> String {
        if v == 0 { return "0" }
        // Swift's own shortest digits, set out JavaScript's way
        let parts = "\(abs(v))".lowercased().split(separator: "e"), exp = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let dot = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        var digits = String(dot[0]) + (dot.count > 1 ? String(dot[1]) : ""), point = dot[0].count + exp
        while digits.hasPrefix("0") { digits.removeFirst(); point -= 1 }
        while digits.hasSuffix("0") { digits.removeLast() }
        let k = digits.count, out: String
        if point >= k && point <= 21 {
            out = digits + String(repeating: "0", count: point - k)
        } else if point > 0 && point <= 21 {
            out = String(digits.prefix(point)) + "." + String(digits.dropFirst(point))
        } else if point > -6 && point <= 0 {
            out = "0." + String(repeating: "0", count: -point) + digits
        } else {
            let e = point - 1
            out = String(digits.prefix(1)) + (k > 1 ? "." + String(digits.dropFirst()) : "") + "e" + (e < 0 ? "-" : "+") + String(abs(e))
        }
        return (v < 0 ? "-" : "") + out
    }
}
