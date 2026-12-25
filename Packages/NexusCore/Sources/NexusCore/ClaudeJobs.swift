import Foundation

/// Background Claude on the iPad and iPhone (Dec 21 2026, the Claude place's On its own; the laptop's backend bgclaude.rs): how the
/// jobs that run without him (on the G14 or the laptop) reach Claude. The settings are the synced `claude/background.json`
/// `{mode: "api" | "plan", cap: 5, g14First: true, jobs: {<job>: "api" | "plan" | "local"}}` (every key optional; the G14 follows what
/// any device picks), what the key spent is `usage/bg-<computer>.json` `{months: {"2026-12": {usd, calls}}}` (one per computer, the
/// cap counts them all), and the cloud's scheduled jobs are `claude/cloud-jobs.json`, which the project's daily run writes.
/// Read and written here as files, so the place works with any built core. The iPad has no Local chip: a picking job's turns are
/// Plan or API here, and "G14 model first" stays one switch.
/// Since Dec 22 2026 the same file holds what he set for the jobs on any computer: `prefs` (their switches, the brief's times, the
/// models) and `notes` (his own words, added to a job's prompt); `claude/last/<job>.json` is the prompt a job last sent, and
/// `claude/cloud-edits.json` the changes to the cloud's jobs that wait for the daily run, which alone reaches claude.ai's schedules.
public enum ClaudeJobs {
    public static let file = "claude/background.json"
    public static let cloudFile = "claude/cloud-jobs.json"
    public static let editsFile = "claude/cloud-edits.json"
    public static let lastDir = "claude/last"
    public static let tasksDir = "usage/tokens/tasks"
    /// the job preferences every computer shares (bgclaude.rs SHARED): the ones a device can change
    public static let shared: Set<String> = ["claudeActs", "claudeSweep", "sweepTimes", "sweepModel", "claudeBgModel", "mailSuggest", "mailSort", "waFollowAuto"]
    public static let noteMax = 2000
    public static let promptMax = 40_000
    public static let maxTimes = 6
    public static let usageDir = "usage"
    /// the jobs that write (Haiku): the brief, reading mail, WhatsApp, the day brief, the morning plan, his automations
    public static let writing = ["sweep", "mail", "whatsapp", "dayBrief", "morning", "auto"]
    /// the jobs that pick (the G14's decision model first while g14First is on)
    public static let picking = ["links"]
    public static let defaultCap = 5.0

    public enum Mode: String, CaseIterable, Sendable { case api, plan, local
        public var word: String { self == .api ? "API" : self == .plan ? "Plan" : "Local first" }
    }

    /// background.json with its defaults filled in
    public struct Settings: Equatable, Sendable {
        public var mode: Mode
        public var cap: Double
        public var g14First: Bool
        public var jobs: [String: Mode]
        /// what he set for the jobs on any computer; a key that isn't there was never set, so each computer has its own
        public var prefs: [String: JSONValue] = [:]
        /// his own words for a job, added to its prompt
        public var notes: [String: String] = [:]
        public init(mode: Mode = .api, cap: Double = ClaudeJobs.defaultCap, g14First: Bool = true, jobs: [String: Mode] = [:]) {
            self.mode = mode
            self.cap = cap
            self.g14First = g14First
            self.jobs = jobs
        }
    }

    public static func settings(_ text: String?) -> Settings {
        guard let text, let v = try? JSONValue.parse(text), v.object != nil else { return Settings() }
        var s = Settings()
        s.mode = v["mode"]?.string == "plan" ? .plan : .api
        if let c = v["cap"]?.number, c >= 0 { s.cap = c }
        s.g14First = v["g14First"]?.bool != false
        for (job, m) in v["jobs"]?.object ?? [] {
            if let mode = m.string.flatMap(Mode.init(rawValue:)), allowed(job, mode) { s.jobs[job] = mode }
        }
        for (k, x) in v["prefs"]?.object ?? [] where shared.contains(k) && x != .null { s.prefs[k] = x }
        for (job, n) in v["notes"]?.object ?? [] { if let w = n.string, !w.isEmpty { s.notes[job] = w } }
        return s
    }

    /// whether a job with a shared switch is on (each is on until he turns it off)
    public static func isOn(_ s: Settings, _ key: String) -> Bool { s.prefs[key]?.bool != false }

