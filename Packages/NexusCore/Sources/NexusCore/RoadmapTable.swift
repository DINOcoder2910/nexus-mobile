import Foundation

/// Roadmap's asks and ideas as rows of the one table (Dec 26 2026; the laptop's desktop/src/claude/roadmaptable.ts, page "roadmap"):
/// where each stands, and in the page's own order: what needs him, what is being built, the bugs, the new ones, the rest.
/// The column ids and the places' ids are the laptop's: a saved view names them (views/roadmap.json).
public struct RoadmapRow: Equatable, Identifiable {
    public var x: Idea
    /// the ideas that say the same, shown under it
    public var repeats: [Idea]
    public var at: String
    public var id: String { x.id }
    public init(_ x: Idea, _ at: String, repeats: [Idea] = []) { self.x = x; self.at = at; self.repeats = repeats }
}

extension Roadmap {
    public static let unsorted = "~new"
    public static let stands: [TableOption] = [
        TableOption("needs", "Needs you", mark: "orange"), TableOption("building", "Being built", mark: "green"), TableOption("bug", "Bugs and app feedback", mark: "red"),
        TableOption("new", "New"), TableOption("ship", "Next ship", mark: "green"), TableOption("asked", "Nobody on it"), TableOption("later", "Later"),
        TableOption("parked", "Parked"), TableOption("idea", "Ideas"), TableOption("done", "Done", mark: "done"),
    ]

    public static func lastTouch(_ x: Idea) -> String { x.edited.map { String($0.prefix(10)) }.flatMap { $0.isEmpty ? nil : $0 } ?? x.added ?? "" }
    /// an ask nobody touched for over a week: he keeps or parks it (roadmap.ts staleDays)
    public static func stale(_ x: Idea, today: String) -> Bool {
        guard ["asked", "building"].contains(status(x) ?? "") else { return false }
        let t = lastTouch(x)
        return TableRules.isDay(t) && Days.between(t, today) > 7
    }

    /// His open asks by where they stand. Needs you: whose it is, his answer, a Later whose day came, one gone quiet.
    static func askRows(_ items: [Idea], today: String) -> [RoadmapRow] {
        let open = items.filter(isAsk).map { (x: $0, st: standing($0, today: today)) }
        func why(_ a: (x: Idea, st: String)) -> Int {
            if a.x.who == "unclear" && a.st != "parked" { return 0 }
            if a.st == "waiting" { return 1 }
            if status(a.x) == "later" && a.st == "asked" { return 2 }
            return stale(a.x, today: today) ? 3 : 4
        }
        let ranked = open.map { (a: $0, why: why($0)) }
        var out: [RoadmapRow] = []
        for n in 0...3 { out += ranked.filter { $0.why == n }.map { RoadmapRow($0.a.x, "needs") } }
        for (st, at) in [("building", "building"), ("built", "ship"), ("asked", "asked"), ("later", "later"), ("parked", "parked")] {
            var some = ranked.filter { $0.why == 4 && $0.a.st == st }.map(\.a.x)
            if st == "later" { some = some.enumerated().sorted { (get($0.element, "due") ?? "", $0.offset) < (get($1.element, "due") ?? "", $1.offset) }.map(\.element) }
            out += some.map { RoadmapRow($0, at) }
        }
        return out
    }

    /// Every ask and idea once, a repeat under the idea it repeats; the daily run's suggestions stand on their own.
    public static func rows(_ items: [Idea], today: String) -> [RoadmapRow] {
        let bugs = Ideas.openFeedback(items).filter { !isAsk($0) && !isSuggested($0) }, bug = Set(bugs.map(\.id))
        let g = Ideas.group(items.filter { !isAsk($0) && !isSuggested($0) && !bug.contains($0.id) })
        return askRows(items, today: today) + bugs.map { RoadmapRow($0, "bug") } + g.waiting.map { RoadmapRow($0, "new") }
            + g.topics.flatMap { $0.rows.map { RoadmapRow($0.idea, "idea", repeats: $0.repeats) } } + g.done.map { RoadmapRow($0.idea, "done", repeats: $0.repeats) }
    }

