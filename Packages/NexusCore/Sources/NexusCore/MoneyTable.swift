import Foundation

/// Money's streams as rows of the one table (TableRules): what is asked of each and the views the page opens with, with the laptop's ids
/// and choices (nexus `desktop/src/income/streamtable.tsx`), so a view saved on one (views/money-streams.json) says the same on the other.
public enum MoneyTable {
    public struct Brand: Equatable, Sendable {
        public let slug: String, name: String
        public init(slug: String, name: String) { self.slug = slug; self.name = name }
    }

    /// A stream with what its columns ask that isn't its own.
    public struct Row: Identifiable, Equatable, Sendable {
        public let stream: MoneyMap.Stream
        public let brands: [Brand]
        /// it has no next step, or has gone quiet (the backend's `quiet` list)
        public let look: Bool
        /// apart from its mark's in the picture, which is on the same page
        public var id: String { MoneyTable.key(stream.id) }

        public init(_ s: MoneyMap.Stream, brands: [Brand] = [], look: Bool = false) {
            stream = s
            self.brands = brands
            self.look = look
        }
    }

    /// the row of the stream `id`
    public static func key(_ id: String) -> String { "row-" + id }

    /// Every stream in the page's own order: the ones without a next step first.
    public static func rows(_ streams: [MoneyMap.Stream], brands: [String: [Brand]] = [:], look: Set<String> = []) -> [Row] {
        let list = streams.filter(\.needsStep) + streams.filter { !$0.needsStep }
        return list.map { Row($0, brands: brands[$0.id] ?? [], look: look.contains($0.id)) }
    }

    /// The columns. `states` are the backend's, in its order.
    public static func columns(_ rows: [Row], states: [String]) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        func some(_ s: String) -> TableValue { s.isEmpty ? .none : .text(s) }
        func number(_ n: Int?) -> TableValue { n.map { .number(Double($0)) } ?? .none }
        func above0(_ n: Int?) -> TableValue { n == 0 ? .none : number(n) }
        let verdicts: [MoneyMap.Verdict] = [.go, .check, .bet, .watch]
        let tiers = verdicts.map { TableOption($0.rawValue, $0.word) }
        let who = ["you", "parent", "claude", "other"].map { TableOption($0, MoneyMap.whoWord($0)) }
        let marks = ["moving": "green", "paused": "orange", "done": "done"]
        let state = states.map { TableOption($0, MoneyMap.stateWord($0), mark: marks[$0]) }
        var named: [String: String] = [:]
        for b in rows.flatMap(\.brands) { named[b.slug] = b.name }
        let brands = named.map { TableOption($0.key, $0.value) }.sorted { a, b in
            let r = a.name.localizedCaseInsensitiveCompare(b.name)
            return r == .orderedSame ? a.id < b.id : r == .orderedAscending
        }
        var worth = C("worth", "Could bring a month", .number, none: "No amount", width: 160) { above0($0.stream.worth) }
        worth.say = { MoneyMap.rupees(Int($0.rounded())) }
        let shown: [C] = [
            C("title", "Stream", .text, width: 270) { some($0.stream.title) },
            C("tier", "Verdict", .choice, options: tiers, width: 120) { .text($0.stream.verdict.rawValue) },
            C("next", "Next step", .text, none: "No next step", width: 300) { some($0.stream.next) },
            C("who", "Whose move", .choice, options: who, width: 140) { .text($0.stream.who) },
            worth,
            C("touched", "Last moved", .date, none: "Not yet", width: 120) { some($0.stream.touched) },
            C("state", "State", .choice, options: state, width: 110) { .text($0.stream.state) },
        ]
        let more: [C] = [
            C("mins", "Minutes", .number, hide: true, width: 100) { above0($0.stream.mins) },
            C("brands", "Brands", .many, options: brands, none: "No brand", hide: true, width: 170) { .many($0.brands.map(\.slug)) },
            C("look", "Needs a look", .yesno, hide: true, width: 120) { .bool($0.look) },
            C("waits", "Waiting for", .text, hide: true, width: 180) { some($0.stream.waits) },
            C("kill", "Drop it if", .text, hide: true, width: 240) { some($0.stream.kill) },
            C("note", "Notes", .text, hide: true, width: 260) { some($0.stream.note) },
            C("think", "What Claude thinks", .text, hide: true, width: 280) { some($0.stream.think) },
            C("rank", "Rank", .number, hide: true, width: 80) { number($0.stream.rank) },
        ]
        return shown + more
    }

    private static func view(_ rules: [TableCondition]) -> TableLook { TableLook(filter: TableFilter(rules: rules.map { .one($0) }), calc: ["worth": "sum"]) }
    private static func one(_ col: String, _ op: String, _ ids: [String]) -> TableCondition { TableCondition(col: col, op: op, v: .list(ids.map { .text($0) })) }
    private static func theirs(_ who: [String]) -> TableLook { view([one("state", "none", ["paused", "done", "cut"]), one("who", "any", who)]) }

    /// The views the page opens with, the laptop's: what is going on, whose move it is, what is over. `empty` is what one with nothing in
    /// it says (the first in this app's words: Review now is the laptop's button).
    public static let views: [(id: String, name: String, look: TableLook, empty: String)] = [
        ("open", "Current", view([one("state", "none", ["done", "cut"])]), noStreams),
        ("you", "Your move", theirs(["you", "parent"]), "No stream waits on you."),
        ("claude", "With Claude", theirs(["claude"]), "Claude has nothing of yours right now."),
        ("other", "Waiting", theirs(["other"]), "You are not waiting for anybody."),
        ("gone", "Done and cut", view([one("state", "any", ["done", "cut"])]), "Nothing is done or cut."),
    ]
    public static let noStreams = "No streams yet. The morning run adds them from what you put in Money ideas."
}
