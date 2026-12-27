import Foundation

/// Tasks as rows of the one table (TableRules): every fact a column, with the laptop's ids and choices (TaskTable.tsx), so a view of the
/// Table look (views/tasks.json) says the same on every device.
public enum TaskTable {
    /// A task with what its columns ask that isn't its own (its steps, the task it is part of), read once, so a sort doesn't walk the lists.
    public struct Row: Identifiable, Equatable {
        public let task: NexusTask
        public var id: String { task.id }
        let done: Bool
        let when: TaskWhen
        let stepsLeft: Int?
        let partOf: String?
        let sometime: String?
        /// minutes tracked on it and on what is under it
        let tracked: Int

        /// `spent`: the seconds tracked on each task (TimeLog.byTask)
        public init(_ t: NexusTask, in s: Snapshot, today: String, spent: [String: TimeInterval] = [:]) {
            task = t
            done = t.isDone(on: today)
            when = TaskWhen.of(t, today: today)
            let kids = s.children(of: t)
            stepsLeft = kids.isEmpty ? nil : kids.filter { !$0.done }.count
            partOf = t.parent.flatMap { s.tasks[$0]?.title }
            sometime = t.sometime.flatMap { Sometime.read($0) }.map { Sometime.label($0, today: today) }
            tracked = spent.isEmpty ? 0 : Int(s.withSubtasks(t.id).reduce(0) { $0 + (spent[$1] ?? 0) } / 60)
        }
        var status: String { done ? "done" : task.waitingOn != nil ? "waiting" : task.someday ? "someday" : "open" }
        /// its next planned day, else the last one that went by
        func plan(_ today: String) -> String? {
            let days = task.plannedDays.filter { Days.isIso($0) }
            return days.filter { $0 >= today }.min() ?? days.last
        }
        var hours: Double? { task.estHours.flatMap { $0 > 0 ? ($0 * 100).rounded() / 100 : nil } }
        var repeats: String? {
            guard let e = task.every else { return task.everyRaw }
            let base: String
            switch e.freq {
            case "day": base = "daily"
            case "week": base = e.on.isEmpty ? "weekly" : "weekly on " + e.on.joined(separator: ", ")
            default: base = e.freq
            }
            return e.until.map { "\(base) until \($0)" } ?? base
        }
    }

    /// The columns, for these rows. `places` are the workstreams in his order; a parked one is a choice only while a task here is in it.
    public static func columns(_ rows: [Row], places: [Workstream], today: String) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        func day(_ s: String?) -> TableValue { .text(s.flatMap { $0.isEmpty ? nil : String($0.prefix(10)) }) }
        func some(_ s: String?) -> TableValue { .text(s.flatMap { $0.isEmpty ? nil : $0 }) }
        func number(_ n: Double?) -> TableValue { n.map { .number($0) } ?? .none }
        let used = Set(rows.compactMap(\.task.workstream))
        let subjects = [TableOption("inbox", "Inbox")] + places.filter { !$0.parked || used.contains($0.id) }.map { TableOption($0.id, $0.name, mark: $0.color) }
        let tags = Set(rows.flatMap(\.task.tags)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { TableOption($0, $0) }
        let status = [TableOption("open", "Open"), TableOption("waiting", "Waiting", mark: "orange"), TableOption("someday", "Someday"), TableOption("done", "Done", mark: "done")]
        let when = TaskWhen.allCases.map { TableOption($0.rawValue, $0.label, mark: $0 == .late ? "orange" : nil) }
        // (hours are said as time, in a cell and added up at the foot: "1h 30m")
        var est = C("est", "Hours", .number, none: "No length", width: 86) { number($0.hours) }
        est.say = TimeLog.said(hours:)
        var spent = C("spent", "Hours tracked", .number, hide: true, width: 110, label: { [TimeLog.spent(TimeInterval($0.tracked * 60))] }) {
            number($0.tracked > 0 ? (Double($0.tracked) / 60 * 100).rounded() / 100 : nil)
        }
        spent.say = TimeLog.said(hours:)
        let shown: [C] = [
            C("title", "Task", .text, width: 340) { some($0.task.title) },
            C("ws", "Subject", .choice, options: subjects, width: 150) { .text($0.task.workstream ?? "inbox") },
            C("due", "Deadline", .date, none: "No deadline", width: 116) { day($0.task.due) },
            C("plan", "Planned", .date, none: "Not planned", width: 124) { day($0.plan(today)) },
            est,
            C("star", "Starred", .yesno, width: 84) { .bool($0.task.key) },
            C("tags", "Tags", .many, options: tags, none: "No tags", width: 140) { .many($0.task.tags) },
            C("status", "Status", .choice, options: status, width: 110) { .text($0.status) },
            C("wait", "Waiting on", .text, none: "Nobody", width: 140) { some($0.task.waitingOn) },
        ]
        let more: [C] = [
            C("every", "Repeats", .text, none: "Once", hide: true, width: 140) { some($0.repeats) },
            C("added", "Added", .date, none: "Not known", hide: true, width: 110) { day($0.task.added) },
            C("done", "Done on", .date, none: "Not done", hide: true, width: 110) { day($0.task.doneOn) },
            C("when", "When", .choice, options: when, hide: true, width: 120) { .text($0.when.rawValue) },
            C("sometime", "Sometime", .text, none: "No week or month", hide: true, width: 130) { some($0.sometime) },
            spent,
            C("steps", "Steps left", .number, hide: true, width: 100) { number($0.stepsLeft.map { Double($0) }) },
            C("parent", "Part of", .text, hide: true, width: 180) { some($0.partOf) },
            C("by", "Added by", .text, none: "You", hide: true, width: 130) { some($0.task.by.map { ClaudeAsks.addedBy($0) }) },
        ]
        return shown + more
    }

    /// The views the Table opens with, the laptop's.
    public static let views: [(id: String, name: String, look: TableLook)] = [
        ("order", "In order", TableLook(calc: ["est": "sum"])),
        ("day", "By day", TableLook(group: [TableGroup("when")], calc: ["est": "sum"])),
        ("subject", "By subject", TableLook(group: [TableGroup("ws")], calc: ["est": "sum"])),
        ("long", "Longest first", TableLook(sort: [TableSort("est", desc: true), TableSort("due")], calc: ["est": "sum"])),
    ]
}