    /// The laptop's columns, with its ids and in its order.
    public static func columns(_ rows: [RoadmapRow], today: String) -> [TableColumn<RoadmapRow>] {
        func named(_ f: (Idea) -> String?) -> [String] {
            Set(rows.compactMap { f($0.x) }.filter { !$0.isEmpty }).sorted { TableRules.natural($0, $1) == .orderedAscending }
        }
        func plain(_ f: (Idea) -> String?) -> [TableOption] { named(f).map { TableOption($0, $0) } }
        typealias C = TableColumn<RoadmapRow>
        return [
            C("title", "Ask or idea", .text, width: 340) { .text($0.x.shownTitle) },
            C("stands", "Where it stands", .choice, options: stands, width: 160) { .text($0.at) },
            C("area", "Area", .choice, options: [TableOption(unsorted, "New")] + plain(\.topic), none: "No area", width: 130) { $0.at == "new" ? .text(unsorted) : .text($0.x.topic) },
            C("who", "Who does it", .choice, options: [TableOption("claude", "Claude"), TableOption("me", "You"), TableOption("unclear", "Owner unclear", mark: "orange")], none: "Not said", width: 130) { .text($0.x.who) },
            C("next", "Next step", .text, width: 240) { .text(get($0.x, "next")) },
            C("added", "Added", .date, width: 110) { .text($0.x.added) },
            C("touched", "Last changed", .date, width: 120) { .text(lastTouch($0.x)) },
            C("from", "Added by", .choice, options: [TableOption("me", "You"), TableOption("claude", "Claude")], hide: true, width: 110) { .text(addedByClaude($0.x) ? "claude" : "me") },
            C("kind", "Kind", .choice, options: named(\.kind).map { TableOption($0, Ideas.kindLabel[$0] ?? $0) }, hide: true, width: 150) { .text($0.x.kind) },
            C("thread", "Thread", .choice, options: named { get($0, "owner") }.map { TableOption($0, $0.hasPrefix("http") ? "Thread \($0.suffix(6))" : $0) }, none: "Nobody yet", hide: true, width: 190) { .text(get($0.x, "owner")) },
            C("waits", "Question for you", .text, hide: true, width: 240) { .text(get($0.x, "waits")) },
            C("due", "Comes back", .date, none: "No day", hide: true, width: 120) { .text(get($0.x, "due")) },
            C("quiet", "Days without a change", .number, hide: true, width: 130) { r in
                let t = lastTouch(r.x)
                return TableRules.isDay(t) && r.x.done == nil ? .number(Double(max(0, Days.between(t, today)))) : .none
            },
            C("done", "Done", .date, none: "Not done", hide: true, width: 110) { .text($0.x.done) },
            C("note", "Note", .text, hide: true, width: 240) { .text($0.x.note) },
            C("screen", "Screen", .choice, options: plain(\.screen), hide: true, width: 120) { .text($0.x.screen) },
            C("branch", "Branch", .text, hide: true, width: 170) { .text(get($0.x, "branch")) },
        ]
    }

    private static let notDone = TableRule.one(TableCondition(col: "stands", op: "none", v: .list([.text("done")])))
    public static var openLook: TableFilter { TableFilter(rules: [notDone]) }
    /// the views the page opens with: asks first when there are any; a list of plain ideas opens by area
    public static func views(asks: Bool) -> [(id: String, name: String, look: TableLook, empty: String?)] {
        let area = (id: "area", name: "By area", look: TableLook(filter: openLook, group: [TableGroup("area")]), empty: String?.some("No ideas yet: write one above."))
        let shut = ["ship", "asked", "later", "parked", "idea"].map { "stands=\($0)" }
        let stand = (id: "stands", name: "Where it stands", look: TableLook(filter: openLook, group: [TableGroup("stands")], shut: shut), empty: String?.none)
        return (asks ? [stand] : []) + [
            area,
            (id: "mine", name: "Added by you", look: TableLook(filter: TableFilter(rules: [notDone, .one(TableCondition(col: "from", op: "any", v: .list([.text("me")])))]), sort: [TableSort("added", desc: true)]), empty: nil),
            (id: "done", name: "Done", look: TableLook(filter: TableFilter(rules: [.one(TableCondition(col: "stands", op: "any", v: .list([.text("done")])))]), sort: [TableSort("done", desc: true)]), empty: "Nothing is done yet."),
        ]
    }
}
