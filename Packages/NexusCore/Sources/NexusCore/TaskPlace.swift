import Foundation

/// One thing, one task on the iPad and iPhone (Dec 17 2026, his essay counselor meeting made a second task for prompts he already
/// had): before a recording's to-do or a message's task becomes a task, the laptop's matcher (nexus `desktop/backend`
/// taskmatch.rs, `taskMatch` through SharedBackend) says where it goes. The same thing is linked into the task he has (its words
/// and note kept in that task's note), a step of a task he has (an essay prompt, a task whose words it repeats) becomes its
/// subtask with its own day, anything else is a new task. A maybe is a new task here: only a clear match changes a task he has.
public enum TaskPlace: Equatable {
    case new
    /// the task he already has for it
    case same(id: String, title: String)
    /// the task it is a step of
    case under(id: String, title: String)

    /// The matcher's answer (`{clear, maybe, part?}`) as a place.
    public static func parse(_ v: JSONValue?) -> TaskPlace {
        func one(_ k: String) -> (String, String)? {
            guard let x = v?[k], let id = x["id"]?.string, !id.isEmpty else { return nil }
            return (id, x["title"]?.string ?? "")
        }
        if let m = one("clear") { return .same(id: m.0, title: m.1) }
        if let m = one("part") { return .under(id: m.0, title: m.1) }
        return .new
    }

    /// Where `title` (due `due`, in subject `subject`; nil = the Inbox) goes, by the laptop's matcher over `folder`. A matcher that
    /// can't answer (an old core, no folder) leaves it new, as before.
    public static func find(title: String, due: String?, subject: String?, folder: URL, backend: SharedBackend = .shared) -> TaskPlace {
        var args: [(String, JSONValue)] = [("title", .string(title))]
        if let d = due, !d.isEmpty { args.append(("due", .string(d))) }
        if let s = subject, !s.isEmpty { args.append(("subject", .string(s))) }
        return parse(try? backend.call("taskMatch", args, folder: folder))
    }

    /// The note of the task he has once `title` from `from` is linked into it: "Also from <from>: <title>" and the new thing's own
    /// note, added once (nil: nothing to add). As the laptop's `task_link_with`.
    public static func linkedNote(_ old: String?, from: String, title: String, note: String?) -> String? {
        let old = (old ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var line = "Also from \(from): \(title)"
        if let n = note?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty, !old.contains(n) { line += "\n" + n }
        if old.contains(line) { return nil }
        return old.isEmpty ? line : old + "\n" + line
    }
}
