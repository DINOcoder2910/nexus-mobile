import Foundation

/// A card of something to watch, hear or read (nexus docs/data-format.md "A card of something to read, watch or hear"): what it is, a
/// YouTube video's id, a moment in its words, where he stopped, and how a web address is read. The laptop's desktop/src/sources
/// (link.ts, time.ts, player.ts, make.ts), with nothing of the screen in it.
public enum SourceCard {
    public enum What: String, Equatable, Sendable { case video, sound, page, book }

    // MARK: addresses

    /// The one web address of a paste or a drop (nil: other words, or more than one).
    public static func linkOnly(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.utf16.count < 2000, t.range(of: #"^(?i:https?)://[^\s/]+\.[^\s]+$"#, options: .regularExpression) != nil else { return nil }
        return t
    }

    private static func parts(_ url: String?) -> (host: String, path: String, query: String)? {
        guard let url, let r = url.range(of: #"^(?i:https?)://"#, options: .regularExpression) else { return nil }
        var rest = url[r.upperBound...]
        if let h = rest.firstIndex(of: "#") { rest = rest[..<h] }
        let end = rest.firstIndex { "/?".contains($0) } ?? rest.endIndex
        var host = String(rest[..<end]).lowercased()
        if let a = host.lastIndex(of: "@") { host = String(host[host.index(after: a)...]) }
        if let c = host.firstIndex(of: ":") { host = String(host[..<c]) }
        guard !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let tail = rest[end...]
        guard let q = tail.firstIndex(of: "?") else { return (host, String(tail), "") }
        return (host, String(tail[..<q]), String(tail[tail.index(after: q)...]))
    }
    private static func param(_ query: String, _ k: String) -> String? {
        for p in query.split(separator: "&") where p.hasPrefix(k + "=") { return String(p.dropFirst(k.count + 1)) }
        return nil
    }

    public static func siteOf(_ url: String?) -> String { parts(url)?.host ?? "" }

    public static func youtubeId(_ url: String?) -> String? {
        guard let p = parts(url) else { return nil }
        var id: String?
        if p.host == "youtu.be" {
            id = p.path.split(separator: "/").first.map(String.init)
        } else if p.host == "youtube.com" || p.host == "youtube-nocookie.com" || p.host.hasSuffix(".youtube.com") {
            let bits = p.path.split(separator: "/").map(String.init)
            if bits.first == "watch" { id = param(p.query, "v") }
            else if bits.count > 1, ["shorts", "live", "embed", "v"].contains(bits[0]) { id = bits[1] }
        }
        guard let id, id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil else { return nil }
        return id
    }

    /// A podcast's own address, not an episode's: its episodes are there to pick from.
    public static func isShow(_ url: String?) -> Bool {
        let u = url ?? ""
        func has(_ p: String) -> Bool { u.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(#"^https://podcasts\.apple\.com/.*/id\d+"#) { return !has(#"[?&]i=\d"#) }
        return has(#"(\.(rss|xml)|/(feed|rss)/?)([?#]|$)"#)
    }

    /// The second a link starts at: `t=754`, `t=754s`, `t=12m34s`, `start=754`.
    public static func starts(_ url: String?) -> Double? {
        guard let p = parts(url), let t = param(p.query, "t") ?? param(p.query, "start"), !t.isEmpty else { return nil }
        if let n = Double(t) { return n > 0 ? n : nil }
        var sum = 0.0, n = ""
        for c in t {
            if c.isASCII, c.isNumber { n.append(c); continue }
            guard let v = Double(n), let k = ["h": 3600.0, "m": 60, "s": 1][String(c)] else { return nil }
            sum += v * k
            n = ""
        }
        return n.isEmpty && sum > 0 ? sum : nil
    }

    // MARK: what a card is of

    /// What a card is of, to watch, hear or read (nil: a note of his own, or words from a file).
    public static func what(_ n: CardNote?) -> What? {
        guard let n, !n.missing else { return nil }
        if youtubeId(n.url) != nil { return .video }
        if n.sound != nil { return .sound }
        if n.url != nil { return .page }
        if n.mark == nil, BookPage.opens(n.source ?? "") { return .book }
        return nil
    }

    public static func isWeb(_ s: String?) -> Bool {
        let l = (s ?? "").lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://")
    }

    /// Its picture: a web address or a file of the data folder; a video without one has YouTube's own.
    public static func picture(_ n: CardNote) -> String? {
        n.pic ?? youtubeId(n.url).map { "https://i.ytimg.com/vi/\($0)/hqdefault.jpg" }
    }

    /// Who it is by, else where it is.
    public static func by(_ n: CardNote) -> String {
        if let b = n.by, !b.isEmpty { return b }
        return what(n) == .video ? "YouTube" : siteOf(n.url ?? n.sound)
    }

    /// A book's name out of its path.
    public static func fileName(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    // MARK: moments in its words

    public static func clock(_ s: Double) -> String { CardNote.clock(s.isFinite ? s : 0) }
    /// `[12:34](#t=754)`
    public static func timeLink(_ secs: Double) -> String { "[\(clock(secs))](#t=\(max(0, Int(secs))))" }

    public struct Moment: Equatable, Sendable {
        /// the link whole, and the time shown of it, in UTF-16 units
        public var link: NSRange
        public var shown: NSRange
        public var at: Double
        public var words: String
    }
    /// The moments of a card's words, in their order.
    public static func moments(_ s: String) -> [Moment] {
        guard s.contains("](#t="), let re = try? NSRegularExpression(pattern: #"\[([\d:]+)\]\(#t=(\d{1,7})\)"#) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let at = Double(ns.substring(with: m.range(at: 2))) else { return nil }
            return Moment(link: m.range, shown: m.range(at: 1), at: at, words: ns.substring(with: m.range(at: 1)))
        }
    }

    /// Words shown plain, with their moments as times: "12:34 what he wrote".
    public static func plainTimes(_ s: String) -> String {
        s.replacingOccurrences(of: #"\[([\d:]+)\]\(#t=\d+\)"#, with: "$1", options: .regularExpression)
    }

    /// The card's words with a line put after them (one moment right under another).
    public static func withLine(_ words: String, _ line: String) -> String {
        var w = words
        while let c = w.last, c.isWhitespace { w.removeLast() }
        guard !w.isEmpty else { return line }
        func timed(_ s: String) -> Bool { s.range(of: #"^\[[\d:]+\]\(#t=\d+\)"#, options: .regularExpression) != nil }
        let last = w.components(separatedBy: "\n").last ?? ""
        return w + (timed(line) && timed(last) ? "\n" : "\n\n") + line
    }

    // MARK: where he stopped

    /// Where he stopped in each card's video or episode, by its id: kept on this device, the last 200.
    public struct Heard: Equatable, Sendable {
        public private(set) var at: [String: [Double]]
        public init(_ at: [String: [Double]] = [:]) { self.at = at.filter { $0.value.count == 2 } }

        public func to(_ id: String) -> Double { at[id]?[0] ?? 0 }
        /// Keeps it (under a second: from the start again).
        public mutating func keep(_ id: String, _ t: Double, now: Double) {
            guard !id.isEmpty, t.isFinite else { return }
            at[id] = nil
            if t >= 1 { at[id] = [t.rounded(.down), now] }
            if at.count > 200 {
                at = Dictionary(uniqueKeysWithValues: at.sorted { $0.value[1] > $1.value[1] }.prefix(200).map { ($0.key, $0.value) })
            }
        }
    }

    /// Where Play starts: where he stopped, unless that is the very end; else the second the card or its link names.
    public static func start(_ n: CardNote, heard: Double) -> Double {
        if heard >= 1, n.length.map({ heard < $0 - 5 }) ?? true { return heard }
        return n.at ?? starts(n.url) ?? 0
    }

    public static let speeds: [Double] = [1, 1.25, 1.5, 1.75, 2]
    public static func nextSpeed(_ s: Double) -> Double {
        guard let i = speeds.firstIndex(of: s) else { return 1 }
        return speeds[(i + 1) % speeds.count]
    }
    /// "1×", "1.25×"
    public static func speedWords(_ s: Double) -> String { (s == s.rounded() ? String(Int(s)) : String(s)) + "×" }

    // MARK: reading an address

    public struct Episode: Equatable, Sendable {
        public var title: String
        public var by: String?
        public var pic: String?
        public var length: Double?
        public var sound: String
        public var url: String
    }

    /// What the backend's `sourceLook` says of an address.
    public struct Look: Equatable, Sendable {
        public var kind: String
        public var url: String
        public var title: String
        public var by: String?
        public var pic: String?
        public var length: Double?
        public var sound: String?
        public var episodes: [Episode]
        public var unread: Bool

        public init?(_ v: JSONValue) {
            guard let kind = v["kind"]?.string else { return nil }
            func s(_ v: JSONValue, _ k: String) -> String? { v[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
            self.kind = kind
            url = s(v, "url") ?? ""
            title = s(v, "title") ?? ""
            by = s(v, "by")
            pic = s(v, "pic")
            length = v["length"]?.number
            sound = s(v, "sound")
            episodes = (v["episodes"]?.array ?? []).compactMap { e in
                guard let sound = s(e, "sound") else { return nil }
                return Episode(title: s(e, "title") ?? "Episode", by: s(e, "by"), pic: s(e, "pic"), length: e["length"]?.number, sound: sound, url: s(e, "url") ?? sound)
            }
            unread = v["unread"]?.bool == true
        }
    }

    /// A page as it was fetched for `sourceLook`.
    public enum Page: Equatable, Sendable {
        case words(String)
        /// it sends him on to another address
        case to(String)
        /// the site said no (404, 403)
        case status(Int)
        /// a file, not a page
        case type(String)
        case none

        var json: JSONValue {
            switch self {
            case .words(let w): return .string(w)
            case .to(let a): return .object([("to", .string(a))])
            case .status(let n): return .object([("status", .number(Double(n)))])
            case .type(let t): return .object([("type", .string(t))])
            case .none: return .null
            }
        }
    }

    /// This build's core opens no web page itself: it is asked with the pages read so far and answers `{want: [addresses]}` until it has
    /// enough, at most `rounds` times. Nil: it never got there. `ask` throws when the core can't (one from before says "unknown command").
    public static func look(_ url: String, rounds: Int = 6, ask: ([(String, JSONValue)]) async throws -> JSONValue,
                            fetch: ([String]) async -> [String: Page]) async throws -> Look? {
        try await handed([("url", .string(url))], rounds: rounds, ask: ask, fetch: fetch).flatMap(Look.init)
    }

    /// Any of the backend's commands that take `pages` (this, and Page alerts'): asked again with what it wants until it answers.
    public static func handed(_ args: [(String, JSONValue)], rounds: Int = 6, ask: ([(String, JSONValue)]) async throws -> JSONValue,
                              fetch: ([String]) async -> [String: Page]) async throws -> JSONValue? {
        var pages: [(String, JSONValue)] = []
        for round in 0...max(0, rounds) {
            let v = try await ask(args + [("pages", .object(pages))])
            guard v["want"] != nil else { return v }
            let have = Set(pages.map(\.0))
            var want: [String] = []
            for a in (v["want"]?.array ?? []).compactMap(\.string) where !have.contains(a) && !want.contains(a) { want.append(a) }
            guard !want.isEmpty, round < rounds else { return nil }
            let got = await fetch(want)
            for a in want { pages.append((a, (got[a] ?? .none).json)) }
        }
        return nil
    }

    /// How far an address is read: a feed (years of episodes) further than a page. The same guess as the backend's.
    public static func most(_ url: String) -> Int {
        ["rss", "feed", "xml"].contains { url.lowercased().contains($0) } ? 12 << 20 : 2 << 20
    }

    /// The title a card of an address has until its site answers.
    public static func guess(_ url: String) -> String { youtubeId(url) != nil ? "YouTube video" : siteOf(url) }

    /// What a card made of a link still lacks, from what its site said: a title he (or Claude) wrote since stays.
    public static func filling(_ now: CardNote, _ v: Look, guess: String) -> [(String, JSONValue)] {
        var out = about(by: now.by == nil ? v.by : nil, pic: now.pic == nil ? v.pic : nil, length: now.length == nil ? v.length : nil, sound: now.sound == nil ? v.sound : nil)
        if now.title == guess, !v.title.isEmpty, v.title != guess { out.append(("title", .string(v.title))) }
        return out
    }
    /// A podcast's card becomes one of its episodes.
    public static func picking(_ e: Episode) -> [(String, JSONValue)] {
        [("title", .string(e.title)), ("url", .string(isShow(e.url) ? e.sound : e.url))] + about(by: e.by, pic: e.pic, length: e.length, sound: e.sound)
    }
    private static func about(by: String?, pic: String?, length: Double?, sound: String?) -> [(String, JSONValue)] {
        var out: [(String, JSONValue)] = []
        if let by { out.append(("by", .string(by))) }
        if let pic { out.append(("pic", .string(pic))) }
        if let length { out.append(("length", .number(length))) }
        if let sound { out.append(("sound", .string(sound))) }
        return out
    }
}
