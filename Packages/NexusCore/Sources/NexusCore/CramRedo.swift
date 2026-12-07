import Foundation

/// Cram's Redo your mistakes, as the laptop's Cram.tsx shows it since Dec 7 (round 6, A1): the section and its Go through them show
/// whenever the subject has any mistake, even one marked Hard today (whose redo waits three days), with "N mistakes, M due". The
/// count is cram's own `mistakes: {total, due}` (nexus desktop/backend/src/cram.rs, from `mistakes_view`); a core from before it
/// has none, and the subject's mistake stack (`mistakeStack`) counts them instead.
public enum CramRedo {
    public struct Count: Equatable, Sendable {
        public var total: Int
        public var due: Int
        public init(total: Int, due: Int) { self.total = total; self.due = due }
    }

    /// cram's `mistakes`, or nil on a core whose cram has none
    public static func read(_ cram: JSONValue) -> Count? {
        guard let m = cram["mistakes"], let t = m["total"]?.number else { return nil }
        let d: Double = m["due"]?.number ?? 0
        return Count(total: Int(t), due: Int(d))
    }

    /// the same count from the subject's mistake stack (its questions and the redos its own pages keep)
    public static func of(_ s: MistakeStack.Stack) -> Count {
        Count(total: s.total, due: s.due)
    }

    /// whether Redo your mistakes shows: its redo tiles, or any mistake to go through
    public static func shows(redo: Int, count: Count?) -> Bool {
        if redo > 0 { return true }
        guard let count else { return false }
        return count.total > 0
    }

    /// "3 mistakes, 1 due", "1 mistake"
    public static func line(_ c: Count) -> String {
        let n: String = c.total == 1 ? "1 mistake" : "\(c.total) mistakes"
        return c.due > 0 ? "\(n), \(c.due) due" : n
    }
}
