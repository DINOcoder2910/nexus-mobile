import Foundation

/// Money's picture and table (nexus `desktop/src/income/Money.tsx`, from the backend's `money`): every stream placed by its verdict and
/// sized by what it could bring a month, and the same streams as rows narrowed by whose move it is. What a stream could bring is
/// never earned money: `sums` words what came in, from the backend's `income`, apart from it.
public enum MoneyMap {
    /// what was decided about a stream, in the order the picture climbs to Go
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

    public enum Whose: String, CaseIterable, Sendable { case all, you, claude, other }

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
        /// days since it last moved; 999 for one that never has
        public var quiet: Int
        public var late: Bool
        public var open: Bool
        /// what Claude thinks of it, and the day that was written
        public var think: String
        public var thought: String

        public init(id: String, title: String, verdict: Verdict = .bet, rank: Int? = nil, state: String = "moving", who: String = "you", next: String = "",
                    mins: Int? = nil, worth: Int? = nil, waits: String = "", kill: String = "", note: String = "", quiet: Int = 0, late: Bool = false, open: Bool = true,
                    think: String = "", thought: String = "") {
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
            self.quiet = quiet
            self.late = late
            self.open = open
            self.think = think
            self.thought = thought
        }

        /// it waits on his own move (a parent's step is his to ask)
        public var whose: Whose { who == "claude" ? .claude : who == "other" ? .other : .you }
        /// quiet for two weeks (one nobody has moved yet isn't quiet, it hasn't started)
        public var isQuiet: Bool { quiet >= 14 && quiet < 999 }
        public var needsStep: Bool { open && next.isEmpty }
        /// drawn faded: paused, or quiet for two weeks
        public var faded: Bool { !open || isQuiet }
        public var stateWord: String { MoneyMap.stateWord(state) }
    }

    // MARK: the picture

    /// one verdict's streams: the biggest few with their names, the rest of a crowded one as marks alone
    public struct Lane: Equatable, Sendable {
        public var verdict: Verdict
        public var named: [Stream]
        public var pile: [Stream]
        public var count: Int { named.count + pile.count }

        public init(verdict: Verdict, named: [Stream], pile: [Stream]) {
            self.verdict = verdict
            self.named = named
            self.pile = pile
        }
    }

    private static let named = 3

    /// Watch, Bet, Check first, Go: open streams before paused ones, then by what they could bring. Done and cut ones aren't drawn.
    public static func lanes(_ streams: [Stream]) -> [Lane] {
        let shown = streams.filter { $0.open || $0.state == "paused" }
        return Verdict.allCases.map { v in
            let list = sorted(shown.filter { $0.verdict == v }) { a, b in
                if a.open != b.open { return a.open ? -1 : 1 }
                return (b.worth ?? 0) - (a.worth ?? 0)
            }
            let full = list.count > named + 1
            return Lane(verdict: v, named: full ? Array(list.prefix(named)) : list, pile: full ? Array(list.dropFirst(named)) : [])
        }
    }

    /// the most any drawn stream could bring, which the marks are sized against
    public static func most(_ streams: [Stream]) -> Int {
        max(1, streams.filter { $0.open || $0.state == "paused" }.compactMap(\.worth).max() ?? 0)
    }

    /// a mark's width: its area grows with what the stream could bring (18 to 48 points); 14 where no amount is known
    public static func size(_ worth: Int?, most: Int) -> Double {
        guard let worth, worth > 0 else { return 14 }
        return (18 + 30 * (Double(worth) / Double(max(1, most))).squareRoot()).rounded()
    }

    private static let hues = ["green", "amber", "violet", "coral", "teal", "rose", "olive", "pink"]

    /// each stream's own colour, the same in the picture and the table, so neighbours differ; never blue, which is Claude's
    public static func colours(_ streams: [Stream]) -> [String: String] {
        let order: [Verdict] = [.go, .check, .bet, .watch]
        let list = sorted(streams) { a, b in
            let x = order.firstIndex(of: a.verdict) ?? 0, y = order.firstIndex(of: b.verdict) ?? 0
            if x != y { return x - y }
            if a.rank ?? 999 != b.rank ?? 999 { return (a.rank ?? 999) - (b.rank ?? 999) }
            return a.title.localizedCompare(b.title).rawValue
        }
        var out: [String: String] = [:]
        for (i, s) in list.enumerated() { out[s.id] = hues[i % hues.count] }
        return out
    }

    // MARK: the table

    /// the rows for whose move it is, the ones without a next step first; under All a paused one stays, done and cut ones are `gone`
    public static func rows(_ streams: [Stream], _ whose: Whose) -> [Stream] {
        let live = streams.filter { $0.open || $0.state == "paused" }
        let list = whose == .all ? live : live.filter { $0.open && $0.whose == whose }
        return list.filter(\.needsStep) + list.filter { !$0.needsStep }
    }

    public static func gone(_ streams: [Stream]) -> [Stream] { streams.filter { !$0.open && $0.state != "paused" } }

    public static func count(_ streams: [Stream], _ whose: Whose) -> Int { rows(streams, whose).count }

    /// the filter that holds a stream a mark opened: the one picked if it does, else All
    public static func filter(_ whose: Whose, showing id: String, in streams: [Stream]) -> Whose {
        rows(streams, whose).contains { $0.id == id } ? whose : .all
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

    /// what a mark says aloud
    public static func says(_ s: Stream) -> String {
        [s.title, s.worth.map { $0 > 0 ? "\(rupees($0)) a month if it works" : "no amount yet" } ?? "no amount yet", whoWord(s.who), s.next.isEmpty ? "no next step" : "",
         s.open ? "" : "paused", s.isQuiet ? "quiet \(s.quiet) days" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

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

    private static func grouped(_ n: Int, indian: Bool) -> String {
        var rest = String(abs(n)), out = ""
        var take = 3
        while rest.count > take {
            out = "," + String(rest.suffix(take)) + out
            rest = String(rest.dropLast(take))
            if indian { take = 2 }
        }
        return (n < 0 ? "-" : "") + rest + out
    }

    /// in order, ties as they came (JavaScript's sort keeps them)
    private static func sorted(_ list: [Stream], _ by: (Stream, Stream) -> Int) -> [Stream] {
        list.enumerated().sorted { a, b in
            let r = by(a.element, b.element)
            return r == 0 ? a.offset < b.offset : r < 0
        }.map(\.element)
    }
}

extension MoneyMap.Stream {
    /// a stream as the backend's `money` gives it
    public init(_ v: JSONValue) {
        func text(_ k: String) -> String { v[k]?.string ?? "" }
        func whole(_ k: String) -> Int? { v[k]?.number.map { Int($0) } }
        self.init(id: text("id"), title: text("title"), verdict: MoneyMap.Verdict(rawValue: text("tier")) ?? .bet, rank: whole("rank"),
                  state: v["state"]?.string ?? "moving", who: v["who"]?.string ?? "you", next: text("next"), mins: whole("mins"), worth: whole("worth"),
                  waits: text("waits"), kill: text("kill"), note: text("note"), quiet: whole("quiet") ?? 999, late: v["late"]?.bool == true, open: v["open"]?.bool != false,
                  think: text("think"), thought: text("thought"))
    }
}
