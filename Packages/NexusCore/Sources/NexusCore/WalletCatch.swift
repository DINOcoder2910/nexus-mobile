import Foundation

/// "Add to wallet", said in the ordinary Capture box. This runs before the sorter, Claude, the Inbox or a log sees the words, so it reads
/// them here and says nothing of them anywhere. Unsure is `maybe` (the app asks), never a silent no: a secret in the Inbox is the worse
/// mistake. The rules are shared with the laptop: Fixtures/shared/wallet-catch.json.
public enum WalletCatch {
    /// yes: the words left once the ask is cut out, trimmed; may be empty
    public enum Says: Equatable, Sendable { case no, maybe, yes(String) }

    public static func read(_ text: String) -> Says {
        // (on every keystroke: most texts never say it)
        guard mentions(text) else { return .no }
        let raw = text as NSString, t = WalletRx.plain(text)
        var asks = false
        for line in lines(t) {
            switch read(line, t, raw) {
            case .yes(let words): return .yes(words)
            case .maybe: asks = true
            case .no: break
            }
        }
        return asks || WalletRx.first(near, t) != nil || WalletRx.first(short, t) != nil ? .maybe : .no
    }

    // MARK: the words of an ask

    private static let wallet = #"(?:wallets?|valets?)(?:'s)?(?![\p{L}\p{N}_])"#
    private static let my = #"(?:(?:my|the|nexus|this|our)\s+){0,2}"#
    private static let into = #"(?:to|too|into|inside|in)"#
    /// what speech recognition makes of "to"; "add two wallets" is shopping
    private static let two = #"(?:two|2|tu)(?=\s+(?:my\s+|the\s+)?(?:wallet|valet)(?!s))"#
    private static let verb = #"(?:add|save|put|keep|store|send|stick|file|pop|move)"#
    private static let heard = #"(?:add|adds|ads|ad|at|save|put|keep|store|send|stick|file|pop|move)"#
    private static let it = #"(?:(?:this|it|that|these|those|them|all|of|one|ones|both|here)\s+){0,4}"#
    private static let polite = #"(?:(?:ok|okay|hey|hi|nexus|please|pls|plz|can you|could you|would you|will you|just|so|um|uh|alright|and|then|now|also)[\s,.!:]+){0,6}"#
    private static let open = #"^[\s"'(\p{So}\p{Sk}\x{FE0F}\x{200D}]*"#
    private static let tail = #"(?:[\s.,!?…;:)"'~\p{So}\p{Sk}\x{FE0F}\x{200D}-]|(?:please|pls|plz|thanks|thank you|thx|ty|ok|okay|now|for me|nexus)(?![\p{L}\p{N}]))*$"#

    private static let whole = "(?i)" + open + polite + "(?:(\(heard))\\s+\(it)(?:\(two)|\(into))|\(into))\\s+" + my + wallet + tail
    private static let atStart = "(?i)" + open + polite + "\(heard)\\s+\(it)(?:\(two)|\(into))\\s+" + my + wallet
    private static let around = "(?i)" + open + polite + "\(verb)\\s+(\\S(?:(?![.!?]\\s).){0,120}?)\\s+\(into)\\s+" + my + wallet
    private static let header = "(?i)" + open + #"(?:(?:for|to|in|into)\s+)?"# + my + #"wallet\s*([:,–—-])\s*"#
    private static let atEnd = "(?i)(?<![\\p{L}\\p{N}_])(?:(\(heard))\\s+\(it)(?:(?:this|that|these|those)\\s+(\\p{L}+)\\s+)?(?:\(two)|\(into))|\(into))\\s+" + my + wallet + tail

    private static let near = "(?i)(?<![\\p{L}\\p{N}_])\(into)\\s+" + #"(?:(?:my|the|a|nexus|this|our|apple|google|phone|digital)\s+){0,2}(?:wallets?|valets?|walet|wallett|wallat|wallit|wallte|wallt|wall it)(?![\p{L}\p{N}_])"#
    /// "add wallet": the little word swallowed
    private static let short = "(?i)" + open + polite + #"(?:add|ad|save|put)\s+(?:this\s+|it\s+)?(?:my\s+|the\s+)?wallet"# + tail

