import Foundation

/// The evening shutdown's deadlines (the laptop's Shutdown.tsx does the same, round 1 of Dec 7): a still-open row says "due today"
/// or "due tomorrow" when it is, the ones due today come first, and carrying what's left to tomorrow leaves the ones due today on
/// today (a deadline isn't moved past by a default) and says so (Sources/Screens/ShutdownSheet.swift).
public enum ShutdownCarry {
    /// "due today" / "due tomorrow" for a deadline on that day, else nil.
    public static func dueWords(_ due: String?, today: String) -> String? {
        guard let due, Days.isIso(due) else { return nil }
        if due == today { return "due today" }
        if due == Days.add(today, 1) { return "due tomorrow" }
        return nil
    }

    /// The rows with the ones due today first, each part in its own order.
    public static func dueFirst<T>(_ rows: [T], today: String, due: (T) -> String?) -> [T] {
        var first: [T] = []
        var rest: [T] = []
        for r in rows {
            if due(r) == today { first.append(r) } else { rest.append(r) }
        }
        return first + rest
    }

    /// What carrying to tomorrow moves: every task but the ones due today and the repeats (they come back on their own).
    public static func carried(_ tasks: [NexusTask], today: String) -> [NexusTask] {
        var out: [NexusTask] = []
        for t in tasks where t.due != today && t.every == nil && t.everyRaw == nil { out.append(t) }
        return out
    }

    /// The line under the still-open rows that are due today, else nil.
    public static func stayNote(_ kept: Int) -> String? {
        if kept <= 0 { return nil }
        return kept == 1 ? "Due today, so it stays here: tomorrow would be late." : "Due today, so these stay here: tomorrow would be late."
    }

    /// The carry switch's words for `moving` tasks, `kept` of them due today and so left.
    public static func toggleWords(_ moving: Int, kept: Int) -> String {
        let what: String = moving == 1 ? "the one" : "the \(moving)"
        let not: String = kept == 0 ? "" : kept == 1 ? " (not the one due today)" : " (not the \(kept) due today)"
        return "Move \(what) still open to tomorrow\(not)"
    }

    /// The toast after closing the day with the carry on: what moved, and the ones due today left on today.
    public static func closedMessage(moved: Int, kept: Int) -> String {
        let tasks: String = moved == 1 ? "1 task" : "\(moved) tasks"
        let stay: String = kept == 1 ? "the one due today stays on today" : "the \(kept) due today stay on today"
        if moved > 0 && kept > 0 { return "Day closed. \(tasks) moved to tomorrow; \(stay)." }
        if moved > 0 { return "Day closed. \(tasks) moved to tomorrow." }
        if kept > 0 { return "Day closed. " + (kept == 1 ? "The one due today stays on today." : "The \(kept) due today stay on today.") }
        return "Day closed. See you tomorrow."
    }
}
