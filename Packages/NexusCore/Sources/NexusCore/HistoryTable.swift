import Foundation

/// The Browser's history as rows of the one table (TableRules), with the laptop's columns and views (its web/Library.tsx). How often he
/// was on a page is the laptop's only: this app keeps a page once a day.
public enum HistoryTable {
    public struct Row: Identifiable, Equatable {
        public let visit: WebHistory.Visit
        public let id: String
        let site: String, on: String
        let time: Int

        public init(_ v: WebHistory.Visit) {
            visit = v
            id = v.id
            site = WebLists.site(v.url)
            on = v.at > 0 ? WebCarry.day(v.at) : ""
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(v.at) / 1000))
            time = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    public static let columns: [DataColumn<Row>] = [
        DataColumn("page", "Page", .text, width: 360) { .text($0.visit.title.isEmpty ? $0.visit.url : $0.visit.title) },
        DataColumn("site", "Site", .choice, width: 170, label: { [$0.site] }) { .text($0.site.isEmpty ? nil : $0.site) },
        DataColumn("on", "Day", .date, width: 120) { .text($0.on.isEmpty ? nil : $0.on) },
        DataColumn("time", "Time", .number, width: 90, label: { [SessionTable.clock($0.time)] }) { $0.on.isEmpty ? .none : .number(Double($0.time)) },
        DataColumn("url", "Address", .text, hide: true, width: 320) { .text($0.visit.url) },
    ]

    public static let views: [(id: String, name: String, look: TableLook, empty: String?)] = {
        let newest = [TableSort("on", desc: true), TableSort("time", desc: true)]
        let week = TableFilter(rules: [.one(TableCondition(col: "on", op: "week"))])
        return [
            ("newest", "Newest", TableLook(sort: newest), nil),
            ("site", "By site", TableLook(sort: newest, group: [TableGroup("site")]), nil),
            ("week", "This week", TableLook(filter: week, sort: [TableSort("time", desc: true)], group: [TableGroup("on", desc: true, by: "day")]), "No pages this week."),
        ]
    }()
}
