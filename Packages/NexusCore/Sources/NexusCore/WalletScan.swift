import Foundation

/// His words while they are being placed: what is taken is blotted out, so a thing is never read twice and what is left can be judged.
struct WalletScan {
    let words: String
    let today: String
    /// quotes straight, what is taken as U+0001
    private(set) var t: NSString
    private(set) var taken: [NSRange] = []
    private let raw: NSString

    init(_ words: String, _ today: String = Days.today()) {
        self.words = words
        self.today = today
        raw = words as NSString
        t = WalletRx.plain(words)
    }

    func text(_ r: NSRange) -> String { raw.substring(with: r) }
    func match(_ p: String) -> NSTextCheckingResult? { WalletRx.first(p, t) }
    func has(_ p: String) -> Bool { match(p) != nil }
    func peek(_ p: String) -> String? { match(p).map { text($0.range(at: 1)) } }

    mutating func take(_ r: NSRange) {
        guard r.length > 0 else { return }
        t = t.replacingCharacters(in: r, with: String(repeating: "\u{1}", count: r.length)) as NSString
        taken.append(r)
    }
    /// all of `r` but the words in `keep`
    mutating func takeKeeping(_ r: NSRange, _ keep: NSRange) {
        guard keep.location != NSNotFound else { return take(r) }
        take(NSRange(location: r.location, length: keep.location - r.location))
        let end = keep.location + keep.length
        take(NSRange(location: end, length: r.location + r.length - end))
    }
    mutating func drop(_ p: String) {
        for m in WalletRx.all(p, t) { take(m.range) }
    }
    /// The first group of the match, all of which is taken
    mutating func value(_ p: String) -> String? {
        guard let m = match(p) else { return nil }
        let v = text(m.range(at: 1))
        take(m.range)
        return v
    }
    /// "pin 0000", "pin for the card is 0000" (`about` has the one group for what stands between, which stays)
    mutating func labelled(_ names: String, _ about: String, _ shape: String) -> String? {
        let says = #"(?:\s*(?:is\s*:|is(?=\s)|was(?=\s)|=|:|[–—#-](?=\s)))?\s*"#
        guard let m = match("(?i)\(WalletGuess.edge)\(names)\(WalletGuess.stop)\(about)\(says)\(shape)") else { return nil }
        let v = m.range(at: about.isEmpty ? 1 : 2)
        let out = text(v)
        if about.isEmpty { take(m.range) } else { takeKeeping(m.range, m.range(at: 1)) }
        return out
    }

