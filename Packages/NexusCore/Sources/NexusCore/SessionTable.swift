import Foundation

/// Every tracked session as rows of the one table (TableRules), with the laptop's columns and views (its time/Sessions.tsx).
public enum SessionTable {
    /// A session with what its columns ask, read once: the day it counts on (a night's belongs to the day before), its subject, its name.
    public struct Row: Identifiable, Equatable {
        public let entry: TimeLog.Entry
        public var id: String { entry.id }
        public let title: String
        let subject: String?
        let on: String
        let from: Int, to: Int?
        let seconds: TimeInterval

        public init(_ e: TimeLog.Entry, title: String, subject: String?, now: Date = Date()) {
            entry = e
            self.title = title
            self.subject = subject
            on = e.startDate.map { Days.today(now: $0) } ?? ""
            from = e.startDate.map { Self.minute($0) } ?? 0
            to = e.endDate.map { Self.minute($0) }
            seconds = e.seconds(now: now)
        }
        private static func minute(_ d: Date) -> Int {
            let c = Days.calendar.dateComponents([.hour, .minute], from: d)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        /// sessions of one name on a subject are one task here, as the laptop has them
        var task: String { entry.task.hasPrefix(TimeLog.studyPrefix) ? entry.task + "\n" + title : entry.task }
    }

    static func clock(_ min: Int) -> String { AppsResults.clockAp(String(format: "%02d:%02d", min / 60, min % 60)) }

    public static func columns(subjects: [TableOption]) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        let devices = [TableOption("laptop", "Laptop"), TableOption("ipad", "iPad"), TableOption("iphone", "iPhone")]
        func some(_ s: String?) -> TableValue { .text(s.flatMap { $0.isEmpty ? nil : $0 }) }
        var hours = C("hours", "Hours", .number, width: 110, label: { [$0.entry.running ? "running" : TimeLog.spentShort($0.seconds)] }) { .number(($0.seconds / 36).rounded() / 100) }
        hours.say = TimeLog.said(hours:)
        let shown: [C] = [
            C("title", "What", .text, width: 320) { some($0.title) },
            C("subject", "Subject", .choice, options: subjects, none: "No subject", width: 170) { some($0.subject) },
            C("on", "Day", .date, width: 120) { some($0.on) },
            C("from", "Started", .number, width: 100, label: { [clock($0.from)] }) { .number(Double($0.from)) },
            C("to", "Ended", .number, hide: true, width: 100, label: { r in r.to.map { [clock($0)] } }) { r in r.to.map { .number(Double($0)) } ?? .none },
            hours,
            C("note", "What you got done", .text, width: 240) { some($0.entry.note) },
        ]
        let more: [C] = [
            C("task", "Task", .choice, hide: true, width: 220, label: { [$0.title] }) { some($0.task) },
            C("focus", "Focus", .yesno, hide: true, width: 90) { .bool(($0.entry.goal ?? 0) > 0) },
            C("device", "Device", .choice, options: devices, hide: true, width: 110) { some($0.entry.device) },
        ]
        return shown + more
    }

    /// The laptop's views: this week by day, this month by subject, all by month, by task; the hours added up in each.
    public static func views(today: String) -> [(id: String, name: String, look: TableLook, empty: String?)] {
        let month = String(today.prefix(7)) + "-01"
        let last = Days.add(String(Days.add(month, 31).prefix(7)) + "-01", -1)
        let week = TableFilter(rules: [.one(TableCondition(col: "on", op: "week"))])
        let days = TableFilter(rules: [.one(TableCondition(col: "on", op: "between", v: .list([.text(month), .text(last)])))])
        let newest = [TableSort("on", desc: true)], calc = ["hours": "sum"]
        return [
            ("week", "This week", TableLook(filter: week, sort: newest, group: [TableGroup("on", desc: true, by: "day")], calc: calc), "Nothing tracked this week."),
            ("month", "This month", TableLook(filter: days, sort: newest, group: [TableGroup("subject")], calc: calc), "Nothing tracked this month."),
            ("all", "All", TableLook(sort: newest, group: [TableGroup("on", desc: true, by: "month")], calc: calc), nil),
            ("task", "By task", TableLook(sort: newest, group: [TableGroup("task")], calc: calc), nil),
        ]
    }
}
