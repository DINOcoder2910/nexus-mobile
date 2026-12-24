import Foundation

/// What a Tasks view lists (Dec 24 2026): the one place that narrows, orders and groups it, for the Tasks screen itself and for a
/// saved view kept on the Second screen, so the two can't show different tasks under one name.
extension TaskView {
    /// a section of the list: its rows under a name ("" when the list isn't grouped)
    public struct Section: Equatable, Identifiable {
        public var key: String
        public var name: String
        /// the subject, when grouped by subject (nil: the Inbox, or another grouping)
        public var workstream: String?
        /// the section of By day
        public var when: TaskWhen?
        public var rows: [NexusTask]
        public var id: String { key }
    }

    /// the place a task lives in, as `ws` and `hideWs` name it
    public static func place(_ t: NexusTask) -> String { t.workstream ?? "inbox" }

    /// left out by what the view hides: a hidden place hides the tasks that live there, a hidden tag every task carrying it
    public static func hides(_ t: NexusTask, ws: [String], tags: [String]) -> Bool {
        ws.contains(place(t)) || t.tags.contains { tags.contains($0) }
    }

    /// what the picked places (a task also in one counts) and tags keep; none picked keeps every task
    public static func picks(_ t: NexusTask, ws: Set<String>, tags: Set<String>) -> Bool {
        (ws.isEmpty || ws.contains(place(t)) || t.also.contains { ws.contains($0) }) && (tags.isEmpty || t.tags.contains { tags.contains($0) })
    }

    /// `rows` in sections, each keeping the list's order: by day, by subject (`name` says a task's), or one without a name
    public static func sections(_ rows: [NexusTask], group: String, _ p: Planning, name: (NexusTask) -> String) -> [Section] {
        if group == "when" {
            // By day (Dec 20 2026, "organising"; the laptop's whenOf): late first, then today, tomorrow, the next 7 days, later and
            // no day
            let slipped = Set(TodayPlan.slipped(p).map(\.task.id))
            return TaskWhen.groups(rows, today: p.today, slipped: slipped).map { g in
                Section(key: "when-\(g.when.rawValue)", name: g.when.label, workstream: nil, when: g.when, rows: g.rows)
            }
        }
        guard group == "subject" else { return rows.isEmpty ? [] : [Section(key: "all", name: "", workstream: nil, when: nil, rows: rows)] }
        var out: [Section] = [], at: [String: Int] = [:]
        for t in rows {
            let k = place(t)
            if let i = at[k] {
                out[i].rows.append(t)
            } else {
                at[k] = out.count
                out.append(Section(key: k, name: name(t), workstream: t.workstream, when: nil, rows: [t]))
            }
        }
        return out
    }

    /// every task the view shows, in its order
    public func rows(_ p: Planning) -> [NexusTask] {
        let places = Set(ws), marks = Set(tags)
        let kept = TaskLenses.rows(p, lens).filter { !Self.hides($0, ws: hideWs, tags: hideTags) && Self.picks($0, ws: places, tags: marks) }
        return short ? TaskLenses.shortestFirst(kept, estimate: { p.estimate($0) }) : kept
    }

    /// the view as the Tasks screen shows it: its rows in its sections
    public func sections(_ p: Planning, name: (NexusTask) -> String) -> [Section] {
        Self.sections(rows(p), group: group, p, name: name)
    }

    /// the first `max` rows of the sections, in order; a section left with none goes
    public static func cut(_ sections: [Section], max: Int) -> [Section] {
        var left = max
        return sections.compactMap { s in
            guard left > 0 else { return nil }
            var cut = s
            cut.rows = Array(s.rows.prefix(left))
            left -= cut.rows.count
            return cut.rows.isEmpty ? nil : cut
        }
    }

    /// the view kept under `name`; nil for none chosen and for one forgotten since (the screen shows its own list then)
    public static func chosen(_ name: String, in views: [TaskView]) -> TaskView? {
        name.isEmpty ? nil : views.first { $0.name == name }
    }
}
