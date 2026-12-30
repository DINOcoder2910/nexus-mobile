import Foundation

/// Page alerts (Dec 27 2026, the laptop's; nexus docs/data-format.md "Page alerts"): he is told when a web page changes. The computer at
/// home looks at the pages; this device makes, lists and changes the alerts through the shared backend (`pageAlerts`, `pageAlertMake`…),
/// so the files and the words are the laptop's. Here is what the screens need of it: the answers read, which choices fit a page, and
/// which finds this device still has to tell.
public enum PageAlerts {
    // MARK: a page as it was looked at

    public struct Block: Equatable, Identifiable, Sendable {
        public var id: String { path }
        public var path: String
        public var words: String
        public var head: Bool
        public var price: String?
    }

    /// `pageAlertLook`: what the page says now, or why it can't be watched.
    public struct Look: Equatable, Sendable {
        public var title = ""
        /// the price in words ("₹8,499")
        public var price: String?
        public var stock: Bool?
        public var blocks: [Block] = []
        /// it can't be watched, and this is why
        public var why: String?

        public init(title: String = "", price: String? = nil, stock: Bool? = nil, blocks: [Block] = [], why: String? = nil) {
            self.title = title; self.price = price; self.stock = stock; self.blocks = blocks; self.why = why
        }

        public init(_ v: JSONValue) {
            title = v["title"]?.string ?? ""
            price = v["price"]?["words"]?.string
            stock = v["stock"]?.bool
            var had = Set<String>()
            blocks = (v["blocks"]?.array ?? []).compactMap { b in
                guard let p = b["path"]?.string, let w = b["words"]?.string, !w.isEmpty, had.insert(p).inserted else { return nil }
                return Block(path: p, words: w, head: b["head"]?.bool == true, price: PageAlerts.priceWords(b["price"]))
            }
            why = PageAlerts.refusal(v)
        }
    }

    static func priceWords(_ v: JSONValue?) -> String? { v?["words"]?.string ?? v?.string }

    /// The backend's reason a page can't be watched, nil when it can.
    public static func refusal(_ v: JSONValue) -> String? {
        guard v["watch"]?.bool == false else { return nil }
        let w = v["why"]?.string ?? ""
        return w.isEmpty ? "Nexus can't watch this page." : w
    }

    // MARK: what to tell him of

