import Foundation

/// The Tasks screen's lenses as the new laptop app works them out (nexus `desktop/backend/src/tasks.rs` `tasks_view`), so both apps'
/// Tasks agree: All, No date and Someday list top-level tasks (their subtasks show under them), the others every matching task.
public enum TaskLenses {
    /// Days the Done lens looks back.
    public static let doneDays = 14
    /// Days since it was added before an open task with nothing planned counts as untouched (tasks.rs `QUIET_DAYS`).
    public static let quietDays = 21

    /// `place`: one subject's own list (a class's Tasks), what shows there (`shows(in:)`); its own page lists its tasks parked or not.
    /// `everyDone`: Done without its two weeks, all that was ever ticked there.
    public static func rows(_ p: Planning, _ lens: Planning.Lens, in place: String? = nil, everyDone: Bool = false) -> [NexusTask] {
        // the one list Today and Home have, least late first
        if lens == .slipped { return place == nil ? p.slipped : p.slipped.filter { $0.shows(in: place) } }
        let s = p.s, today = p.today
        let all = s.order.compactMap { s.tasks[$0] }
        let every = place == nil ? all : all.filter { $0.shows(in: place) }
        func parkedWs(_ t: NexusTask) -> Bool { place == nil && s.workstream(of: t).map { $0.status != "active" } ?? false }
        func open(_ t: NexusTask) -> Bool { !t.done && !parkedWs(t) && !t.someday && !t.isQuestion && !t.isQuietAsk }
        func top(_ t: NexusTask) -> Bool { t.parent == nil }
        func hard(_ t: NexusTask) -> String? { t.due.flatMap { Days.isIso($0) ? $0 : nil } }
        func future(_ t: NexusTask) -> Bool { t.plannedDays.contains { Days.isIso($0) && $0 >= today } }
        func title(_ a: NexusTask, _ b: NexusTask) -> Bool { a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending }
        func sameTitle(_ a: NexusTask, _ b: NexusTask) -> Bool { a.title.localizedCaseInsensitiveCompare(b.title) == .orderedSame }

        let rows = every.filter { t in
            switch lens {
            case .all: return open(t) && top(t)
            case .deadlines: return open(t) && hard(t) != nil
            case .waiting: return open(t) && t.waitingOn != nil
            // to ask someone when you next meet them, one with a day of its own too (AskNext.swift)
            case .asks: return t.ask != nil && !t.done && !parkedWs(t) && !t.someday && !t.isQuestion
            case .noDate: return open(t) && top(t) && hard(t) == nil && t.waitingOn == nil && t.every == nil && t.everyRaw == nil && t.sometime == nil
            // planned for a week or a month, not a day (Sometime.swift)
            case .sometime: return open(t) && t.sometime != nil
            case .slipped: return false // answered above
            case .done:
                if everyDone { return t.done && !parkedWs(t) && !t.isQuestion }
                guard t.done, !parkedWs(t), !t.someday, let d = t.doneOn.map({ String($0.prefix(10)) }), Days.isIso(d) else { return false }
                let n = Days.between(d, today)
                return n >= 0 && n < doneDays
            case .someday: return !t.done && t.someday && (t.ownSomeday || top(t))
            case .quiet:
                guard open(t), top(t), t.waitingOn == nil, t.every == nil, t.everyRaw == nil, t.sometime == nil, !future(t) else { return false }
                guard let a = t.added.map({ String($0.prefix(10)) }), Days.isIso(a), Days.between(a, today) >= quietDays else { return false }
                guard let d = hard(t) else { return true }
                let away: Int = Days.between(today, d)
                return away > 14
            }
        }
        // a stable sort: the comparison, then file order
        let indexed = rows.enumerated().map { ($0.offset, $0.element) }
        func less(_ a: NexusTask, _ b: NexusTask) -> Bool? {
            switch lens {
            case .all:
                switch (hard(a), hard(b)) {
                case let (x?, y?) where x != y: return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                default: return sameTitle(a, b) ? nil : title(a, b)
                }
            case .deadlines:
                if a.key != b.key { return a.key }
                if hard(a) != hard(b) { return (hard(a) ?? "") < (hard(b) ?? "") }
                return sameTitle(a, b) ? nil : title(a, b)
            case .waiting:
                if (a.waitingSince ?? "") != (b.waitingSince ?? "") { return (a.waitingSince ?? "") < (b.waitingSince ?? "") }
                return sameTitle(a, b) ? nil : title(a, b)
            case .asks:
                // by person, the longest waiting first
                let x: String = (a.ask ?? "").lowercased(), y: String = (b.ask ?? "").lowercased()
                if x != y { return x < y }
                if (a.added ?? "") != (b.added ?? "") { return (a.added ?? "") < (b.added ?? "") }
                return nil
            case .slipped: return nil
            case .done:
                if a.doneOn != b.doneOn { return (a.doneOn ?? "") > (b.doneOn ?? "") }
                return sameTitle(a, b) ? nil : title(a, b)
            case .someday:
                let wa = s.workstreams[a.workstream ?? ""]?.name ?? "~", wb = s.workstreams[b.workstream ?? ""]?.name ?? "~"
                if wa != wb { return wa.localizedCaseInsensitiveCompare(wb) == .orderedAscending }
                return nil
            case .noDate:
                return nil
            case .sometime:
                // the soonest week or month first (a week before the month it starts in), then by name
                let x = a.sometime.flatMap(Sometime.read), y = b.sometime.flatMap(Sometime.read)
                if x?.from != y?.from { return (x?.from ?? "~") < (y?.from ?? "~") }
                if x?.week != y?.week { return x?.week == true }
                return sameTitle(a, b) ? nil : title(a, b)
            case .quiet:
                if (a.added ?? "") != (b.added ?? "") { return (a.added ?? "") < (b.added ?? "") }
                return sameTitle(a, b) ? nil : title(a, b)
            }
        }
        return indexed.sorted { x, y in less(x.1, y.1) ?? (x.0 < y.0) }.map(\.1)
    }

    /// How many each lens holds (Someday counts only what was itself sent there).
    public static func count(_ p: Planning, _ lens: Planning.Lens, in place: String? = nil) -> Int {
        let r = rows(p, lens, in: place)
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