    /// the brief's times he set, nil when he never changed them
    public static func times(_ s: Settings) -> [String]? {
        let t = (s.prefs["sweepTimes"]?.array ?? []).compactMap(\.string)
        return t.isEmpty ? nil : t
    }

    /// the model a job writes with: the brief can have its own, the others share one
    public static func model(_ s: Settings, _ job: String) -> String {
        if job == "sweep", let m = s.prefs["sweepModel"]?.string, !m.isEmpty { return m }
        if let m = s.prefs["claudeBgModel"]?.string, !m.isEmpty { return m }
        return "haiku"
    }

    public static let models: [(id: String, name: String)] = [("haiku", "Haiku"), ("sonnet", "Sonnet"), ("opus", "Opus")]
    public static func modelName(_ id: String) -> String { models.first { $0.id == id }?.name ?? id }

    static func whole(_ text: String?) -> JSONValue {
        guard let text, let v = try? JSONValue.parse(text), v.object != nil else { return .object([]) }
        return v
    }

    /// background.json with one shared preference set (nil takes it out), or unchanged for a key a device can't change
    public static func setPref(_ text: String?, _ key: String, _ value: JSONValue?) -> String {
        var v = whole(text)
        guard shared.contains(key) else { return v.pretty + "\n" }
        let was = v["prefs"]
        let prefs: JSONValue = was?.object != nil ? was ?? .object([]) : .object([])
        v = v.setting("prefs", prefs.setting(key, value))
        return v.pretty + "\n"
    }