    public enum Choice: String, CaseIterable, Identifiable, Sendable {
        case below, drop, stock, any, part, appear, gone
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .below: return "The price is at or below"
            case .drop: return "The price falls"
            case .stock: return "It is back in stock"
            case .any: return "Anything on the page changes"
            case .part: return "One part of the page changes"
            case .appear: return "Words appear"
            case .gone: return "Words go away"
            }
        }
    }

    /// Only those that fit the page: a price or stock it doesn't show isn't offered.
    public static func choices(_ l: Look) -> [Choice] {
        guard l.why == nil else { return [] }
        return Choice.allCases.filter { c in
            switch c {
            case .below, .drop: return l.price != nil
            case .stock: return l.stock != nil
            case .part: return !l.blocks.isEmpty
            case .any, .appear, .gone: return true
            }
        }
    }

    /// The one picked to begin with: sold out waits for stock, a price for a fall, any other page for any change.
    public static func first(_ l: Look) -> Choice { l.stock == false ? .stock : l.price != nil ? .drop : .any }

    public static let everies: [(id: String, words: String)] = [("hour", "Every hour"), ("6h", "Every 6 hours"), ("day", "Every day")]

    /// What the sheet holds.
    public struct Draft: Equatable, Sendable {
        public var choice: Choice
        public var price = ""
        public var words = ""
        public var part: Block?
        public var only = ""
        public var every = "6h"

        public init(_ choice: Choice) { self.choice = choice }

        public init(_ a: Alert) {
            switch a.counts {
            case "below": choice = .below
            case "drop": choice = .drop
            case "stock": choice = .stock
            case "appear": choice = .appear
            case "gone": choice = .gone
            default: choice = a.look["kind"]?.string == "part" ? .part : .any
            }
            price = a.limit.map(PageAlerts.plain) ?? ""
            words = a.countsText
            if choice == .part { part = Block(path: a.look["path"]?.string ?? "", words: a.look["words"]?.string ?? "", head: false, price: nil) }
            only = a.only
            every = a.every
        }

        /// What is still missing, in words; nil when it can be made.
        public var missing: String? {
            switch choice {
            case .below: return (PageAlerts.amount(price) ?? 0) > 0 ? nil : "Type the price to wait for."
            case .part: return part == nil ? "Choose the part of the page." : nil
            case .appear, .gone: return trimmed(words).isEmpty ? "Type the words to look for." : nil
            default: return nil
            }
        }

        /// `look`, `counts`, `only` and `every` as the backend takes them. `was`: the alert being changed, whose watched part or price
        /// stays as it was while the choice does (a price picked on the laptop, words looked for in one part).
        public func fields(was: Alert? = nil) -> [(String, JSONValue)] {
            var look: JSONValue = .object([("kind", .string("page"))])
            var counts: [(String, JSONValue)] = [("kind", .string(choice == .part ? "any" : choice.rawValue))]
            switch choice {
            case .below:
                look = .object([("kind", .string("price"))])
                counts.append(("price", .number(PageAlerts.amount(price) ?? 0)))
            case .drop: look = .object([("kind", .string("price"))])
            case .part: look = .object([("kind", .string("part")), ("path", .string(part?.path ?? "")), ("words", .string(part?.words ?? ""))])
            case .appear, .gone: counts.append(("words", .string(trimmed(words))))
            case .stock, .any: break
            }
            if let was {
                let old = Draft(was)
                let prices: Set<Choice> = [.below, .drop]
                if (old.choice == choice && old.part == part) || (prices.contains(choice) && prices.contains(old.choice)) { look = was.look }
            }
            return [("look", look), ("counts", .object(counts)), ("only", .string(trimmed(only))), ("every", .string(every))]
        }

        private func trimmed(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// A price as he types it: "7,000", "₹7000", "12.50", "12,50".
    public static func amount(_ t: String) -> Double? {
        var s = String(t.filter { $0.isASCII && $0.isNumber || $0 == "." || $0 == "," })
        while let l = s.last, l == "." || l == "," { s.removeLast() }
        while let f = s.first, f == "." || f == "," { s.removeFirst() }
        if let i = s.lastIndex(where: { $0 == "." || $0 == "," }) {
            let mark = s[i], after = s.distance(from: i, to: s.endIndex) - 1
            // the last mark is the decimal one unless it groups thousands: three digits after it, or it stands there twice
            let groups = s.filter { $0 == mark }.count > 1 || (after == 3 && !(mark == "." && s.contains(",")))
            let whole = s[..<i].filter(\.isNumber), rest = s[s.index(after: i)...]
            s = groups ? String(whole + rest) : whole + "." + rest
        }
        return Double(s)
    }

    static func plain(_ n: Double) -> String { n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n) }

    // MARK: an alert as listed

    public struct Change: Equatable, Identifiable, Sendable {
        public var id: String
        public var at: Double
        public var kind: String
        public var words: String
        public var detail: String
        public var was: String
        public var now: String
        public var lines: [[String]]
        /// false: found, but not what he asked for (`why`)
        public var told: Bool
        public var why: String

        init?(_ v: JSONValue) {
            guard let id = v["id"]?.string, !id.isEmpty else { return nil }
            func s(_ k: String) -> String { v[k]?.string ?? "" }
            self.id = id
            at = v["at"]?.number ?? 0
            kind = s("kind"); words = s("words"); detail = s("detail"); was = s("was"); now = s("now"); why = s("why")
            lines = (v["lines"]?.array ?? []).map { [$0["was"]?.string ?? "", $0["now"]?.string ?? ""] }
            told = v["told"]?.bool == true
        }

        /// was and now, line by line; the change's own two when it keeps no lines
        public var pairs: [[String]] { !lines.isEmpty ? lines : was.isEmpty && now.isEmpty ? [] : [[was, now]] }
    }

    public struct Alert: Equatable, Identifiable, Sendable {
        public var id: String
        public var url: String
        public var title: String
        public var look: JSONValue
        public var counts: String
        public var limit: Double?
        public var countsText: String
        /// "the price falls"
        public var countsWords: String
        public var only: String
        public var every: String
        public var on: Bool
        public var made: Double
        public var unseen: Int
        /// the value now in words; nil for "any change", which has none
        public var now: String?
        public var lookedAt: Double?
        public var checking: Bool
        public var error: String?
        public var changes: [Change]

        public init?(_ v: JSONValue) {
            guard let id = v["id"]?.string, let url = v["url"]?.string, !id.isEmpty else { return nil }
            self.id = id
            self.url = url
            title = v["title"]?.string ?? ""
            look = v["look"] ?? .object([])
            counts = v["counts"]?["kind"]?.string ?? "any"
            limit = v["counts"]?["price"]?.number
            countsText = v["counts"]?["words"]?.string ?? ""
            countsWords = v["countsWords"]?.string ?? ""
            only = v["only"]?.string ?? ""
            every = v["every"]?.string ?? "6h"
            on = v["on"]?.bool != false
            made = v["made"]?.number ?? 0
            unseen = Int(v["unseen"]?.number ?? 0)
            let st = v["state"]
            // until the first look: what the page said when the alert was made
            now = st?["now"]?.string ?? v["first"]?["now"]?.string
            lookedAt = st?["at"]?.number
            checking = st?["checking"]?.bool == true
            error = st?["error"]?["words"]?.string
            changes = (v["changes"]?.array ?? []).compactMap(Change.init)
        }

        /// What is out of the ordinary with it, in words.
        public var trouble: String? {
            if !on { return "Paused" }
            if let error, !error.isEmpty { return error }
            return checking ? "Something changed. Looking once more to be sure." : nil
        }

        /// when it was last looked at
        public func looked(_ nowMs: Double) -> String { lookedAt.map { "Looked \(PageAlerts.ago($0, nowMs))" } ?? "Not looked at yet" }

        /// its newest change that he was told of
        public var newest: Change? { changes.first(where: \.told) }
    }

    /// `pageAlerts` as the list shows it: changed and unseen first, the newest change on top, then the rest as they were made.
    public static func list(_ v: JSONValue) -> [Alert] {
        let all = (v["items"]?.array ?? []).compactMap(Alert.init)
        func at(_ a: Alert) -> Double { a.newest?.at ?? 0 }
        return all.filter { $0.unseen > 0 }.sorted { at($0) != at($1) ? at($0) > at($1) : $0.made > $1.made }
            + all.filter { $0.unseen == 0 }.sorted { $0.made > $1.made }
    }

    public static func ago(_ at: Double, _ now: Double) -> String {
        let m = Int(max(0, now - at) / 60_000)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if m < 48 * 60 { return "\(m / 60) h ago" }
        return "\(m / 1440) days ago"
    }

    // MARK: telling

    public struct Notice: Equatable, Sendable {
        /// the notification's own id in iOS
        public var id: String
        public var title: String
        public var body: String
        /// the page, or the list when several came at once
        public var link: String
        /// what counts as told once it is sent
        public var keys: [String]
    }

    /// found longer ago than this is no news on a device that was off
    static let tellMs: Double = 3 * 86_400_000
    public static let listLink = "nexus://pagealerts"

    /// What the looks found that this device hasn't told yet, by the laptop's rules (pagealerts.rs `page_notices`): each once, one notice
    /// for more than three.
    public static func notices(_ v: JSONValue, now: Double, told: Set<String>) -> [Notice] {
        var l: [(Alert, Change)] = []
        for a in (v["items"]?.array ?? []).compactMap(Alert.init) {
            for c in a.changes where c.told && c.at >= now - tellMs && !told.contains("pa:" + c.id) { l.append((a, c)) }
        }
        l.sort { $0.1.at > $1.1.at }
        if l.count <= 3 {
            return l.map { a, c in
                Notice(id: "pa:" + c.id, title: c.words, body: [c.detail, c.why].filter { !$0.isEmpty }.joined(separator: "\n"), link: a.url, keys: ["pa:" + c.id])
            }
        }
        let more = l.count - 4
        let body = l.prefix(4).map(\.1.words).joined(separator: "\n") + (more > 0 ? "\nand \(more) more" : "")
        return [Notice(id: "pa:many:\(Int(now / 1000))", title: "\(l.count) of your pages changed", body: body, link: listLink, keys: l.map { "pa:" + $0.1.id })]
    }

    /// The link a notice's tap follows: its page in the Browser, or the list.
    public static func tap(_ link: String) -> URL? {
        if link == listLink { return URL(string: link) }
        guard SourceCard.isWeb(link) else { return nil }
        var c = URLComponents()
        c.scheme = "nexus"
        c.host = "browser"
        c.queryItems = [URLQueryItem(name: "url", value: link)]
        // (a + in a query is a space to some readers)
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    /// The page `nexus://browser?url=…` asks for: web addresses only.
    public static func page(_ u: URL) -> URL? {
        guard u.scheme == "nexus", u.host == "browser",
              let t = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              SourceCard.isWeb(t) else { return nil }
        return URL(string: t)
    }
}