    /// Something to do or to know, not something to keep
    private static let job = "(?i)" + open + polite + #"(?:(?:task|idea|to-?do|to do|bug|feature|note to self|reminder)(?![\p{L}\p{N}'])|(?:fix|check(?![\s-]*in(?![\p{L}\p{N}]))|make|build|adding|saving|remember to|remind|remove|delete|find|look|see|ask|tell|test|try|change|rename|design|research|need to|i need|i want|i wish|i should|i have|i've|i had|i lost|i left|have to|should|must|gotta|got to|don't|do not|dont|never|stop|why|how|what|what's|where|where's|when|who|which|whose|is|are|was|does|do|did|can i|could i|can we|if|buy|there is|there's|let's)(?![\p{L}\p{N}'])|(?:i'd|i'll|we)\s)"#
    private static let label = "(?i)" + open + #"(?:task|idea|to-?do|to do|bug|feature)\s*[:–—-]"#
    /// Just before the ask, these make it talk about the ask
    private static let about = #"(?i)(?:^|\s)(?:to|not|don't|dont|didn't|never|can't|cannot|won't|the|an?|i|i'll|we|should|who|they)\s*$"#
    private static let there = #"(?i)(?:^|\s|')(?:is|was|are|were|be|been|s|isn't|not|left|stuck|found|already|still|stays|lives|have|has|had|got)\s*$"#
    /// Parts of an app: he is building one, with this in it.
    private static let parts = #"(?:buttons?|features?|pages?|screens?|sections?|tabs?|icons?|animations?|designs?|search|filters?|support|widgets?|app|flow|bugs?|options?|popup|menu|sheet|view|ui)"#
    private static let part = "(?i)(?<![\\p{L}\\p{N}])\(parts)(?![\\p{L}\\p{N}])"
    private static let goesOn = "(?i)^(?:\(parts)|is|isn't|was|are|not|does|doesn't|should|needs?|breaks|crashes|fails|when|if|to|from|later|tomorrow|works?)(?![\\p{L}\\p{N}'])"

    // MARK: a line that says it