    /// What a label belongs to, and where its value starts: "password for my gmail is x" (the group), or "password for gmail x", with a
    /// word we know, since any other could be the value itself.
    func belongs(_ m: NSTextCheckingResult, _ group: Int) -> (about: NSRange, from: Int) {
        let from = m.range.location + m.range.length, about = m.range(at: group)
        guard about.location == NSNotFound, let more = WalletRx.first(#"(?i)\G(?:for|to|of|on)\s+(?:(?:my|the)\s+)?([\p{L}-]+)\s+"#, t, NSRange(location: from, length: t.length - from)),
              WalletVocabulary.knows(text(more.range(at: 1))) else { return (about, from) }
        return (more.range(at: 1), from + more.range.length)
    }

    /// A password from here on: one word as it is written, or all that stands in quotes. A comma after it goes on with the sentence.
    func secret(_ from: Int) -> (text: String, end: Int, quoted: Bool)? {
        let r = NSRange(location: from, length: t.length - from)
        if let m = WalletRx.first(#"\G"([^"\n]+)"(?=[\s,.;]|$)"#, t, r) { return (text(m.range(at: 1)), from + m.range.length, true) }
        guard let m = WalletRx.first(#"\G[^\s\x{0001}]+"#, t, r) else { return nil }
        var v = m.range
        while v.length > 1, [",", ";"].contains(t.substring(with: NSRange(location: v.location + v.length - 1, length: 1))) { v.length -= 1 }
        return (text(v), v.location + v.length, false)
    }
    /// What follows, up to the next thing that has a name
    func rest(_ from: Int, _ until: String) -> WalletLeft {
        let r = NSRange(location: from, length: t.length - from)
        let end = WalletRx.first(until, t, r)?.range.location ?? t.length
        return WalletLeft(t.substring(with: NSRange(location: from, length: end - from)))
    }
    var left: WalletLeft { WalletLeft(t as String) }

    // MARK: dates

    private static let months = "jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec"
    private static let month = "(\(months))[a-z]*\\.?"
    static func iso(_ y: Int, _ m: Int, _ d: Int) -> String? {
        let t = String(format: "%04d-%02d-%02d", y, m, d)
        guard (1900...2100).contains(y), (1...12).contains(m), (1...31).contains(d), let date = WalletTimes.date(t), WalletTimes.day(of: date) == t else { return nil }
        return t
    }
    /// The date after `names`. `past`: two digits of a year are not in the future. `bare`: a day without a year or a label will do.
    mutating func date(_ names: String, past: Bool = false, bare: Bool = false) -> String? {
        // (each piece with its type: together they took the Mac's compiler 18 s)
        let bareHead: String = "\(names)\\s*\(WalletGuess.edge)"
        let namedHead: String = "\(names)\(WalletGuess.stop)(?:\\s+date)?\\s*(?:is|on|:|=|-)?\\s*"
        let head: String = "(?i)\(WalletGuess.edge)" + (bare ? bareHead : namedHead)
        let end = WalletGuess.stop, today = self.today
        func year(_ t: String) -> Int {
            let y: Int = Int(t) ?? 0, now: Int = Int(today.prefix(4)) ?? 0
            guard t.count == 2 else { return y }
            return past && 2000 + y > now ? 1900 + y : 2000 + y
        }
        func next(_ m: Int, _ d: Int) -> String? {
            let y = Int(today.prefix(4)) ?? 0
            guard let t = Self.iso(y, m, d) else { return nil }
            return t < today ? Self.iso(y + 1, m, d) : t
        }
        let named = Self.months.split(separator: "|").map(String.init)
        func number(_ t: String) -> Int { (named.firstIndex(of: String(t.lowercased().prefix(3))) ?? -1) + 1 }
        func n(_ t: String) -> Int { Int(t) ?? 0 }
        typealias Read = ([String]) -> String?
        let iso: Read = { g in Self.iso(year(g[0]), n(g[1]), n(g[2])) }
        let dayFirst: Read = { g in Self.iso(year(g[2]), n(g[1]), n(g[0])) }
        let dayMonth: Read = { g in Self.iso(year(g[2]), number(g[1]), n(g[0])) }
        let monthDay: Read = { g in Self.iso(year(g[2]), number(g[0]), n(g[1])) }
        let dayMonthNext: Read = { g in next(number(g[1]), n(g[0])) }
        let monthDayNext: Read = { g in next(number(g[0]), n(g[1])) }
        let word: Read = { g in Days.add(today, g[0].lowercased() == "tomorrow" ? 1 : 0) }
        let shapes: [(String, Read)] = [
            (#"(20\d\d|19\d\d)-(\d\d)-(\d\d)"#, iso),
            // (day first, as he writes it)
            (#"(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d\d)"#, dayFirst),
            ("(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?\(Self.month),?\\s+(\\d{4})", dayMonth),
            ("\(Self.month)\\s+(\\d{1,2})(?:st|nd|rd|th)?,?\\s+(\\d{4})", monthDay),
        ]
        let short: [(String, Read)] = !bare ? [] : [
            ("(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?\(Self.month)", dayMonthNext),
            ("\(Self.month)\\s+(\\d{1,2})(?:st|nd|rd|th)?", monthDayNext),
            ("(today|tonight|tomorrow)", word),
        ]
        // (with more digits after it, "2 jan" is not all there is)
        for (i, (p, read)) in (shapes + short).enumerated() {
            let tail: String = i < shapes.count ? "" : "(?!,?\\s+\\d{3})"
            guard let m = match(head + p + end + tail) else { continue }
            let parts: [String] = (1..<m.numberOfRanges).map { text(m.range(at: $0)) }
            guard let d = read(parts) else { continue }
            take(m.range)
            return d
        }
        return nil
    }

    /// When a card runs out, as its box has it ("03/31"). `alone`: without a word that says so.
    mutating func expiry(_ alone: Bool) -> String? {
        let label = #"(?:expiry(?: date)?|expires?(?: on| in)?|expiring|exp|valid(?: (?:thru|through|till|until|upto|up to))?|good thru|thru|runs out(?: in)?)"#
        let date = "(\\d{1,2}\\s?[/-]\\s?(?:20)?\\d{2}|\\d{4}|\\d{2} \\d{2}|\(Self.months.replacingOccurrences(of: "|", with: #"[a-z]*\.?\s+20\d\d|"#))[a-z]*\\.?\\s+20\\d\\d)(?![\\p{L}\\p{N}/-])"
        if let m = match("(?i)\(WalletGuess.edge)\(label)(?![\\p{L}\\p{N}])\\s*(?:is|:|=|\\.|-)?\\s*\(date)"), let e = Self.expiry(text(m.range(at: 1)), today) {
            take(m.range)
            return e
        }
        guard alone, let m = match(#"(?<![\p{L}\p{N}/.-])(\d{1,2}/(?:20)?\d{2})(?![\p{L}\p{N}/.-])"#), let e = Self.expiry(text(m.range(at: 1)), today) else { return nil }
        take(m.range)
        return e
    }
    /// Only a month a card could have; else it stays unread, since this field is shown.
    static func expiry(_ t: String, _ today: String) -> String? {
        var typed = t
        if let l = t.first, l.isLetter {
            guard let i = months.split(separator: "|").firstIndex(where: { t.lowercased().hasPrefix($0) }) else { return nil }
            typed = String(format: "%02d/", i + 1) + t.suffix(2)
        }
        let shown = WalletCard.expiryTyped(typed)
        guard let e = WalletCard.expiryStored(shown), let y = Int(e.prefix(4)), let now = Int(today.prefix(4)), (now - 15...now + 25).contains(y) else { return nil }
        return shown
    }
}

/// The words that found no place, and whether they may be shown.
struct WalletLeft {
    let places: [(word: String, at: Int)]
    private let isPlain: Bool

    /// Words that carry nothing themselves
    private static let small: Set<String> = [
        "my", "the", "a", "an", "is", "are", "was", "and", "or", "for", "of", "on", "in", "at", "to", "with", "it", "its", "this", "that", "these", "those", "here", "here's",
        "number", "no", "num", "please", "thanks", "ok", "okay", "hey", "new", "i", "me", "add", "save", "put", "keep", "store", "expiry", "expires", "valid", "date", "name", "also", "just",
    ]

    init(_ t: String) {
        let n = t as NSString
        var out: [(String, Int)] = [], plain = true
        for m in WalletRx.all(#"[^\s\x{0001}]+"#, n) {
            let raw = n.substring(with: m.range), w = Self.bare(raw)
            if w.isEmpty {
                // a few signs between words are nothing; "@#$" may be the end of a password
                if raw.count > 1, raw.contains(where: { "@#$%^*_=+~\\|<>{}[]".contains($0) }) { plain = false }
                continue
            }
            if Self.small.contains(w.lowercased()) { continue }
            out.append((w, m.range.location))
        }
        places = out
        let numbers = "(?:zero|oh|one|two|three|four|five|six|seven|eight|nine)"
        isPlain = plain && !out.contains { Self.isRandom($0.0) }
            && WalletRx.first(#"\d(?:[\s\-./:,]*\d){2,}"#, n) == nil
            && WalletRx.first("(?i)\(WalletGuess.edge)\(WalletGuess.secretWord)\(WalletGuess.stop)", n) == nil
            && WalletRx.first("(?i)\(WalletGuess.edge)\(numbers)(?:[\\s,-]+\(numbers)){2,}\(WalletGuess.stop)", n) == nil
    }
    var words: [String] { places.map(\.word) }
    var isClean: Bool { isPlain }
    func phrase(_ most: Int) -> String { words.count > most ? "" : words.joined(separator: " ") }
    func without(_ drop: Set<String>) -> String { words.filter { !drop.contains($0.lowercased()) }.joined(separator: " ") }
    static func isSmall(_ w: String) -> Bool { small.contains(w.lowercased()) }

    static func bare(_ w: String) -> String {
        w.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?()\"'“”‘’-–—/&+|").union(.symbols).subtracting(CharacterSet(charactersIn: "$^=~`<>")))
    }
    /// Not a word anybody says: letters and digits together, a sign inside, capitals inside, or no vowel.
    static func isRandom(_ w: String) -> Bool {
        let t = bare(w)
        guard !WalletVocabulary.knows(t) else { return false }
        let letters = t.filter(\.isLetter), digits = t.filter(\.isNumber)
        if !letters.isEmpty, !digits.isEmpty { return WalletRx.first(#"(?i)^(?:\d{1,2}(?:st|nd|rd|th|am|pm|gb?)|[a-z]\d|\d[a-z])$"#, t as NSString) == nil }
        if t.contains(where: { !$0.isLetter && !$0.isNumber && !"'’.-/&".contains($0) }) { return true }
        if letters.isEmpty { return digits.count >= 3 }
        if WalletRx.first(#"\p{Ll}\p{Lu}"#, t as NSString) != nil { return true }
        if t.count > 20 { return true }
        return letters.count > 4 && letters.allSatisfy(\.isASCII) && !letters.lowercased().contains { "aeiouy".contains($0) }
    }
}

/// The words we know. A hidden note's title is made of these alone, so a word that is not here is never shown by mistake.
enum WalletVocabulary {
    static func knows(_ w: String) -> Bool { known.contains(w.lowercased().replacingOccurrences(of: "’", with: "'")) }
    /// A word that only leads to a value
    static func isLink(_ w: String) -> Bool { WalletLeft.isSmall(w) || WalletRx.first("(?i)^(?:\(WalletGuess.secretWord)|user|username|email|login|pass)$", w as NSString) != nil }

    private static let known: Set<String> = Set("""
        netflix spotify youtube google gmail github gitlab apple icloud amazon flipkart facebook instagram whatsapp twitter reddit linkedin discord telegram snapchat tiktok pinterest \
        microsoft outlook office onedrive dropbox notion slack zoom steam epic playstation xbox nintendo minecraft roblox disney hotstar prime hulu openai chatgpt claude anthropic figma \
        canva adobe paypal paytm phonepe uber ola airbnb booking irctc indigo emirates stripe aws azure cloudflare vercel heroku docker npm wordpress wikipedia duolingo khan coursera \
        udemy kindle audible yahoo proton bitwarden nexus \
        wifi wi-fi router network internet broadband modem hotspot guest home house flat apartment office work school college university library lab hostel hotel gym club pool bank locker \
        safe door gate front back garage main car bike scooter bus train metro flight travel trip holiday cinema shop store hospital clinic doctor dentist pharmacy insurance \
        phone mobile laptop computer tablet ipad iphone mac windows pc tv printer camera watch sim email mail account website site app login portal server database admin \
        card cards debit credit atm visa passport licence license id pan aadhaar aadhar voter student staff membership member loyalty gift boarding pass ticket receipt warranty bill invoice \
        certificate document contract policy vaccine prescription blood group tax photo picture screenshot scan copy manual family personal joint savings salary business spare old emergency \
        hdfc icici sbi kotak hsbc citi \
        password passcode pin code codes key keys recovery backup setup cycle bag suitcase cupboard drawer mum dad
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Printed on cards, never somebody's name
    static let onCards: Set<String> = ["valid", "thru", "from", "until", "month", "year", "expires", "end", "platinum", "gold", "silver", "classic", "titanium", "signature", "infinite", "world", "elite", "rewards", "international", "electronic", "use", "only", "authorized", "authorised", "contactless", "mastercard", "rupay", "maestro", "american", "express", "discover", "select", "premium", "limited", "ltd", "millennia", "regalia", "cvv", "since"]

    private static let banks: [(String, String)] = [
        ("hdfc", "HDFC"), ("icici", "ICICI"), ("sbi|state bank of india", "SBI"), ("axis", "Axis"), ("kotak", "Kotak"), ("yes bank", "Yes Bank"), ("idfc(?: first)?", "IDFC First"), ("indusind", "IndusInd"),
        ("pnb|punjab national", "PNB"), ("bank of baroda|bob", "Bank of Baroda"), ("canara", "Canara"), ("union bank", "Union Bank"), ("federal bank", "Federal Bank"), ("rbl", "RBL"), ("hsbc", "HSBC"),
        ("citi(?:bank)?", "Citi"), ("standard chartered", "Standard Chartered"), ("barclays", "Barclays"), ("lloyds", "Lloyds"), ("natwest", "NatWest"), ("santander", "Santander"), ("monzo", "Monzo"),
        ("revolut", "Revolut"), ("wise", "Wise"), ("chase", "Chase"), ("bank of america", "Bank of America"), ("wells fargo", "Wells Fargo"), ("capital one", "Capital One"), ("dbs", "DBS"), ("niyo", "Niyo"),
        ("emirates nbd", "Emirates NBD"), ("jupiter", "Jupiter"),
    ]
    static func bank(_ t: NSString) -> (name: String, range: NSRange)? {
        for (p, n) in banks {
            if let m = WalletRx.first("(?i)\(WalletGuess.edge)(?:\(p))(?:\\s+bank)?\(WalletGuess.stop)", t) { return (n, m.range) }
        }
        return nil
    }

    static let codes: [String: String] = ["IND": "India", "GBR": "United Kingdom", "USA": "United States", "CAN": "Canada", "AUS": "Australia", "NZL": "New Zealand", "ARE": "United Arab Emirates", "SGP": "Singapore", "FRA": "France",
                                          "D<<": "Germany", "ESP": "Spain", "ITA": "Italy", "JPN": "Japan", "PAK": "Pakistan", "BGD": "Bangladesh", "LKA": "Sri Lanka", "NPL": "Nepal", "SAU": "Saudi Arabia", "QAT": "Qatar", "OMN": "Oman", "KWT": "Kuwait",
                                          "NLD": "Netherlands", "IRL": "Ireland", "CHE": "Switzerland", "ZAF": "South Africa"]
    private static let countries: [(String, String)] = [("india|indian", "India"), ("uk|british|united kingdom", "United Kingdom"), ("us|usa|american|united states", "United States"), ("canada|canadian", "Canada"), ("australian?", "Australia"),
                                                        ("uae|dubai", "United Arab Emirates"), ("singapore", "Singapore"), ("schengen", "Schengen"), ("japan|japanese", "Japan"), ("france|french", "France"), ("germany|german", "Germany")]
    static func country(_ t: NSString) -> (name: String, range: NSRange)? {
        for (p, n) in countries {
            // ("us" is a word too)
            let ci = p.hasPrefix("us|") ? "(?:US|USA|us(?= (?:visa|passport))|(?i:american|united states))" : "(?i:\(p))"
            if let m = WalletRx.first("\(WalletGuess.edge)\(ci)\(WalletGuess.stop)", t) { return (n, m.range) }
        }
        return nil
    }
}
