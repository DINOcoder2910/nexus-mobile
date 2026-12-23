import Foundation

/// Background Claude on the iPad and iPhone (Dec 21 2026, the Claude place's On its own; the laptop's backend bgclaude.rs): how the
/// jobs that run without him (on the G14 or the laptop) reach Claude. The settings are the synced `claude/background.json`
/// `{mode: "api" | "plan", cap: 5, g14First: true, jobs: {<job>: "api" | "plan" | "local"}}` (every key optional; the G14 follows what
/// any device picks), what the key spent is `usage/bg-<computer>.json` `{months: {"2026-12": {usd, calls}}}` (one per computer, the
/// cap counts them all), and the cloud's scheduled jobs are `claude/cloud-jobs.json`, which the project's daily run writes.
/// Read and written here as files, so the place works with any built core. The iPad has no Local chip: a picking job's turns are
/// Plan or API here, and "G14 model first" stays one switch.
public enum ClaudeJobs {
    public static let file = "claude/background.json"
    public static let cloudFile = "claude/cloud-jobs.json"
    public static let usageDir = "usage"
    /// the jobs that write (Haiku): the brief, reading mail, WhatsApp, the day brief, the morning plan
    public static let writing = ["sweep", "mail", "whatsapp", "dayBrief", "morning"]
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
        return s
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

    /// one of the cloud's scheduled jobs (the project's daily run, the briefings), as the daily run lists them
    public struct CloudJob: Equatable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let what: String?
        public let when: String
        public let last: String?
        public let ok: Bool?
        public let model: String
        /// switched off on claude.ai (the daily run's `enabled: false`): listed, never coming up
        public let on: Bool
        public init(name: String, what: String?, when: String, last: String?, ok: Bool?, model: String, on: Bool = true) {
            self.name = name
            self.what = what
            self.when = when
            self.last = last
            self.ok = ok
            self.model = model
            self.on = on
        }
    }

    /// cloud-jobs.json: when it was listed (its `updated`, "2026-12-21T02:00:00Z") and the jobs; nil when the daily run hasn't written it
    public static func cloud(_ text: String?) -> (updated: String, jobs: [CloudJob])? {
        guard let text, let v = try? JSONValue.parse(text), v.object != nil else { return nil }
        var out: [CloudJob] = []
        for j in v["jobs"]?.array ?? [] {
            guard let name = j["name"]?.string, !name.isEmpty else { continue }
            out.append(CloudJob(name: name, what: j["what"]?.string, when: j["when"]?.string ?? "", last: j["last"]?.string,
                                ok: j["ok"]?.bool, model: j["model"]?.string ?? "Plan", on: j["enabled"]?.bool != false))
        }
        return (v["updated"]?.string ?? "", out)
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
