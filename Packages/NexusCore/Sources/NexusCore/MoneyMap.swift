import Foundation

/// Money's streams by where each one stands, and its words (nexus `desktop/src/income/Money.tsx`, from the backend's `money`). The same
/// streams as rows of a table are MoneyTable's. What a stream could bring is never earned money: `sums` words what came in, from the
/// backend's `income`, apart from it.
public enum MoneyMap {
    /// what was decided about a stream, from the least sure to Go
    public enum Verdict: String, CaseIterable, Sendable {
        case watch, bet, check, go

        public var word: String {
            switch self {
            case .watch: return "Watch"
            case .bet: return "Bet"
            case .check: return "Check first"
            case .go: return "Go"
            }
        }
    }

    public enum Whose: Sendable { case you, claude, other }

    public struct Stream: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var verdict: Verdict
        public var rank: Int?
        public var state: String
        public var who: String
        public var next: String
        public var mins: Int?
        public var worth: Int?
        public var waits: String
        public var kill: String
        public var note: String
        /// what Claude thinks of it
        public var think: String
        /// the day it last moved, "" for one that never has
        public var touched: String
        /// days since it last moved; 999 for one that never has
        public var quiet: Int
        public var late: Bool
        public var open: Bool
        /// `state: moving` is written: somebody started it, whatever its verdict
        public var started: Bool
        /// what it is in a sentence, what we make, who buys it, where it is sold, the price
        public var what = ""
        public var make = ""
        public var buyer = ""
        public var place = ""
        public var price = ""
        /// when the next step has to be done (a day, or a local day and time), and what doing it lets go ahead
        public var due = ""
        public var unlocks = ""
        /// the day Claude wrote what it thinks
        public var thought = ""
        /// its folder in the data folder
        public var folder = ""

        public init(id: String, title: String, verdict: Verdict = .bet, rank: Int? = nil, state: String = "moving", who: String = "you", next: String = "",
                    mins: Int? = nil, worth: Int? = nil, waits: String = "", kill: String = "", note: String = "", think: String = "", touched: String = "", quiet: Int = 0, late: Bool = false, open: Bool = true, started: Bool = false) {
            self.id = id
            self.title = title
            self.verdict = verdict
            self.rank = rank
            self.state = state
            self.who = who
            self.next = next
            self.mins = mins
            self.worth = worth
            self.waits = waits
            self.kill = kill
            self.note = note
            self.think = think
            self.touched = touched
            self.quiet = quiet
            self.late = late
            self.open = open
            self.started = started
        }

