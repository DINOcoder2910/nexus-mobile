import Foundation

/// A side project (a workstream of kind `project`), read the way the laptop's project page reads it (nexus
/// desktop/backend/src/projects.rs): where it stands from its workstream.yaml (`stage`, `goal`, `next`, `next_due`), its log
/// from the dated notes in its folder ("2026-12-04 Feeder test.md", each starting `*progress · Paper sorter Claude*`), and
/// the questions its own Claude left (tasks tagged `question`), answered by adding "Answer (day): …" to the note and ticking it.
public enum Projects {
    public static let questionTag = "question"
    /// The laptop's `LOG_KINDS` (projects.rs). A `notebook` entry is an FTC-style engineering notebook page: `## Goal`,
    /// `## What we did`, `## Results and tests`, `## Decisions and why`, `## Next`, a `Team: … · Hours: … · Area: …` line and
    /// photos from the project's `files/`.
    public static let kinds = ["progress", "decision", "question", "blocker", "idea", "notebook"]

    public struct Standing: Equatable {
        public var stage: String?
        public var goal: String?
        public var next: String?
        public var nextDue: String?
        /// who works on it (`team:`, the engineering notebook's team): a project with a team keeps a notebook from its first entry
        public var team: String?
        public init(stage: String? = nil, goal: String? = nil, next: String? = nil, nextDue: String? = nil, team: String? = nil) {
            self.stage = stage; self.goal = goal; self.next = next; self.nextDue = nextDue; self.team = team
        }
    }

    public struct LogEntry: Identifiable, Equatable {
        public var path: String
        public var date: String
        public var title: String
        public var kind: String?
        public var by: String?
        public var text: String
        public var id: String { path }
        public init(path: String, date: String, title: String, kind: String?, by: String?, text: String) {
            self.path = path; self.date = date; self.title = title; self.kind = kind; self.by = by; self.text = text
        }
    }

