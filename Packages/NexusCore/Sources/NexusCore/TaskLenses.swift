import Foundation

/// The Tasks screen's lenses: the laptop's own (nexus core planview.rs `Lenses`, asked through PlanCore), so both apps' Tasks agree.
/// All, No date and Someday list top-level tasks (their subtasks show under them), the others every matching task.
public enum TaskLenses {
    /// The core's name of each lens.
    static func name(_ lens: Planning.Lens) -> String {
        switch lens {
        case .all: return "all"
        case .deadlines: return "deadlines"
        case .waiting: return "waiting"
        case .noDate: return "nodate"
        case .slipped: return "slipped"
        case .quiet: return "quiet"
        case .done: return "done"
        case .sometime: return "sometime"
        case .someday: return "someday"
        }
    }

    public static func rows(_ p: Planning, _ lens: Planning.Lens) -> [NexusTask] {
        p.once(\.lenses[at: name(lens)]) { p.core.tasks(p.core.index.lens(lens: name(lens), today: p.today), in: p.s) }
    }

    /// How many each lens holds (Someday counts only what was itself sent there).
    public static func count(_ p: Planning, _ lens: Planning.Lens) -> Int {
        let r = rows(p, lens)
        return lens == .someday ? r.filter(\.ownSomeday).count : r.count
    }

    /// Days past its deadline (nil when not late).
    public static func late(_ t: NexusTask, today: String) -> Int? {
        guard let d = t.due, Days.isIso(d), d < today else { return nil }
        return Days.between(d, today)
    }

    /// Open tasks whose titles say the same thing (desktop `improve.rs` `alike`): the same words, or three or more shared with
    /// at most one different, the little words left out. Each pair once, the first in file order first.
    /// Shortest first (the laptop's Tasks toggle): by estimate in hours, the unestimated last, ties kept in their order.
    public static func shortestFirst(_ rows: [NexusTask], estimate: (NexusTask) -> Double?) -> [NexusTask] {
        var keyed: [(order: Int, hours: Double, task: NexusTask)] = []
        for (i, t) in rows.enumerated() {
            let h: Double = estimate(t) ?? 1_000_000
            keyed.append((order: i, hours: h, task: t))
        }
        keyed.sort { a, b in
            if a.hours != b.hours { return a.hours < b.hours }
            return a.order < b.order
        }
        return keyed.map { $0.task }
    }

    public static func lookAlikes(_ p: Planning) -> [(NexusTask, NexusTask)] {
        let open = rows(p, .all).filter { $0.every == nil && $0.everyRaw == nil }
        var out: [(NexusTask, NexusTask)] = []
        var seen = Set<String>()
        for (i, a) in open.enumerated() {
            for b in open.dropFirst(i + 1) where !seen.contains(b.id) && alike(a.title, b.title) {
                seen.insert(b.id)
                out.append((a, b))
            }
        }
        return out
    }

    static func titleWords(_ t: String) -> Set<String> {
        let small: Set<String> = ["the", "a", "an", "to", "of", "for", "and", "on", "in", "my", "with", "at"]
        let words = t.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(words.filter { !small.contains($0) })
    }

    public static func alike(_ a: String, _ b: String) -> Bool {
        let x = titleWords(a), y = titleWords(b)
        if x.isEmpty || y.isEmpty { return false }
        if x == y { return true }
        let same = x.intersection(y).count
        let all = x.union(y).count
        return same >= 3 && all - same <= 1
    }
}
