import Foundation

/// A side project's stages and the day each began (the laptop's projects.rs `stages_of`, `stage_dates`, `stage_dates_at`, test
/// `each_stage_keeps_the_day_it_began`). `stage_dates` in workstream.yaml is one line: "idea 2026-12-01, building 2026-12-09". Whoever
/// writes `stage` writes it too, in the same edit (WorkstreamEditor.stage).
public enum ProjectStages {
    public static let paused = "paused"
    public static let usual = ["idea", "designing", "building", "testing", "using", "paused", "done"]
    /// a venture's own (the laptop's income.rs, joined to a project by its `venture:`)
    public static let venture = ["idea", "learning", "trying", "ready", "live", "paused"]

    public struct Day: Equatable, Sendable {
        public var stage: String
        public var day: String
        public init(_ stage: String, _ day: String) { self.stage = stage; self.day = day }
    }

    /// The stage words of a workstream.yaml's details.
    public static func of(_ details: JSONValue) -> [String] {
        details["venture"]?.string != nil ? venture : usual
    }

    public static func days(_ line: String?) -> [Day] {
        (line ?? "").components(separatedBy: ",").compactMap { x in
            let t = x.trimmingCharacters(in: .whitespaces)
            guard let r = t.range(of: " ", options: .backwards) else { return nil }
            let day = String(t[r.upperBound...])
            guard Days.isIso(day) else { return nil }
            return Day(t[..<r.lowerBound].trimmingCharacters(in: .whitespaces), day)
        }
    }

    /// `stage_dates` once the project is at `to`: that stage keeps its day or begins today, the ones after it are open again; paused
    /// stands outside the order and forgets nothing.
    public static func line(_ was: String?, stages: [String], to: String, today: String) -> String {
        func at(_ x: String) -> Int { stages.firstIndex(of: x) ?? -1 }
        var kept = days(was).filter { $0.stage == to || ($0.stage != paused && (to == paused || at($0.stage) < at(to))) }
        if !kept.contains(where: { $0.stage == to }) { kept.append(Day(to, today)) }
        return kept.map { "\($0.stage) \($0.day)" }.joined(separator: ", ")
    }

    /// A step of the page's line of stages.
    public struct Step: Identifiable, Equatable, Sendable {
        public enum At: Sendable { case past, here, held, ahead }
        public var stage: String
        public var at: At
        /// "13 December", "since 13 December" on the one it is at; nil when the day isn't known
        public var day: String?
        public var id: String { stage }
        public var name: String { ProjectStages.name(stage) }
    }

    /// The line: every stage but Paused. While paused the line waits (`held`) at the last stage that has its day.
    public static func steps(stage: String?, dates: String?, stages: [String]) -> [Step] {
        let steps = stages.filter { $0 != paused }
        let known = days(dates)
        func day(_ s: String) -> String? { known.last { $0.stage == s }?.day }
        let now = stage ?? steps.first ?? "idea"
        let held = now == paused
        let at = held ? (steps.lastIndex { day($0) != nil } ?? -1) : (steps.firstIndex(of: now) ?? -1)
        return steps.enumerated().map { i, s in
            let words = i <= at ? day(s).map(dayMonth) : nil
            let here = i == at && !held
            return Step(stage: s, at: here ? .here : i == at ? .held : i < at ? .past : .ahead, day: here ? words.map { "since " + $0 } : words)
        }
    }

    public static func name(_ stage: String) -> String { stage.prefix(1).uppercased() + stage.dropFirst() }

    /// "13 December"
    static func dayMonth(_ iso: String) -> String {
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        guard Days.isIso(iso), let m = Int(iso.dropFirst(5).prefix(2)), let d = Int(iso.suffix(2)), (1...12).contains(m) else { return iso }
        return "\(d) \(months[m - 1])"
    }
}

/// A project's log as one stream (the laptop's ProjectLog.tsx): its dated entries and the brief's decisions, newest first, filtered by
/// the small tabs. What it says is the laptop's, word for word.
public enum ProjectLog {
    public static let first = 12
    /// an entry's kind as it is said after its words
    static let said = ["progress": "progress", "decision": "decided", "blocker": "problem", "question": "question", "idea": "idea", "notebook": "engineering notebook"]

    public struct Item: Identifiable, Equatable {
        public enum What: Equatable { case entry(Projects.LogEntry), decision(WorkstreamText.Decision) }
        public var id: String
        public var date: String?
        public var what: What
        /// the first of its day, which says the day
        public var opensDay = false
        /// the dot's colour goes by it
        public var kind: String? {
            switch what {
            case .entry(let l): return l.kind
            case .decision: return "decision"
            }
        }
    }

    public struct Photo: Identifiable, Equatable {
        public var path: String
        public var entry: Projects.LogEntry
        public var id: String { entry.path + "|" + path }
    }

    /// What an entry or a decision says: its words, more under them, and the quiet words after ("problem, by its Claude").
    public struct Words: Equatable {
        public var text: String
        public var more: String
        public var quiet: String
    }