    /// The stage, goal and next milestone from a workstream.yaml's text (nil fields when it has none or doesn't parse).
    public static func standing(_ yaml: String) -> Standing {
        guard let d = try? YamlValue.document(yaml) else { return Standing() }
        func get(_ k: String) -> String? {
            guard let v = d[k] else { return nil }
            let s = (v.string ?? v.number.map(JSONValue.format) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s
        }
        return Standing(stage: get("stage"), goal: get("goal"), next: get("next"), nextDue: get("next_due"), team: get("team"))
    }

    /// A dated note's day and title from its file name ("2026-12-04 Feeder test.md"), nil for any other file.
    public static func dated(_ fileName: String) -> (date: String, title: String)? {
        guard fileName.hasSuffix(".md") else { return nil }
        let stem = String(fileName.dropLast(3))
        guard stem.count >= 10 else { return nil }
        let day = String(stem.prefix(10))
        guard day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        return (day, stem.dropFirst(10).trimmingCharacters(in: .whitespaces))
    }

    /// A log entry's kind and writer from its first line (`*blocker · Bed alarm Claude*`), and the words after it.
    public static func head(_ text: String) -> (kind: String?, by: String?, body: String) {
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let first = lines.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if first.count > 2, first.hasPrefix("*"), first.hasSuffix("*"), !first.hasPrefix("**") {
            let inner = String(first.dropFirst().dropLast())
            if let r = inner.range(of: " · ") {
                let kind = String(inner[..<r.lowerBound])
                if kinds.contains(kind) {
                    let body = lines.count > 1 ? String(lines[1]) : ""
                    return (kind, String(inner[r.upperBound...]), body.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        return (nil, nil, text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// What a kind's chip says ("Notebook", "Blocker").
    public static func kindName(_ kind: String) -> String {
        if kind == "notebook" { return "Engineering notebook" }
        return "\(kind.prefix(1).uppercased())\(kind.dropFirst())"
    }

    /// How a project is moving (the laptop's Project.tsx ProjectPulse, Dec 11 2026): its log entries a week over the last `count`
    /// weeks, oldest first, the week ending today last. An entry dated after today or before the first week is left out.
    public static func weeks(_ log: [LogEntry], today: String, count: Int = 8) -> [Int] {
        var out = Array(repeating: 0, count: count)
        for l in log where Days.isIso(l.date) {
            let days = Days.between(l.date, today)
            let w = days / 7
            if days >= 0 && w < count { out[count - 1 - w] += 1 }
        }
        return out
    }

    /// Each kind of entry in the log and how many it has, in the kinds' own order ("progress" 4, "idea" 2).
    public static func kindCounts(_ log: [LogEntry]) -> [(kind: String, count: Int)] {
        var out: [(kind: String, count: Int)] = []
        for k in kinds {
            var n = 0
            for l in log where l.kind == k { n += 1 }
            if n > 0 { out.append((k, n)) }
        }
        return out
    }

    /// The project keeps an engineering notebook (the laptop's Project.tsx:306): it has a notebook entry, or a team.
    public static func keepsNotebook(_ standing: Standing, log: [LogEntry]) -> Bool {
        if standing.team != nil { return true }
        for l in log where l.kind == "notebook" { return true }
        return false
    }

    // MARK: Log it, after a timer on a side project stops (the laptop's timer.tsx offerLogIt)

    /// The side project a stopped session counts toward (its task's workstream, or `study:<id>`), when it is one and the session
    /// lasted a minute or more; nil otherwise.
    public static func logItProject(task: String, seconds: TimeInterval, in s: Snapshot) -> Workstream? {
        guard seconds >= 60 else { return nil }
        var wsId: String?
        if task.hasPrefix("study:") {
            wsId = String(task.dropFirst(6))
        } else {
            wsId = s.tasks[task]?.workstream
        }
        guard let id = wsId, !id.isEmpty, let ws = s.workstreams[id], ws.kind == "project" else { return nil }
        return ws
    }

    /// Log it's title: the session's words (else the project's name), at most 60 characters.
    public static func logItTitle(_ words: String, project: String) -> String {
        let t: String = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((t.isEmpty ? project : t).prefix(60))
    }

    /// `projLog`'s arguments for Log it: a progress line "<title>: 45m on the timer".
    public static func logItArgs(project: String, title: String, seconds: TimeInterval) -> [(String, JSONValue)] {
        let spent: String = TimeLog.spent(seconds)
        return [("id", .string(project)), ("kind", .string("progress")), ("title", .string(title)),
                ("text", .string("\(title): \(spent) on the timer"))]
    }

    /// The notebook template's Hours for a session: tenths of an hour ("0.8", "1.5"), at least 0.1.
    public static func hours(_ seconds: TimeInterval) -> String {
        let tenths: Int = Swift.max(1, Int((seconds / 360).rounded()))
        let whole: Int = tenths / 10
        let rest: Int = tenths % 10
        return rest == 0 ? "\(whole)" : "\(whole).\(rest)"
    }

    /// A log entry's words for its row: photos (`![…](files/…)`) left out, markdown marks dropped.
    public static func gist(_ text: String) -> String {
        let noPics = text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
        return noPics.replacingOccurrences(of: #"[#*_`>]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The log: the dated notes directly in the project's folder, newest first. `read` gives a file's text by its relative path.
    public static func log(folder: String, files: [String], read: (String) -> String?) -> [LogEntry] {
        files.compactMap { path -> LogEntry? in
            guard path.hasPrefix(folder + "/") else { return nil }
            let name = String(path.dropFirst(folder.count + 1))
            guard !name.contains("/"), let d = dated(name) else { return nil }
            let h = head(read(path) ?? "")
            return LogEntry(path: path, date: d.date, title: d.title, kind: h.kind, by: h.by, text: h.body)
        }
        .sorted { $0.date != $1.date ? $0.date > $1.date : $0.path < $1.path }
    }

    public static func isQuestion(_ t: NexusTask) -> Bool { t.tags.contains(questionTag) }

    /// Who asked (from "Asked by Paper sorter Claude. …"), and the context without that line.
    public static func asked(_ note: String?) -> (by: String?, context: String) {
        let parts = (note ?? "").components(separatedBy: "\n\n")
        var by: String?
        var keep: [String] = []
        for p in parts {
            let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("Asked by "), let dot = t.range(of: ".") {
                by = String(t[t.index(t.startIndex, offsetBy: 9)..<dot.lowerBound])
            } else if !t.isEmpty { keep.append(t) }
        }
        return (by, keep.joined(separator: "\n\n"))
    }

    /// The question's note with the answer added, as the laptop's projAnswer writes it.
    public static func answered(note: String?, answer: String, on day: String) -> String {
        let before = note.map { $0.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) }.flatMap { $0.isEmpty ? nil : $0 }
        return (before.map { $0 + "\n\n" } ?? "") + "Answer (\(day)): " + answer.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
