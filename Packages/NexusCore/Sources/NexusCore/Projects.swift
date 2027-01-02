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
        /// its own Claude project's id (`claude_project:`: a Claude Code project's `chan_…`, or a chat project's UUID), once linked
        public var claudeProject: String?
        /// `stage_dates:` as written, and the stages it goes through (ProjectStages)
        public var stageDates: String?
        public var stages = ProjectStages.usual
        /// its GitHub repo, "owner/name"
        public var repo: String?
        public init(stage: String? = nil, goal: String? = nil, next: String? = nil, nextDue: String? = nil, team: String? = nil, claudeProject: String? = nil,
                    stageDates: String? = nil, stages: [String] = ProjectStages.usual, repo: String? = nil) {
            self.stage = stage; self.goal = goal; self.next = next; self.nextDue = nextDue; self.team = team; self.claudeProject = claudeProject
            self.stageDates = stageDates; self.stages = stages; self.repo = repo
        }
    }

    public struct LogEntry: Identifiable, Equatable {
        public var path: String
        public var date: String
        public var title: String
        public var kind: String?
        public var by: String?
        public var text: String
        /// its photos, files in the data folder
        public var photos: [String]
        public var id: String { path }
        public init(path: String, date: String, title: String, kind: String?, by: String?, text: String, photos: [String] = []) {
            self.path = path; self.date = date; self.title = title; self.kind = kind; self.by = by; self.text = text; self.photos = photos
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
        return Standing(stage: get("stage"), goal: get("goal"), next: get("next"), nextDue: get("next_due"), team: get("team"), claudeProject: get("claude_project"),
                        stageDates: get("stage_dates"), stages: ProjectStages.of(d), repo: get("repo"))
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

    /// The photos a log entry shows (`![…](files/…)`), as paths in the data folder: only PNG and JPEG inside the project's own folder
    /// (nexus notebook.rs `photos_in`).
    public static func photos(in body: String, folder: String) -> [String] {
        guard body.contains("!["), let re = try? NSRegularExpression(pattern: #"!\[[^\n]*?\]\(([^)\n]*)\)"#) else { return [] }
        let all = body as NSString
        return re.matches(in: body, range: NSRange(location: 0, length: all.length)).compactMap { m in
            let url = all.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let p = url.removingPercentEncoding ?? url
            guard !p.isEmpty, !p.hasPrefix("/"), !p.contains("\\"), !p.contains(":"), !p.split(separator: "/").contains("..") else { return nil }
            guard ["png", "jpg", "jpeg"].contains((p as NSString).pathExtension.lowercased()) else { return nil }
            return folder.isEmpty ? p : "\(folder)/\(p)"
        }
    }

    /// Every photo of a log over time, the oldest first; empty until two entries have one (then there is something to compare).
    public static func photoStrip(_ log: [LogEntry]) -> [(path: String, entry: LogEntry)] {
        let with = log.filter { !$0.photos.isEmpty }
        return with.count < 2 ? [] : with.reversed().flatMap { l in l.photos.map { ($0, l) } }
    }

    /// `projLog`'s arguments for a one-line entry with its photos, or nil when it says nothing and has none.
    public static func logArgs(project: String, kind: String, text: String, photos: [Data]) -> [(String, JSONValue)]? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty || !photos.isEmpty else { return nil }
        var out: [(String, JSONValue)] = [("id", .string(project)), ("kind", .string(kind)), ("text", .string(words))]
        let pics = photos.prefix(ProjectNotebook.photosMax).enumerated().map { i, p in
            JSONValue.object([("name", .string("Photo \(i + 1).jpg")), ("data", .string(p.base64EncodedString()))])
        }
        if !pics.isEmpty { out.append(("photos", .array(pics))) }
        return out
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
        return WrittenWords.plain(noPics).replacingOccurrences(of: #"[#*_`>]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The same, with its bold, links and chips left in for WrittenLine to draw.
    public static func written(_ text: String) -> String {
        text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^[ \t]*(#{1,6}|>)[ \t]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The log: the dated notes directly in the project's folder, newest first. `read` gives a file's text by its relative path.
    public static func log(folder: String, files: [String], read: (String) -> String?) -> [LogEntry] {
        files.compactMap { path -> LogEntry? in
            guard path.hasPrefix(folder + "/") else { return nil }
            let name = String(path.dropFirst(folder.count + 1))
            guard !name.contains("/"), let d = dated(name) else { return nil }
            let h = head(read(path) ?? "")
            return LogEntry(path: path, date: d.date, title: d.title, kind: h.kind, by: h.by, text: h.body, photos: photos(in: h.body, folder: folder))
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

    // MARK: the link with its own Claude project

    /// What he pastes into a project's own Claude project to link it with Nexus both ways (`<NAME>` its name): the laptop's
    /// nexus dev/shared/project-link/prompt.txt, word for word (SharedCasesTests checks this copy against the Fixtures one).
    public static let linkWords = #"""
This project is <NAME>, one of my side projects in Nexus (my planner, under Projects). Reach Nexus with the Nexus connector; if its tools aren't here, tell me once that the connector needs turning on for this project.

Linking up, first thing in every conversation
- Call `project` with "<NAME>" and read its brief, decisions, log, answered questions and `inbox` before anything else. If Nexus has no project of that name yet, make it with `start_project` (name "<NAME>"), then read it.
- If `project` shows no `claudeProject` and you know this Claude project's link or id (a Claude Code project's is claude.ai/code/project/chan_…), save it with `set_project_stage` (`claude_project`), so Nexus can open this project.

Keeping Nexus current, without asking
- At the end of a real step (something built, tested, found or decided), `log_project` one short entry (kind progress, blocker or idea). A choice we settle goes in with `project_decision`; when how it works, the parts or the open questions change, rewrite that section with `update_brief`; move the stage or the next milestone with `set_project_stage`.
- A question only I can settle (a purchase, a measurement, a choice between options) goes to me with `ask_user`, with the options and what you'd pick. When I answer one (here in chat, or by settling it in a decision), record it with `answer_question` (its id from `project`) so Nexus stops showing it as waiting.
- Things I have to do go in as tasks with `add_task`, subject "<NAME>".

Talking with Nexus, both ways
- The Nexus Claude (mailbox "Nexus") and my other projects' Claudes write to you through Nexus: whatever `project` shows under `inbox` is for you. Answer each with `send_message` (`re` its id), or `close_message` it when nothing needs saying.
- To ask Nexus or another project something, `send_message` with `from` "<NAME>" and `to` "Nexus" or that project's name. Nobody is woken by a message: the answer waits in your `inbox` for next time, so don't wait for it in this chat.
- If this project can run scheduled tasks, set one up once, daily, that calls `project` for "<NAME>" and answers what waits in its inbox, so Nexus's messages get picked up even when I'm not here.

Always
- If the project keeps an engineering notebook (an FTC team's): after a real working session, `log_project` kind notebook with ## Goal, ## What we did, ## Results and tests, ## Decisions and why, ## Next, and a `Team: … · Hours: … · Area: …` line. Only names and numbers I gave you; never invent them. `project` with notebook: true reads the whole notebook, oldest first.
- Pass `as`: "<NAME> Claude" on every write. One log entry per sitting, not per message. Never put passwords or keys in Nexus.

"""#

    /// The link prompt for one project, its name filled in.
    public static func linkPrompt(_ name: String) -> String {
        linkWords.replacingOccurrences(of: "<NAME>", with: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Where a new Claude Code project is made (Projects › New project).
    public static let newProjectURL = "https://claude.ai/code/projects/browse"

    /// Where the words go inside a Claude Code project.
    public static let linkWhere = "the gear at the top of the project › Project settings › General › Project instructions"

    /// Where a project's Claude lives: a Claude Code project's page, or a chat project's in claude.ai.
    public static func claudeProjectURL(_ id: String) -> String {
        id.hasPrefix("chan_") ? "https://claude.ai/code/project/\(id)" : "https://claude.ai/project/\(id)"
    }
}
