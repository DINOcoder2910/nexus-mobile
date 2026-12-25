import Foundation

/// The week's goals (nexus `desktop/src/screens/PlanTools.tsx` WeekGoals): up to three, one checkbox line each in
/// `reviews/<Monday>.goals.md`, above the Planner's days on every device and in the Weekly review.
public enum WeekGoals {
    public static let most = 3

    public struct Goal: Equatable {
        public var text: String
        public var done: Bool
        public init(text: String, done: Bool = false) { self.text = text; self.done = done }
    }

    public static func path(_ monday: String) -> String { "reviews/\(monday).goals.md" }

    /// "- [x] Finish the draft"; a plain "- Finish the draft" is one not done yet.
    public static func parse(_ text: String) -> [Goal] {
        text.components(separatedBy: .newlines).compactMap { raw in
            let l = raw.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("- ") || l.hasPrefix("-\t") else { return nil }
            var rest = String(l.dropFirst()).trimmingCharacters(in: .whitespaces)
            var done = false
            for (box, on) in [("[ ]", false), ("[x]", true), ("[X]", true)] where rest.hasPrefix(box) {
                let after = String(rest.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if !after.isEmpty { rest = after; done = on }
                break
            }
            return rest.isEmpty ? nil : Goal(text: rest, done: done)
        }
    }

    /// The file, as the laptop writes it.
    public static func text(_ goals: [Goal]) -> String {
        let lines = goals.map { Goal(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), done: $0.done) }.filter { !$0.text.isEmpty }
        return "# Goals for the week\n\n" + lines.map { "- [\($0.done ? "x" : " ")] \($0.text)" }.joined(separator: "\n") + "\n"
    }

    /// The Monday of the week holding most of these days, the later one on a tie: a Sunday's look at the days ahead shows next
    /// week's goals. Five weeks (the Month) show their first week's.
    public static func monday(of days: [String]) -> String? {
        guard let first = days.first else { return nil }
        if days.count > 14 { return Days.weekStart(first) }
        var n: [String: Int] = [:]
        for d in days { n[Days.weekStart(d), default: 0] += 1 }
        return n.max { a, b in a.value != b.value ? a.value < b.value : a.key < b.key }?.key
    }
}
