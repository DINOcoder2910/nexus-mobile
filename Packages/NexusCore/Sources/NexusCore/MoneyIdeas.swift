import Foundation

/// Money's page and an idea's page (nexus `desktop/src/income/{Ideas,StreamPage}.tsx`, `whatistried.ts`): which ideas are being sold, which
/// are worth a look, how far each has got, and the few words said about them. All of it is worked out by the backend (`money`,
/// `moneyTried`); what a core built before Dec 27 2026 leaves out is empty here, and every idea is still listed.
public enum MoneyIdeas {
    /// what is made and written for an idea, counted from the records
    public struct Selling: Equatable, Sendable {
        public var id = "", picture = "", closes = "", planned = ""
        public var samples = 0, emails = 0, bids = 0, sent = 0, back = 0, good = 0
        public var ready = false
        public init() {}
    }

    /// one he put aside, or that waits: why, in words
    public struct Aside: Equatable, Sendable {
        public var id: String
        public var why: String
        public init(id: String, why: String) { self.id = id; self.why = why }
    }

    public enum Stage: String, CaseIterable, Sendable {
        case making, ready, sent, talking, paid, rest
        public var name: String {
            switch self {
            case .making: return "Being made"
            case .ready: return "Ready to go"
            case .sent: return "Sent"
            case .talking: return "Talking"
            case .paid: return "Paid"
            case .rest: return "Not started yet"
            }
        }
        /// what an empty one says
        public var none: String {
            switch self {
            case .making: return "A sample starts it."
            case .ready: return "Nothing is written yet."
            case .sent: return "Nothing waits for an answer."
            case .talking: return "Replies land here."
            case .paid: return "Nobody has paid yet."
            case .rest: return "Every idea has been started."
            }
        }
    }

    /// The page: every stream in one place of it.
    public struct Page: Equatable, Sendable {
        public var streams: [MoneyMap.Stream] = []
        public var needs: [MoneyMap.Stream] = []
        public var selling: [String: Selling] = [:]
        /// the ones with something ready to go or gone out, in the backend's order
        public var cards: [MoneyMap.Stream] = []
        /// six worth a look
        public var fresh: [MoneyMap.Stream] = []
        /// the order to go through
        public var look: [MoneyMap.Stream] = []
        /// started, with nothing ready to go yet
        public var making: [MoneyMap.Stream] = []
        /// open, and not among the cards or the ones being made
        public var others: [MoneyMap.Stream] = []
        public var aside: [(stream: MoneyMap.Stream, why: String)] = []
        public var gone: [MoneyMap.Stream] = []
        public var stages: [Stage: [MoneyMap.Stream]] = [:]
        public var written = 0, sent = 0, back = 0

        public init() {}
        public static func == (a: Page, b: Page) -> Bool {
            a.streams == b.streams && a.needs == b.needs && a.selling == b.selling && a.cards == b.cards && a.fresh == b.fresh && a.look == b.look
                && a.making == b.making && a.others == b.others && a.gone == b.gone && a.stages == b.stages && a.written == b.written && a.sent == b.sent && a.back == b.back
                && a.aside.map(\.stream) == b.aside.map(\.stream) && a.aside.map(\.why) == b.aside.map(\.why)
        }
        public func stream(_ id: String) -> MoneyMap.Stream? { streams.first { $0.id == id } }
    }

