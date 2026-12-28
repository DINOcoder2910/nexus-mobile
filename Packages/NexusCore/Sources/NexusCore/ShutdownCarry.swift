import Foundation

/// The evening shutdown's deadlines (the laptop's Shutdown.tsx does the same, round 1 of Dec 7): a still-open row says "due today"
/// or "due tomorrow" when it is, and the ones due today come first. Where each goes is EveningPlan.swift's.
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
}
