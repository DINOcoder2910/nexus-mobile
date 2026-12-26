import Foundation

/// A view a page's table opens with, as the screen is told of it.
public typealias TablePageLook = (id: String, name: String, look: TableLook, empty: String?)

/// All papers as rows of the one table (Dec 26 2026; the laptop's AllPapers.tsx, page "all-papers"). The column ids, the choices' ids and
/// the views are the laptop's: a saved view names them (views/all-papers.json).
extension AllPapers {
    /// the heading over what is being worked on, in the page's own order
    public static let now = "now"

    /// `mark` is a subject's colour as it is stored.
    public static func columns(_ l: Listing, mark: (String) -> String?) -> [DataColumn<Paper>] {
        typealias C = DataColumn<Paper>
        let subjects: [TableOption] = l.subjects.map { TableOption($0.id, $0.name, mark: mark($0.id)) }
        let sat: [TableOption] = [TableOption("sat", "Sat timed", mark: "green"), TableOption("going", "Timed, going", mark: "orange")]
        func number(_ n: Int?) -> TableValue { n.map { .number(Double($0)) } ?? .none }
        func share(_ p: Paper) -> Int? { p.sorted && p.questions > 0 ? Int((Double(p.done) / Double(p.questions) * 100).rounded()) : nil }
        return [
            C("title", "Paper", .text, width: 360) { .text($0.title) },
            C("ws", "Subject", .choice, options: subjects, width: 150) { .text($0.ws) },
            C("done", "Done", .number, width: 80) { number($0.sorted ? $0.done : 0) },
            C("questions", "Questions", .number, width: 100) { number($0.sorted ? $0.questions : nil) },
            C("written", "Last written", .date, none: "Not written on", width: 130) { .text($0.lastWritten.map { String($0.prefix(10)) }) },
            C("ms", "Markscheme", .yesno, width: 110) { .bool($0.markscheme) },
            C("sitting", "Timed", .choice, options: sat, none: "Not timed", width: 120) { .text($0.satTimed.map { $0 ? "sat" : "going" }) },
            C("share", "% done", .number, hide: true, width: 90) { number(share($0)) },
            C("kind", "Kind", .choice, hide: true, width: 130) { .text($0.kind) },
            C("minutes", "Minutes", .number, hide: true, width: 90) { $0.minutes.map { .number($0) } ?? .none },
            C("working", "Working on", .yesno, hide: true, width: 110) { .bool($0.working) },
            C("pinned", "Pinned", .yesno, hide: true, width: 90) { .bool($0.pinned) },
            C("place", "Working on, then subject", .choice, options: [TableOption(now, "Working on")] + subjects, hide: true, width: 170) { .text($0.working ? now : $0.ws) },
        ]
    }

    public static var views: [TablePageLook] {
        func rule(_ col: String, _ op: String, _ v: TableCondition.Value? = nil) -> TableRule { .one(TableCondition(col: col, op: op, v: v)) }
        let latest = [TableSort("written", desc: true)]
        let fresh = TableFilter(rules: [rule("working", "unchecked"), rule("written", "empty"), rule("done", "lt", .number(1))])
        return [
            (id: "subject", name: "By subject", look: TableLook(group: [TableGroup("place")]), empty: nil),
            (id: "working", name: "Working on", look: TableLook(filter: TableFilter(rules: [rule("working", "checked")]), sort: latest), empty: "No paper is being worked on."),
            (id: "recent", name: "Last written", look: TableLook(filter: TableFilter(rules: [rule("written", "filled")]), sort: latest), empty: "Nothing is written on a paper yet."),
            (id: "fresh", name: "Not started", look: TableLook(filter: fresh, group: [TableGroup("ws")]), empty: "Every paper is started."),
        ]
    }
}