        /// it waits on his own move (a parent's step is his to ask)
        public var whose: Whose { who == "claude" ? .claude : who == "other" ? .other : .you }
        public var needsStep: Bool { open && next.isEmpty }
        public var stateWord: String { MoneyMap.stateWord(state) }
    }

    // MARK: where each idea stands

    /// Every stream that isn't done or cut, in exactly one list: the moving ones by whose step it is, the rest by why they wait.
    /// Worked out each time, never stored.
    public struct Stands: Equatable, Sendable {
        public var you: [Stream] = []
        public var claude: [Stream] = []
        public var other: [Stream] = []
        /// worth it or started, and nobody has moved it for a while
        public var quiet: [Stream] = []
        /// not started yet
        public var ideas: [Stream] = []
        public var paused: [Stream] = []

        public init() {}

        public var moving: Int { you.count + claude.count + other.count }
        public var later: [Stream] { quiet + ideas + paused }

        /// "5 went quiet, 21 ideas to pick up, 4 paused", without the parts that are zero
        public var laterWords: String {
            var parts: [String] = []
            if !quiet.isEmpty { parts.append("\(quiet.count) went quiet") }
            if !ideas.isEmpty { parts.append("\(ideas.count) \(ideas.count == 1 ? "idea" : "ideas") to pick up") }
            if !paused.isEmpty { parts.append("\(paused.count) paused") }
            return parts.joined(separator: ", ")
        }
    }

    /// The backend's `stands`; from a core built before it had them, worked out by the same rule (nexus `core/src/money.rs`).
    public static func stands(_ view: JSONValue?, _ streams: [Stream]) -> Stands {
        var out = Stands()
        if let given = view?["stands"] {
            let byId = Dictionary(streams.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            func of(_ k: String) -> [Stream] { (given[k]?.array ?? []).compactMap { $0.string.flatMap { byId[$0] } } }
            out.you = of("you")
            out.claude = of("claude")
            out.other = of("other")
            out.quiet = of("quiet")
            out.ideas = of("ideas")
            out.paused = of("paused")
            return out
        }
        for s in ranked(streams) where !isGone(s) && !s.title.isEmpty {
            // `late` is also true of one nobody has touched yet, which hasn't gone quiet
            let wentQuiet = s.late && !s.touched.isEmpty
            if !s.open {
                out.paused.append(s)
            } else if wentQuiet {
                out.quiet.append(s)
            } else if s.verdict == .go || s.verdict == .check || s.started {
                switch s.whose {
                case .you: out.you.append(s)
                case .claude: out.claude.append(s)
                case .other: out.other.append(s)
                }
            } else {
                out.ideas.append(s)
            }
        }
        return out
    }

    public static func isGone(_ s: Stream) -> Bool { s.state == "done" || s.state == "cut" }

    /// the ones without a next step first, as they came otherwise
    public static func needFirst(_ list: [Stream]) -> [Stream] { list.filter(\.needsStep) + list.filter { !$0.needsStep } }

    /// Go first, then by rank and title; ties as they came
    private static func ranked(_ streams: [Stream]) -> [Stream] {
        let order: [Verdict] = [.go, .check, .bet, .watch]
        return sorted(streams) { a, b in
            let x = order.firstIndex(of: a.verdict) ?? 0, y = order.firstIndex(of: b.verdict) ?? 0
            if x != y { return x - y }
            if a.rank ?? 999 != b.rank ?? 999 { return (a.rank ?? 999) - (b.rank ?? 999) }
            return a.title.localizedCompare(b.title).rawValue
        }
    }

    private static let hues = ["green", "amber", "violet", "coral", "teal", "rose", "olive", "pink"]

    /// each stream's own colour, the same wherever it shows, so neighbours differ; never blue, which is Claude's
    public static func colours(_ streams: [Stream]) -> [String: String] {
        var out: [String: String] = [:]
        for (i, s) in ranked(streams).enumerated() { out[s.id] = hues[i % hues.count] }
        return out
    }

    // MARK: words

    /// "3 without a next step", "2 gone quiet" (`needLook`: how many the backend's `quiet` list holds, those without a step included)
    public static func missing(_ streams: [Stream], needLook: Int) -> (noStep: Int, quiet: Int) {
        let none = streams.filter(\.needsStep).count
        return (none, max(0, needLook - none))
    }

    public static func whoWord(_ who: String) -> String {
        ["you": "You", "parent": "Ask a parent", "claude": "Claude", "other": "Waiting"][who] ?? ""
    }

    public static func stateWord(_ state: String) -> String {
        ["moving": "Moving", "paused": "Paused", "done": "Done", "cut": "Cut"][state] ?? state
    }

    public static func movedWord(_ quiet: Int) -> String {
        quiet >= 999 ? "Not yet" : quiet == 0 ? "Today" : quiet == 1 ? "Yesterday" : "\(quiet) days ago"
    }

    /// ₹1,50,000: an amount as India writes it
    public static func rupees(_ n: Int) -> String { "₹" + grouped(n, indian: true) }

    /// what came in, every currency's sum: "$14.50 + ₹200"; nil when nothing has
    public static func sums(_ total: [(String, Double)]) -> String? {
        let parts = total.filter { $0.1 != 0 }.map { cur, n -> String in
            let cents = Int((abs(n) * 100).rounded())
            let whole = (n < 0 ? "-" : "") + grouped(cents / 100, indian: false)
            let text = cents % 100 == 0 ? whole : whole + "." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
            guard let sign = ["USD": "$", "EUR": "€", "GBP": "£", "INR": "₹"][cur] else { return "\(text) \(cur)" }
            return sign + text
        }
        return parts.isEmpty ? nil : parts.joined(separator: " + ")
    }

    /// An amount as typed ("4.50", "$1,200", "4,50" on a keyboard with a decimal comma), above 0; nil when it isn't one.
    public static func typedAmount(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        for c in ["$", "₹", "€", "£", " "] { t = t.replacingOccurrences(of: c, with: "") }
        if let i = t.lastIndex(of: ","), !t.contains("."), t.filter({ $0 == "," }).count == 1, t.distance(from: i, to: t.endIndex) <= 3 { t = t.replacingOccurrences(of: ",", with: ".") }
        t = t.replacingOccurrences(of: ",", with: "")
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let n = Double(t), n > 0 else { return nil }
        return (n * 100).rounded() / 100
    }

    /// An entry's amount, a number or one written by hand ("$4.50").
    public static func number(_ v: JSONValue?) -> Double? { v?.number ?? v?.string.flatMap(typedAmount) }

    /// in order, ties as they came (JavaScript's sort keeps them)
    private static func sorted(_ list: [Stream], _ by: (Stream, Stream) -> Int) -> [Stream] {
        list.enumerated().sorted { a, b in
            let r = by(a.element, b.element)
            return r == 0 ? a.offset < b.offset : r < 0
        }.map(\.element)
    }

    static func grouped(_ n: Int, indian: Bool) -> String {
        var rest = String(abs(n)), out = ""
        var take = 3
        while rest.count > take {
            out = "," + String(rest.suffix(take)) + out
            rest = String(rest.dropLast(take))
            if indian { take = 2 }
        }
        return (n < 0 ? "-" : "") + rest + out
    }
}

extension MoneyMap.Stream {
    /// a stream as the backend's `money` gives it
    public init(_ v: JSONValue) {
        func text(_ k: String) -> String { v[k]?.string ?? "" }
        func whole(_ k: String) -> Int? { v[k]?.number.map { Int($0) } }
        self.init(id: text("id"), title: text("title"), verdict: MoneyMap.Verdict(rawValue: text("tier")) ?? .bet, rank: whole("rank"),
                  state: v["state"]?.string ?? "moving", who: v["who"]?.string ?? "you", next: text("next"), mins: whole("mins"), worth: whole("worth"),
                  waits: text("waits"), kill: text("kill"), note: text("note"), think: text("think"), touched: text("touched"), quiet: whole("quiet") ?? 999, late: v["late"]?.bool == true, open: v["open"]?.bool != false, started: v["state"]?.string == "moving")
        what = text("what")
        make = text("make")
        buyer = text("buyer")
        place = text("where")
        price = text("price")
        due = text("due")
        unlocks = text("unlocks")
        thought = text("thought")
        folder = text("folder")
    }
}