    private static func read(_ line: NSRange, _ t: NSString, _ raw: NSString) -> Says {
        let end = line.location + line.length
        let before = NSRange(location: 0, length: line.location), after = NSRange(location: end, length: t.length - end)
        let text = t.substring(with: line) as NSString
        let first = WalletRx.blank(t, before)
        let last = WalletRx.blank(t, after) || after.length < 60 && WalletRx.first("(?i)^" + tail, t.substring(with: after) as NSString) != nil
        func cut(_ r: NSRange) -> String { raw.substring(with: NSRange(location: line.location + r.location, length: r.length)) }
        func rest(_ from: Int) -> NSRange { NSRange(location: from, length: text.length - from) }

        // a line of its own
        if line.length < 400, let m = WalletRx.first(whole, text) {
            if WalletRx.first(label, t) != nil { return .maybe }
            var head = raw.substring(with: before)
            if m.range(at: 1).location == NSNotFound {
                if isValet(text as String) { return .maybe }
                head = unasked(head)
            }
            return .yes([head.trimmed, last ? "" : raw.substring(with: after).trimmed].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        if first {
            let head = text.substring(to: min(text.length, 400)) as NSString
            let more = last ? "" : "\n" + raw.substring(with: after)
            if let m = WalletRx.first(atStart, head) {
                let (sep, from) = gap(text, m.range.length)
                if !sep, WalletRx.first(goesOn, text.substring(from: from) as NSString) != nil { return .maybe }
                return .yes((cut(rest(from)) + more).trimmed)
            }
            if let m = WalletRx.first(header, head) {
                let from = m.range.length
                guard head.substring(with: m.range(at: 1)) == ":", WalletRx.first(job, text.substring(from: from) as NSString) == nil else { return .maybe }
                return .yes((cut(rest(from)) + more).trimmed)
            }
            if let m = WalletRx.first(around, head), !(last && WalletRx.first("(?i)^" + tail, text.substring(from: m.range.length) as NSString) != nil) {
                let (sep, from) = gap(text, m.range.length)
                let says = head.substring(with: m.range(at: 1)) as NSString
                let goes = WalletRx.first(#"(?i)^(?:and|then|with|because)\s"#, text.substring(from: from) as NSString) != nil
                guard sep || goes, WalletRx.first(there, says) == nil, !isPart(says) else { return .maybe }
                return .yes((pointed(cut(m.range(at: 1))) + (from < text.length ? " " : "") + cut(rest(from)) + more).trimmed)
            }
        }
        guard last else { return .no }
        let from = max(0, text.length - 300)
        guard let m = WalletRx.first(atEnd, text, NSRange(location: from, length: text.length - from)) else { return .no }
        let ask = text.substring(with: m.range)
        let lead = raw.substring(with: NSRange(location: 0, length: line.location + m.range.location))
        let said = WalletRx.plain(lead)
        if WalletRx.first(job, t) != nil { return .maybe }
        if m.range(at: 1).location != NSNotFound {
            // (the ask in quotes is its name, not the ask)
            if WalletRx.first(about, said) != nil || said.hasSuffix("\"") && ask.contains("\"") && said.length > 1 && !lead.hasSuffix("”") { return .maybe }
            let noun = m.range(at: 2).location == NSNotFound ? "" : cut(m.range(at: 2))
            let words = unjoined(lead)
            // (with nothing else said, "this passport" is what it is)
            return .yes(words.isEmpty ? noun : unquoted(words, ask))
        }
        // (a car goes there too)
        if isValet(ask) { return .maybe }
        let words = unasked(lead)
        let asked = words != lead.trimmed
        if WalletRx.first(there, said) != nil || !asked && ask.contains("?") || isPart(WalletRx.plain(words)) { return .maybe }
        return .yes(unquoted(unjoined(words, dashOnly: true), ask))
    }

    private static func isValet(_ t: String) -> Bool { t.range(of: "valet", options: .caseInsensitive) != nil }
    private static func isPart(_ t: NSString) -> Bool { WalletRx.first(part, t) != nil && WalletRx.first(#"\d"#, t) == nil }

    /// What stands between the ask and the words after it, and where those start. A sign that touches the next word is part of it.
    private static func gap(_ t: NSString, _ from: Int) -> (sign: Bool, from: Int) {
        let r = NSRange(location: from, length: t.length - from)
        guard let m = WalletRx.first(#"\G(?:\s*([:,.!;…–—-]+)(?:\s+|$)|:|\s+)"#, t, r) else { return (false, from) }
        return (m.range(at: 1).location != NSNotFound || t.substring(with: m.range) == ":", from + m.range.length)
    }
    /// "put my card" -> "my card", where the end of the ask came later
    private static func unasked(_ t: String) -> String {
        guard let m = WalletRx.first("(?i)" + open + polite + verb + #"(?:\s+|$)"#, WalletRx.plain(t)) else { return t.trimmed }
        return pointed((t as NSString).substring(from: m.range.length)).trimmed
    }
    private static func pointed(_ t: String) -> String {
        guard let m = WalletRx.first(#"(?i)^(?:this|that|these|those)(?:\s+|$)"#, WalletRx.plain(t)) else { return t }
        return (t as NSString).substring(from: m.range.length)
    }
    /// Without the "and", "please" or dash that led to the ask. Everything else stays: it may be the end of a password.
    private static func unjoined(_ t: String, dashOnly: Bool = false) -> String {
        let words = dashOnly ? "" : #"|(?:^|(?<=\s))(?:and|then|please|pls|plz|can you|could you|would you|also|now|ok|okay|so|just|hey|nexus)[\s,]*"#
        let n = t as NSString, from = max(0, n.length - 80)
        guard let m = WalletRx.first("(?i)(?:(?:^|(?<=\\s))[–—-]+\\s*\(words))+$", WalletRx.plain(t), NSRange(location: from, length: n.length - from)) else { return t.trimmed }
        return n.substring(to: m.range.location).trimmed
    }
    /// All of it stood in quotes, and the closing one went with the ask
    private static func unquoted(_ t: String, _ ask: String) -> String {
        let p = WalletRx.plain(t) as String
        return ask.contains("\"") && p.hasPrefix("\"") && p.filter { $0 == "\"" }.count == 1 ? String(t.dropFirst()).trimmed : t
    }

    // MARK: finding it

    private static let looks: [[UInt8]] = ["wallet", "valet", "walet", "wallat", "wallit", "wallt", "wall it"].map { Array($0.utf8) }
    private static func mentions(_ text: String) -> Bool {
        var t = text
        return t.withUTF8 { b in
            guard let start = b.baseAddress else { return false }
            let end = start + b.count
            for letter in "wWvV".utf8 {
                var p = start
                while p < end, let hit = memchr(p, Int32(letter), end - p) {
                    p = start + (UnsafeRawPointer(hit) - UnsafeRawPointer(start))
                    if end - p > 4, p[1] | 0x20 == 0x61, p[2] | 0x20 == 0x6C, p[3] | 0x20 == 0x6C || p[3] | 0x20 == 0x65 {
                        for w in looks where w.count <= end - p && w.indices.allSatisfy({ p[$0] | 0x20 == w[$0] }) { return true }
                    }
                    p += 1
                }
            }
            return false
        }
    }
    /// The lines that say it; of very many, the first and the last ones.
    private static func lines(_ t: NSString) -> [NSRange] {
        var out: [NSRange] = [], done = 0
        for m in WalletRx.all("(?i)" + #"(?<![\p{L}\p{N}_])"# + wallet, t) where m.range.location >= done {
            var a = 0, next = 0, end = 0
            t.getLineStart(&a, end: &next, contentsEnd: &end, for: m.range)
            out.append(NSRange(location: a, length: end - a))
            done = max(next, end)
        }
        return out.count > 40 ? Array(out.prefix(20) + out.suffix(20)) : out
    }
}

/// Matching for the Wallet's words, by UTF-16 place, so what is cut comes from his own text and not from the tidied copy.
enum WalletRx {
    /// Curly quotes made straight, each in its own place
    static func plain(_ t: String) -> NSString {
        String(decoding: t.utf16.map { u -> UInt16 in
            switch u {
            case 0x2018, 0x2019, 0x02BC: return 0x27
            case 0x201C, 0x201D, 0x201E: return 0x22
            default: return u
            }
        }, as: UTF16.self) as NSString
    }
    static func first(_ p: String, _ t: NSString, _ r: NSRange? = nil) -> NSTextCheckingResult? {
        CaptureRx.re(p).firstMatch(in: t as String, options: [.withTransparentBounds, .withoutAnchoringBounds], range: r ?? NSRange(location: 0, length: t.length))
    }
    static func all(_ p: String, _ t: NSString) -> [NSTextCheckingResult] {
        CaptureRx.re(p).matches(in: t as String, options: [], range: NSRange(location: 0, length: t.length))
    }
    static func blank(_ t: NSString, _ r: NSRange) -> Bool {
        t.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: [], range: r).location == NSNotFound
    }
}