    public static func page(_ v: JSONValue?) -> Page {
        var out = Page()
        let all = (v?["streams"]?.array ?? []).map { MoneyMap.Stream($0) }.filter { !$0.title.isEmpty }
        out.streams = all
        let by = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func ids(_ x: JSONValue?) -> [MoneyMap.Stream]? { x?.array.map { $0.compactMap { $0.string.flatMap { by[$0] } } } }

        let sells = (v?["selling"]?.array ?? []).map(selling)
        out.selling = Dictionary(sells.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        out.cards = sells.filter(\.ready).compactMap { by[$0.id] }
        let carded = Set(out.cards.map(\.id))

        // put aside: the backend's list; before it had one, the paused ones
        let paused = all.filter { !$0.open && !MoneyMap.isGone($0) }
        if let given = v?["aside"]?.array {
            out.aside = given.compactMap { a in a["id"]?.string.flatMap { by[$0] }.map { ($0, a["why"]?.string ?? "") } }
        }
        let known = Set(out.aside.map(\.stream.id))
        out.aside += paused.filter { !known.contains($0.id) }.map { ($0, "") }
        let away = Set(out.aside.map(\.stream.id))
        out.gone = all.filter { MoneyMap.isGone($0) && !away.contains($0.id) }

        // by how far each has got; a stream no list has is not started
        var placed = Set<String>()
        for k in Stage.allCases {
            let l = (ids(v?["stages"]?[k.rawValue]) ?? []).filter { !away.contains($0.id) && placed.insert($0.id).inserted }
            out.stages[k] = l
        }
        let stands = MoneyMap.stands(v, all)
        let ordered = stands.you + stands.claude + stands.other + stands.quiet + stands.ideas + all
        for s in ordered where s.open && !away.contains(s.id) && placed.insert(s.id).inserted { out.stages[.rest, default: []].append(s) }
        let far: [Stage] = [.paid, .talking, .sent, .ready, .making, .rest]
        out.making = (out.stages[.making] ?? []).filter { !carded.contains($0.id) }
        out.others = far.filter { $0 != .making }.flatMap { out.stages[$0] ?? [] }.filter { !carded.contains($0.id) }

        out.look = ids(v?["look"]) ?? out.others
        out.fresh = ids(v?["fresh"]) ?? Array(out.look.prefix(6))

        // his steps: `now` has the first ones in order, `nowRest` the ids after them; before the backend had it, the streams have the rest
        let now = (v?["now"]?.array ?? []).compactMap { n in n["id"]?.string.flatMap { by[$0] } }
        let top = Set(now.map(\.id))
        out.needs = now + (ids(v?["nowRest"]) ?? all.filter { $0.open && !$0.next.isEmpty && $0.verdict != .watch && $0.whose == .you && !top.contains($0.id) && !away.contains($0.id) })

        let t = v?["totals"]
        func n(_ k: String) -> Int { Int(t?[k]?.number ?? 0) }
        out.sent = n("sent")
        out.back = n("back")
        out.written = n("emails") + n("bids") + out.sent
        return out
    }

    private static func selling(_ v: JSONValue) -> Selling {
        func n(_ k: String) -> Int { Int(v[k]?.number ?? 0) }
        var s = Selling()
        s.id = v["id"]?.string ?? ""
        s.picture = v["picture"]?.string ?? ""
        s.closes = v["closes"]?.string ?? ""
        s.planned = v["planned"]?.string ?? ""
        s.samples = n("samples")
        s.emails = n("emails")
        s.bids = n("bids")
        s.sent = n("sent")
        s.back = n("back")
        s.good = n("good")
        s.ready = v["ready"]?.bool == true
        return s
    }

    // MARK: words

    public static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }

    /// "Today", "Tomorrow 6pm", "Monday 1:08pm", "By 2 January"; soon: within two days
    public static func when(_ t: String, today: String, by: String = "By ") -> (text: String, soon: Bool) {
        let day = String(t.prefix(10))
        guard Days.isIso(day) else { return (t, false) }
        let n = Days.between(today, day)
        let at = t.count > 10 ? " " + AppsResults.clockAp(String(t.dropFirst(11).prefix(5))) : ""
        let soon = n <= 2
        if n < 0 { return ("Was \(dayMonth(day))\(at)", soon) }
        if n < 2 { return ((n == 0 ? "Today" : "Tomorrow") + at, soon) }
        if at.isEmpty { return (by + dayMonth(day), soon) }
        return ((n < 7 ? weekdays[Days.weekday(day)] : dayMonth(day)) + at, soon)
    }