    /// background.json with his words for a job (none: taken out)
    public static func setNote(_ text: String?, _ job: String, _ words: String) -> String {
        var v = whole(text)
        guard writing.contains(job) || picking.contains(job) else { return v.pretty + "\n" }
        let was = v["notes"]
        let notes: JSONValue = was?.object != nil ? was ?? .object([]) : .object([])
        let w = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(noteMax))
        v = v.setting("notes", notes.setting(job, w.isEmpty ? nil : .string(w)))
        return v.pretty + "\n"
    }

    /// the brief's times as they are kept: each once, in order, "07:30"
    public static func cleanTimes(_ t: [String]) -> [String] {
        Array(Set(t.filter { $0.count == 5 && $0.contains(":") }).sorted().prefix(maxTimes))
    }

    /// the prompt a job last sent (`claude/last/<job>.json`)
    public struct LastPrompt: Equatable, Sendable {
        public let at: Double
        public let device: String
        public let model: String
        public let text: String
    }

    public static func lastPrompt(_ text: String?) -> LastPrompt? {
        guard let text, let v = try? JSONValue.parse(text), let p = v["prompt"]?.string else { return nil }
        let system = v["system"]?.string ?? ""
        return LastPrompt(at: v["at"]?.number ?? 0, device: v["device"]?.string ?? "", model: v["model"]?.string ?? "",
                          text: system.isEmpty ? p : system + "\n\n" + p)
    }

    static func allowed(_ job: String, _ m: Mode) -> Bool { m != .local || picking.contains(job) }

    /// what a job asks for: its own pick, else Local for a picking job while G14 first is on, else the switch
    public static func wanted(_ s: Settings, _ job: String) -> Mode {
        if let own = s.jobs[job] { return own }
        return picking.contains(job) && s.g14First ? .local : s.mode
    }

    /// the chip lit on the iPad (Plan or API): a picking job's Local turns to the switch, as its unsure ones go to Claude that way
    public static func shown(_ s: Settings, _ job: String) -> Mode {
        let w = wanted(s, job)
        return w == .local ? s.mode : w
    }

    /// this month's background API spend over every computer's file (name → text)
    public static func spent(_ files: [String: String], month: String) -> Double {
        var total = 0.0
        for (name, text) in files where name.hasPrefix("bg-") {
            total += (try? JSONValue.parse(text))?["months"]?[month]?["usd"]?.number ?? 0
        }
        return total
    }

    /// a few words on where an API job's turns go now that the cap counts (nil when nothing stands in its way)
    public static func why(_ s: Settings, _ job: String, spent: Double) -> String? {
        guard shown(s, job) == .api, spent >= s.cap else { return nil }
        return String(format: "past the $%.0f a month, so your plan until the month turns", s.cap)
    }

    /// background.json after one change, every key it had kept in its place (the laptop writes it whole too)
    /// `job`: one job's own pick, (name, nil) clearing it so it follows the switch again.
    public static func set(_ text: String?, mode: Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, job: (name: String, pick: Mode?)? = nil) -> String {
        var v: JSONValue = (text.flatMap { try? JSONValue.parse($0) }).flatMap { $0.object != nil ? $0 : nil } ?? .object([])
        if let mode, mode != .local { v = v.setting("mode", .string(mode.rawValue)) }
        if let cap { v = v.setting("cap", .number(min(1000, max(0, cap)))) }
        if let g14First { v = v.setting("g14First", .bool(g14First)) }
        if let job, writing.contains(job.name) || picking.contains(job.name) {
            var jobs: JSONValue = v["jobs"].flatMap { $0.object != nil ? $0 : nil } ?? .object([])
            if let p = job.pick, allowed(job.name, p) { jobs = jobs.setting(job.name, .string(p.rawValue)) } else { jobs = jobs.setting(job.name, nil) }
            v = v.setting("jobs", jobs)
        }
        return v.pretty + "\n"
    }

    /// The pick a tap on the iPad's chip makes: the switch's own choice clears the job's pick, so it follows the switch again.
    public static func pick(_ s: Settings, _ job: String, _ m: Mode) -> Mode? {
        let def: Mode = picking.contains(job) && s.g14First ? .local : s.mode
        if m == def { return nil }
        // a picking job on G14 first: tapping the switch's side keeps Local first (the G14 picks, Claude answers the unsure on it)
        if picking.contains(job) && s.g14First && m == s.mode { return nil }
        return m
    }

    /// a change he made to a cloud job, waiting for the daily run
    public struct CloudEdit: Equatable, Sendable {
        public var when: String?
        public var prompt: String?
        public var on: Bool?
    }

    /// one of the cloud's scheduled jobs (the project's daily run, the briefings), as the daily run lists them
    public struct CloudJob: Equatable, Identifiable, Sendable {
        public var id: String { key ?? name }
        /// its id on claude.ai; nil in a listing from before Dec 22 2026, which can only be shown
        public let key: String?
        public let name: String
        public let what: String?
        public let when: String
        public let last: String?
        public let ok: Bool?
        public let model: String
        public let prompt: String?
        /// false when it is switched off on claude.ai: listed, never coming up
        public let enabled: Bool
        public let edit: CloudEdit?
        public init(key: String? = nil, name: String, what: String?, when: String, last: String?, ok: Bool?, model: String, prompt: String? = nil,
                    enabled: Bool = true, edit: CloudEdit? = nil) {
            self.key = key
            self.name = name
            self.what = what
            self.when = when
            self.last = last
            self.ok = ok
            self.model = model
            self.prompt = prompt
            self.enabled = enabled
            self.edit = edit
        }

        /// as he wants it: his waiting change over what is listed
        public var whenNow: String { edit?.when ?? when }
        public var promptNow: String { edit?.prompt ?? prompt ?? "" }
        public var onNow: Bool { edit?.on ?? enabled }
    }

    /// cloud-jobs.json: when it was listed (its `updated`, "2026-12-21T02:00:00Z") and the jobs, each with his change that still waits
    /// (cloud-edits.json); nil when the daily run hasn't written it
    public static func cloud(_ text: String?, edits: String? = nil) -> (updated: String, jobs: [CloudJob])? {
        guard let text, let v = try? JSONValue.parse(text), v.object != nil else { return nil }
        let waiting = whole(edits)["edits"]
        var out: [CloudJob] = []
        for j in v["jobs"]?.array ?? [] {
            guard let name = j["name"]?.string, !name.isEmpty else { continue }
            let key = j["id"]?.string
            var edit: CloudEdit?
            if let key, let e = waiting?[key] { edit = CloudEdit(when: e["when"]?.string, prompt: e["prompt"]?.string, on: e["on"]?.bool) }
            out.append(CloudJob(key: key, name: name, what: j["what"]?.string, when: j["when"]?.string ?? "", last: j["last"]?.string,
                                ok: j["ok"]?.bool, model: j["model"]?.string ?? "Plan", prompt: j["prompt"]?.string,
                                enabled: j["enabled"]?.bool != false, edit: edit))
        }
        return (v["updated"]?.string ?? "", out)
    }

    public enum EditProblem: Error, Equatable, CustomStringConvertible {
        case emptyPrompt, longPrompt
        public var description: String {
            switch self {
            case .emptyPrompt: return "The prompt can’t be empty: switch the job off instead."
            case .longPrompt: return "That prompt is too long to keep here."
            }
        }
    }

    /// cloud-edits.json with a cloud job as he wants it now: only what differs from the listing is kept, with what it was, and a job
    /// wanted just as it is listed has no entry (so dropping a change is asking for the listed values).
    public static func editCloud(_ text: String?, _ job: CloudJob, when: String, prompt: String?, on: Bool, now: Date) throws -> String {
        var v = whole(text)
        var edits: JSONValue = .object([])
        if let e = v["edits"], e.object != nil { edits = e }
        guard let key = job.key else { return v.setting("edits", edits).pretty + "\n" }
        var e: [(String, JSONValue)] = [("name", .string(job.name)), ("at", .number((now.timeIntervalSince1970 * 1000).rounded()))]
        var was: [(String, JSONValue)] = []
        let w = String(when.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        if !w.isEmpty, w != job.when {
            e.append(("when", .string(w)))
            was.append(("when", .string(job.when)))
        }
        if let old = job.prompt, let prompt {
            let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { throw EditProblem.emptyPrompt }
            if p.count > promptMax { throw EditProblem.longPrompt }
            if p != old {
                e.append(("prompt", .string(p)))
                was.append(("prompt", .string(old)))
            }
        }
        if on != job.enabled {
            e.append(("on", .bool(on)))
            was.append(("on", .bool(job.enabled)))
        }
        e.append(("was", .object(was)))
        v = v.setting("edits", edits.setting(key, was.isEmpty ? nil : .object(e)))
        return v.pretty + "\n"
    }

    /// one of Windows' own scheduled tasks on a computer: shown, never changed from here
    public struct WindowsTask: Equatable, Identifiable, Sendable {
        public var id: String { device + name }
        public let name: String
        public let device: String
        /// its last run's start, as the computer wrote it ("2026-12-21T07:30:00Z")
        public let last: String
        public let failed: String?
        public let runs: Int
    }

    /// usage/tokens/tasks/<device>-<YYYY-MM>.json (name → text): each computer's tasks from its newest month
    public static func windowsTasks(_ files: [String: String]) -> [WindowsTask] {
        var seen: Set<String> = []
        var out: [WindowsTask] = []
        for file in files.keys.sorted(by: >) where file.hasSuffix(".json") && !SyncPaths.isConflictCopy(file) {
            let device = String(file.dropLast(5).dropLast(8))
            guard !device.isEmpty, seen.insert(device).inserted, let v = files[file].flatMap({ try? JSONValue.parse($0) }) else { continue }
            var last: [String: (at: String, failed: String?, runs: Int)] = [:]
            for (_, r) in v["runs"]?.object ?? [] {
                guard let task = r["task"]?.string, let at = r["start"]?.string ?? r["end"]?.string else { continue }
                let name = task.hasPrefix("\\") ? String(task.dropFirst()) : task
                var e = last[name] ?? ("", nil, 0)
                e.runs += 1
                if at > e.at {
                    e.at = at
                    e.failed = r["failed"]?.string
                }
                last[name] = e
            }
            let shown = v["device"]?.string ?? device
            for (name, e) in last.sorted(by: { $0.key < $1.key }) { out.append(WindowsTask(name: name, device: shown, last: e.at, failed: e.failed, runs: e.runs)) }
        }
        return out
    }

    /// "This morning's brief" / "Tonight's brief" / "Sunday's evening brief" for a sweep of `day` at `slot` ("07:30"), as the laptop says
    public static func briefName(day: String, slot: String, today: String) -> String {
        let eve = (Int(slot.prefix(2)) ?? 0) >= 15
        if day == today { return eve ? "Tonight’s brief" : "This morning’s brief" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return eve ? "The evening brief" : "The morning brief" }
        f.dateFormat = "EEEE"
        return "\(f.string(from: d))’s \(eve ? "evening" : "morning") brief"
    }

    /// the next sweep time after `minutes` past midnight: ("21:00", false), or the first one tomorrow (("07:30", true)); nil with none
    public static func nextBrief(_ times: [String], minutes: Int) -> (time: String, tomorrow: Bool)? {
        let sorted = times.sorted()
        for t in sorted {
            let h = Int(t.prefix(2)) ?? 0
            let m = Int(t.suffix(2)) ?? 0
            if h * 60 + m > minutes { return (t, false) }
        }
        return sorted.first.map { ($0, true) }
    }
}
