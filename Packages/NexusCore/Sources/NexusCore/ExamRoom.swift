import Foundation

/// Which exam a task's panel shows the room and time of (Dec 11 2026, his Econ final: "what room is my exam in? It's not on the
/// task"). The laptop's backend answers this as `task`'s `exam` (nexus exams.rs `exam_for_task`); here it is read from the
/// `finals` rows Home already has: the exam's own task, or his own "<Subject> final exam" written beside it (a twin made before
/// adoption), matched by subject and day.
public enum ExamRoom {
    /// "Economics HL final exam", "Paper 1 exam", "Exams": "exam" is the last word (not "exam notes", not "mini-exam prep")
    public static func looksLikeExam(_ title: String) -> Bool {
        let words: [Substring] = title.split(separator: " ")
        guard let last = words.last?.lowercased() else { return false }
        return last == "exam" || last == "exams"
    }

    /// the finals row for this task, or nil
    public static func row(forId id: String, title: String, done: Bool, workstream: String?, due: String?, in rows: [JSONValue]) -> JSONValue? {
        if let own = rows.first(where: { $0["id"]?.string == id }) { return own }
        guard !done, looksLikeExam(title), let ws = workstream, let day = due else { return nil }
        return rows.first { $0["ws"]?["id"]?.string == ws && $0["date"]?.string == day }
    }

    public static func row(for t: NexusTask, in rows: [JSONValue]) -> JSONValue? {
        row(forId: t.id, title: t.title, done: t.done, workstream: t.workstream, due: t.due, in: rows)
    }
}