    /// The tabs, and the kinds under More.
    public static func tabs(_ log: [Projects.LogEntry], decisions: Int) -> (tabs: [String], more: [String]) {
        func has(_ k: String) -> Bool { log.contains { $0.kind == k } }
        var tabs = ["all"]
        if decisions > 0 || has("decision") { tabs.append("decision") }
        tabs += ["blocker", "notebook"].filter(has)
        if log.contains(where: { !photos($0).isEmpty }) { tabs.append("photos") }
        return (tabs, ["progress", "idea", "question"].filter(has))
    }

    public static func tabName(_ k: String) -> String {
        switch k {
        case "all": return "Everything"
        case "decision": return "Decisions"
        case "blocker": return "Problems"
        case "photos": return "Photos"
        default: return kindName(k)
        }
    }

    /// "Problem", "Engineering notebook": a kind on its own, in the menu of the box that logs a step
    public static func kindName(_ k: String) -> String { ProjectStages.name(said[k] ?? k) }

    /// The stream for a tab, newest first; a day's entries before its decisions.
    public static func items(_ log: [Projects.LogEntry], _ decisions: [WorkstreamText.Decision], tab: String) -> [Item] {
        var all = log.filter { tab == "all" || $0.kind == tab }.map { Item(id: $0.path, date: $0.date, what: .entry($0)) }
        if tab == "all" || tab == "decision" {
            all += decisions.enumerated().map { i, d in Item(id: "decision \(i) \(d.text)", date: d.date, what: .decision(d)) }
        }
        var out = all.enumerated().sorted { a, b in
            let x = a.element.date ?? "", y = b.element.date ?? ""
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
        for i in out.indices { out[i].opensDay = out[i].date != nil && (i == 0 || out[i - 1].date != out[i].date) }
        return out
    }

    /// "Today", "Yesterday", "Fri 25 Dec"; with its year when it isn't this one
    public static func day(_ iso: String, today: String) -> String {
        let n = Days.between(iso, today)
        if n == 0 || n == 1 { return n == 0 ? "Today" : "Yesterday" }
        return Days.label(iso) + (iso.prefix(4) == today.prefix(4) ? "" : " " + iso.prefix(4))
    }

    public static func words(_ l: Projects.LogEntry, project: String) -> Words {
        let title = l.title.isEmpty ? "Entry" : l.title
        let text = Projects.written(l.text).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        // a step he typed has its first words as its title: said once
        let start = title.hasSuffix("…") ? String(title.dropLast()) : title
        let same = Projects.gist(text).lowercased().hasPrefix(start.lowercased())
        return Words(text: same ? text : title, more: same ? "" : text, quiet: quiet(l.kind.map { said[$0] ?? $0 }, l.by, project))
    }

    /// A decision a Claude wrote ends with its name in brackets: said as an entry's writer is.
    public static func words(_ d: WorkstreamText.Decision, project: String) -> Words {
        if let r = d.text.range(of: #"\s*\([^()]* Claude\)\.?$"#, options: .regularExpression), r.lowerBound > d.text.startIndex {
            let by = d.text[r].trimmingCharacters(in: CharacterSet(charactersIn: " ().\n"))
            return Words(text: String(d.text[..<r.lowerBound]), more: "", quiet: quiet("decided", by, project))
        }
        return Words(text: d.text, more: "", quiet: "decided")
    }

    private static func quiet(_ kind: String?, _ by: String?, _ project: String) -> String {
        var out = [kind ?? ""]
        if let by, !by.isEmpty, by.lowercased() != "you" { out.append(by.lowercased() == "\(project) claude".lowercased() ? "by its Claude" : "by \(by)") }
        return out.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// An entry's photos, as paths in the data folder: only pictures inside its own folder (the laptop's notebook.rs `photos_in`).
    public static func photos(_ l: Projects.LogEntry) -> [String] {
        let folder = (l.path as NSString).deletingLastPathComponent
        guard let re = try? NSRegularExpression(pattern: #"!\[[^\]\n]*\]\(([^)\n]*)\)"#) else { return [] }
        let ns = l.text as NSString
        return re.matches(in: l.text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let link = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let p = link.removingPercentEncoding ?? link
            guard !p.isEmpty, !p.hasPrefix("/"), !p.contains(":"), !p.contains("\\"), !p.components(separatedBy: "/").contains("..") else { return nil }
            return folder + "/" + p
        }
    }

    public static func photos(_ log: [Projects.LogEntry]) -> [Photo] {
        log.flatMap { l in photos(l).map { Photo(path: $0, entry: l) } }
    }

    /// The brief (notes.md) without its own name and without its Decisions, which stand in the log.
    public static func brief(_ notes: String) -> String {
        var skip = false
        return notes.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").filter { l in
            if l.range(of: #"^#{1,2}\s"#, options: .regularExpression) != nil {
                skip = l.trimmingCharacters(in: .whitespaces).range(of: #"^##\s+decisions$"#, options: [.regularExpression, .caseInsensitive]) != nil
            }
            return !skip && l.range(of: #"^#\s"#, options: .regularExpression) == nil
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
