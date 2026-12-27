import Foundation

/// A project's queries as rows of the one table (TableRules), with the laptop's column ids and views (nexus
/// `desktop/src/screens/Queries.tsx`), so a view saved on one (views/queries.json) says the same on the other. The views hold columns
/// and filters only: the people stay in memory.
public enum QueryTable {
    public static func columns(now: Date, calendar: Calendar = .current) -> [DataColumn<Queries.Person>] {
        typealias C = DataColumn<Queries.Person>
        func some(_ s: String) -> TableValue { s.isEmpty ? .none : .text(s) }
        func day(_ ms: Double) -> TableValue { ms > 0 ? .text(Days.iso(Date(timeIntervalSince1970: ms / 1000))) : .none }
        let channels = Queries.Channel.allCases.map { TableOption($0.rawValue, $0.label) }
        let status = [TableOption("replied", "Replied", mark: "green"), TableOption("new", "New", mark: "green"),
                      TableOption("followed", "Waiting for them", mark: "orange"), TableOption("closed", "Closed", mark: "done")]
        let shown: [C] = [
            C("name", "Name", .text, width: 190) { .text($0.who) },
            C("ask", "What they asked", .text, width: 250) { some($0.ask) },
            C("status", "Status", .choice, options: status, width: 150, label: { [Queries.statusWords($0, now: now, calendar: calendar)] }) { .text($0.status.rawValue) },
            C("heard", "Last wrote", .date, width: 120) { day($0.heard) },
            C("followed", "Last follow-up", .date, none: "Not yet", width: 130) { day($0.followedAt) },
            C("by", "Followed up by", .choice, options: channels + [TableOption("call", "Call")], width: 136) { p in
                p.followedAt > 0 ? .text(p.followedBy?.rawValue ?? "call") : .none
            },
        ]
        let more: [C] = [
            C("wait", "Days waiting", .number, hide: true, width: 116) { p in
                p.status == .followed && p.followedAt > 0 ? .number(Double(Queries.daysSince(p.followedAt, now: now, calendar: calendar))) : .none
            },
            C("prefers", "Prefers", .choice, options: channels, hide: true, width: 110) { some($0.prefers) },
            C("email", "Email", .text, hide: true, width: 210) { some($0.email) },
            C("phone", "Phone", .text, hide: true, width: 150) { some($0.phone) },
            C("at", "First wrote", .date, hide: true, width: 120) { day($0.wrote) },
            C("calls", "Calls", .number, hide: true, width: 90) { p in .number(Double(p.lines.filter { $0.call != nil }.count)) },
        ]
        return shown + more
    }

    private static func standing(_ ids: [String], sort: [TableSort] = []) -> TableLook {
        TableLook(filter: TableFilter(rules: [.one(TableCondition(col: "status", op: "any", v: .list(ids.map { .text($0) })))]), sort: sort)
    }

    /// The laptop's views; `empty` is what one with nobody in it says.
    public static let views: [(id: String, name: String, look: TableLook, empty: String)] = [
        ("open", "Open", standing(["replied", "new", "followed"]), "Nobody is waiting on you."),
        ("needs", "Needs you", standing(["replied", "new"]), "Nobody is waiting on you."),
        ("quiet", "No reply yet", standing(["followed"], sort: [TableSort("followed")]), "Everyone you wrote to has answered."),
        ("closed", "Closed", standing(["closed"]), "Nobody is closed."),
    ]
}