    /// those words after others: "closes tomorrow 6pm"
    public static func inside(_ t: String) -> String {
        for w in ["Today", "Tomorrow", "By ", "Was "] where t.hasPrefix(w) { return w.lowercased() + t.dropFirst(w.count) }
        return t
    }

    /// "2 January"
    public static func dayMonth(_ iso: String) -> String {
        guard Days.isIso(iso), let m = Int(iso.dropFirst(5).prefix(2)), let d = Int(iso.suffix(2)), (1...12).contains(m) else { return iso }
        return "\(d) \(monthNames[m - 1])"
    }
    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "6 emails and a bid ready", "3 sent, 1 good reply", "2 samples made"
    public static func readyWords(_ s: Selling?) -> String {
        guard let s else { return "" }
        if s.sent > 0 {
            let came = s.good > 0 ? count(s.good, "good reply", "good replies") : s.back > 0 ? "\(s.back) wrote back" : "no answer yet"
            return "\(s.sent) sent, \(came)"
        }
        let bids = s.bids == 1 ? (s.emails > 0 ? "a bid" : "1 bid") : s.bids > 1 ? "\(s.bids) bids" : ""
        let parts = [s.emails > 0 ? count(s.emails, "email") : "", bids].filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: " and ") + " ready" }
        return s.samples > 0 ? count(s.samples, "sample") + " made" : ""
    }

    /// the one other thing worth saying: what closes or is due first, what it waits for, or its next step
    public static func noteWords(_ x: MoneyMap.Stream, _ s: Selling?, today: String) -> (text: String, soon: Bool)? {
        if let s, !s.closes.isEmpty {
            let w = when(s.closes, today: today, by: "")
            return ("\(s.bids > 1 ? "First closes" : "Closes") \(inside(w.text))", w.soon)
        }
        if !x.next.isEmpty, !x.due.isEmpty {
            let w = when(x.due, today: today)
            if w.soon { return ("\(x.whose == .claude ? "Claude’s step" : "Your step"): \(inside(w.text))", true) }
        }
        if let s, s.sent > 0, s.emails + s.bids > 0 { return ("\(s.emails + s.bids) more ready to go", false) }
        if !x.waits.isEmpty { return ("Waits for \(x.waits)", false) }
        if let s, !s.planned.isEmpty { return ("\(s.planned < today ? "Was planned" : "Planned") for \(dayMonth(s.planned))", false) }
        return x.next.isEmpty ? nil : (x.next, false)
    }

    /// what stands under a name where there is one line: what it is, else its note or its next step
    public static func about(_ x: MoneyMap.Stream) -> String {
        [x.what, x.note, x.next].first { !$0.isEmpty } ?? "Only a name so far"
    }

    /// what an idea's page says about it, a name and its words; the parts with nothing in them left out
    public static func facts(_ x: MoneyMap.Stream) -> [(name: String, words: String)] {
        [("What it is", x.what.isEmpty ? x.note : x.what), ("We make", x.make), ("Who buys it", x.buyer), ("Where", x.place), ("Price", x.price),
         ("Waits for", x.who == "other" ? "" : x.waits), ("Stop when", x.kill)].filter { !$0.1.isEmpty }.map { (name: $0.0, words: $0.1) }
    }

    /// whose step is next, over the step on an idea's page
    public static func stepHead(_ x: MoneyMap.Stream) -> String {
        if !x.open { return x.stateWord }
        switch x.who {
        case "claude": return "Claude’s next step"
        case "other": return x.waits.isEmpty ? "Waiting for somebody" : "Waiting for \(x.waits)"
        case "parent": return "Needs you to ask a parent"
        default: return "Needs you"
        }
    }

    // MARK: finding

    /// every word typed is somewhere in the idea
    public static func finds(_ x: MoneyMap.Stream, _ typed: String) -> Bool {
        let hay = [x.title, x.next, x.what, x.make, x.buyer, x.place, x.price, x.note, x.waits, x.think].joined(separator: " ")
        return has(hay, typed)
    }

    static func has(_ hay: String, _ typed: String) -> Bool {
        typed.split(whereSeparator: \.isWhitespace).allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
