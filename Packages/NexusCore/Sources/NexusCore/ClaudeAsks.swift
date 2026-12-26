import Foundation

/// The questions a Claude left for him, and who added a task when a Claude did (the laptop's backend claudeasks.rs and
/// screens/ClaudeAsks.tsx, Dec 22 2026). A question is a task tagged `question`, about any subject; it is never listed as a task.
public enum ClaudeAsks {
    public struct Ask: Identifiable, Equatable {
        public var id: String
        public var question: String
        /// what it is about, without the "Asked by …" line
        public var context: String
        /// who asked, as it signs ("college_essays Claude")
        public var by: String?
        public var workstream: String?
    }

    /// One Claude's questions, under who asks.
    public struct Group: Identifiable, Equatable {
        public var by: String?
        public var asks: [Ask]
        public var id: String { by ?? "" }
    }

    /// Every open question, the oldest ask first: not a parked subject's and not one put off to Someday. `subject`: that subject's
    /// own, for its page (a parked one's too).
    public static func waiting(_ s: Snapshot, subject: String? = nil) -> [Ask] {
        let open: [NexusTask] = s.order.compactMap { s.tasks[$0] }.filter { t in
            guard t.isQuestion, t.hasId, !t.done, !t.someday else { return false }
            if let subject { return t.workstream == subject }
            return !(s.workstream(of: t)?.parked ?? false)
        }
        let sorted = open.sorted { a, b in
            let x = a.added ?? "", y = b.added ?? ""
            return x == y ? a.order < b.order : x < y
        }
        return sorted.map { t in
            let said = Projects.asked(t.note)
            return Ask(id: t.id, question: t.title, context: said.context, by: t.by ?? said.by, workstream: t.workstream)
        }
    }

    public static func grouped(_ asks: [Ask]) -> [Group] {
        var out: [Group] = []
        for a in asks {
            if let i = out.firstIndex(where: { $0.by == a.by }) { out[i].asks.append(a) } else { out.append(Group(by: a.by, asks: [a])) }
        }
        return out
    }

    /// The project a Claude works in ("college_essays Claude" is college_essays, and so is one that adds what it was doing:
    /// "Nexus Claude while tidying Home"); empty for Nexus's own, or one that didn't say.
    public static func project(_ by: String?) -> String {
        let p = (by ?? "").replacingOccurrences(of: #"\s*\bClaude\b[\s\S]*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return p.lowercased() == "nexus" ? "" : p
    }

    /// "Claude asks, from your college_essays project"
    public static func asker(_ by: String?) -> String {
        let p = project(by)
        return p.isEmpty ? "Claude asks" : "Claude asks, from your \(p) project"
    }

    /// A task's chip: "Added by Claude · college_essays"
    public static func addedBy(_ by: String) -> String {
        let p = project(by)
        return p.isEmpty ? "Added by Claude" : "Added by Claude · \(p)"
    }

    /// The open task's line: "Claude added this task, from your college_essays project"
    public static func addedByLong(_ by: String) -> String {
        let p = project(by)
        return p.isEmpty ? "Claude added this task" : "Claude added this task, from your \(p) project"
    }
}
