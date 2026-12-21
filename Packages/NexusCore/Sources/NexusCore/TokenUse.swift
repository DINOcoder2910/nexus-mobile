import Foundation

/// Token use (nexus docs/data-format.md "Token use"): every token Claude spent for him, in layers read one at a time. The G14's helpers
/// write the overview (usage/tokens/index.json) and a month's jobs (jobs-<YYYY-MM>.json) from every computer's runs files
/// (runs/<device>-cc|nexus-<YYYY-MM>.json, cloud-<YYYY-MM>.json); this device only adds its own API calls to
/// runs/<device>-nexus-<YYYY-MM>.json, in the same row shape as the laptop's tokens.rs and the hub's tokens.js `addCall`.
public enum TokenUse {
    public static let dir = "usage/tokens"

    /// tokens.js `slug`: lower case, runs of anything else to one "-", at most 60.
    public static func slug(_ s: String) -> String {
        var out = ""
        var dash = false
        for ch in s.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { out.append(ch); dash = false }
            else if !dash && !out.isEmpty { out.append("-"); dash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        let cut = String(out.prefix(60))
        return cut.isEmpty ? "untitled" : cut
    }

    /// tokens.js `modelName`: "claude-opus-5-5[1m]" and dated ids to the bare name.
    public static func modelName(_ m: String) -> String {
        var s = m.replacingOccurrences(of: #"\[.*\]$"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)
        return s.isEmpty ? "claude" : s
    }

    /// The local day, YYYY-MM-DD (the laptop's tokens.rs uses its local day too).
    public static func day(_ d: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func runsFile(device: String, month: String) -> String { "\(dir)/runs/\(slug(device))-nexus-\(month).json" }

    /// The job a request is counted under when its caller names none: the Swift file that asked (#fileID), in words.
    static let jobNames: [String: String] = [
        "DayBriefCard": "Day brief", "BoardTutor": "Tutor", "MathsCheck": "Tutor: maths check", "UploadSheet": "Study upload",
        "EconPaper1": "Econ paper 1", "LiveMoments": "Live help in a recording", "Transcriber": "Recording notes", "AppsData": "Applications research",
        "IdeasModel": "Ideas", "SiteCheckSheet": "Applications site check", "ClaudeChatSession": "Claude chat", "SpanishChecker": "Spanish check",
        "SpanishChat": "Spanish tutor", "BackendClaude": "Study and English jobs", "EveningCheckIn": "Evening check-in", "SayItSheet": "Say it",
    ]
    public static func jobName(fileID: String) -> String {
        let base = String((fileID.split(separator: "/").last ?? Substring(fileID)).replacingOccurrences(of: ".swift", with: ""))
        if let n = jobNames[base] { return n }
        // "SomeNewSheet" -> "Some new sheet"
        var words = ""
        for (i, ch) in base.enumerated() {
            if i > 0 && ch.isUppercase { words += " " + ch.lowercased() } else { words.append(ch) }
        }
        return words.isEmpty ? "Claude on the iPad" : words
    }

    /// One call added to this device's runs file (its text, nil for a new file): rows "<day>|<job>|<model>" with calls, in, out, cw, cr, usd.
    /// Returns the new text, or nil when the call used nothing.
    public static func addCall(_ text: String?, device: String, day: String, job: String, model: String, usage: ClaudeUsage, usd: Double) -> String? {
        let (i, o, cw, cr) = (usage.inputTokens, usage.outputTokens, usage.cacheCreationInputTokens, usage.cacheReadInputTokens)
        if i + o + cw + cr == 0 { return nil }
        let model = modelName(model)
        let month = String(day.prefix(7))
        var file = text.flatMap { try? JSONValue.parse($0) } ?? .null
        if file["rows"]?.object == nil {
            file = .object([("src", .string("nexus")), ("device", .string(slug(device))), ("month", .string(month)), ("rows", .object([]))])
        }
        let key = "\(day)|\(job)|\(model)"
        let old = file["rows"]?[key]
        let n = { (k: String) in old?[k]?.number ?? 0 }
        let cost = usd > 0 ? usd : ClaudePrices.cost(model: model, usage: usage)
        let row: JSONValue = .object([
            ("day", .string(day)), ("job", .string(job)), ("model", .string(model)),
            ("calls", .number(n("calls") + 1)), ("in", .number(n("in") + Double(i))), ("out", .number(n("out") + Double(o))),
            ("cw", .number(n("cw") + Double(cw))), ("cr", .number(n("cr") + Double(cr))),
            ("usd", .number(((n("usd") + cost) * 1e4).rounded() / 1e4)), ("sessions", old?["sessions"] ?? .array([])),
        ])
        file = file.setting("rows", (file["rows"] ?? .object([])).setting(key, row))
        return file.pretty + "\n"
    }

    // MARK: reading the layers

    public struct Figure: Equatable, Sendable { public var tokens: Double; public var usd: Double; public var runs: Int }
    public struct Row: Identifiable, Equatable, Sendable {
        public var id: String { key }
        public var key: String
        public var label: String
        public var tokens: Double
        public var usd: Double
        public var runs: Int
        public var area: String = ""
        public var ask: String = ""
        public var months: [String] = []
    }
    public struct Source: Identifiable, Equatable, Sendable {
        public var id: String { src }
        public var src: String, label: String, how: String, can: String
        public var tokens: Double
        public var counted: Bool { can == "counted" }
    }
    public struct Overview: Equatable, Sendable {
        public var asOf: String
        public var totals: [(key: String, label: String, figure: Figure)]
        public var days: [(day: String, usd: Double)]
        public var sources: [Source]
        public var views: [String: [Row]] // areas, jobs, kinds, models, devices
        public var planWeek: Double?
        public static func == (a: Overview, b: Overview) -> Bool { a.asOf == b.asOf && a.sources == b.sources && a.views == b.views }
    }

    static func figure(_ v: JSONValue?) -> Figure { Figure(tokens: v?["tokens"]?.number ?? 0, usd: v?["usd"]?.number ?? 0, runs: Int(v?["runs"]?.number ?? 0)) }

    public static let kindNames: [String: String] = [
        "coding": "Coding", "writing": "Writing", "code-search": "Searching code", "file-search": "Searching files", "reading": "Reading files",
        "research": "Web research", "tests": "Tests and builds", "git": "Git and shipping", "commands": "Other commands", "nexus": "Nexus data",
        "talking": "Talking to you", "memory": "Memory", "browser": "Browser and screenshots", "subagent": "Starting helpers",
        "answering": "Thinking and answering", "planning": "Planning and checklists", "other": "Other tools", "writing research": "Writing research",
        "shipping": "Shipping", "sorting": "Sorting", "study": "Study",
    ]

    /// The live view (usage/tokens/live.json, written by the G14's helpers every 5 minutes: nexus renderer/src/sync/tokenlive.js):
    /// the plan's week in %, burn per hour, when it runs out at that pace, the last 24 hours, and why the meter couldn't be read.
    public struct Live: Equatable, Sendable {
        public var pct: Double?
        public var resets: Date?, weekStart: Date?, readAt: Date?
        public var from: String
        public var lastHour: Double?, last6h: Double?, last24h: Double?, weekPace: Double?
        public var even: Double?, ahead: Double?
        public var runOut: Date?, runOutWeekPace: Date?
        public var hours: [Double]
        public var fiveHour: Double?
        public var models: [String]
        public var whereWent: String
        public var countedToday: Figure?
        public var problem: String?
    }

    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// live.json -> the live view; nil when it isn't there.
    public static func live(_ text: String) -> Live? {
        guard let v = try? JSONValue.parse(text), v["v"] != nil else { return nil }
        let p = v["plan"], pace = v["pace"]
        let models = (p?["models"]?.array ?? []).compactMap { m -> String? in
            guard let n = m["name"]?.string, let x = m["pct"]?.number else { return nil }
            return "\(n) \(String(format: "%.1f", x))%"
        }
        let whereWent = (p?["where"]?.array ?? []).compactMap { r -> String? in
            guard let n = r["name"]?.string, let x = r["share"]?.number else { return nil }
            return "\(n) \(Int(x))%"
        }.joined(separator: ", ")
        let problem = v["problem"]?["reason"]?.string.map { "The \(v["problem"]?["from"]?.string ?? "hub") couldn't read the meter: \($0)" }
        return Live(pct: p?["pct"]?.number, resets: date(p?["resets"]?.string), weekStart: date(p?["weekStart"]?.string), readAt: date(p?["readAt"]?.string),
                    from: p?["from"]?.string ?? "", lastHour: pace?["lastHour"]?.number, last6h: pace?["last6h"]?.number, last24h: pace?["last24h"]?.number,
                    weekPace: pace?["week"]?.number, even: v["even"]?.number, ahead: v["ahead"]?.number,
                    runOut: date(v["runOut"]?.string), runOutWeekPace: date(v["runOutWeekPace"]?.string),
                    hours: (v["hours"]?.array ?? []).map { $0["pct"]?.number ?? 0 }, fiveHour: p?["fiveHour"]?["pct"]?.number,
                    models: models, whereWent: whereWent, countedToday: v["counted"]?["today"].map { figure($0) }, problem: problem)
    }

    /// "1.4%/h"
    public static func rate(_ x: Double?) -> String {
        guard let x else { return "—" }
        return x > 0 && x < 0.05 ? "<0.1%/h" : String(format: "%.1f%%/h", x)
    }

    /// index.json -> the overview; nil when it isn't there or isn't the overview.
    public static func overview(_ text: String) -> Overview? {
        guard let v = try? JSONValue.parse(text), let t = v["totals"] else { return nil }
        let totals = [("today", "Today"), ("week", "7 days"), ("month", "This month"), ("last30", "30 days")].map { (key: $0.0, label: $0.1, figure: figure(t[$0.0])) }
        let days = (v["days"]?.array ?? []).map { (day: $0["day"]?.string ?? "", usd: $0["usd"]?.number ?? 0) }
        let sources = (v["sources"]?.array ?? []).map {
            Source(src: $0["src"]?.string ?? "", label: $0["label"]?.string ?? "", how: $0["how"]?.string ?? "", can: $0["can"]?.string ?? "", tokens: $0["tokens"]?.number ?? 0)
        }
        func rows(_ name: String) -> [Row] {
            (v[name]?.array ?? []).map { r in
                let key = r["key"]?.string ?? ""
                var label = r["job"]?.string ?? r["label"]?.string ?? key
                if name == "kinds" { label = r["label"]?.string ?? kindNames[key] ?? key }
                if name == "models" { label = key.replacingOccurrences(of: "claude-", with: "") }
                if name == "devices" { label = deviceName(key) }
                return Row(key: key, label: label, tokens: r["tokens"]?.number ?? 0, usd: r["usd"]?.number ?? 0, runs: Int(r["runs"]?.number ?? 0),
                           area: r["area"]?.string ?? "", ask: r["ask"]?["title"]?.string ?? "", months: (r["months"]?.array ?? []).compactMap(\.string))
            }
        }
        var views: [String: [Row]] = [:]
        for n in ["areas", "jobs", "kinds", "models", "devices"] { views[n] = rows(n) }
        let plan = v["plan"]?["limits"]
        let week = plan?["seven_day"]?["utilization"]?.number
            ?? plan?.array?.first(where: { $0["id"]?.string == "seven_day" })?["pct"]?.number
        return Overview(asOf: v["asOf"]?.string ?? "", totals: totals, days: days, sources: sources, views: views, planWeek: week)
    }

    public static func deviceName(_ key: String) -> String {
        switch key {
        case "cloud": return "Cloud"
        case "lostconnection", "g14": return "G14"
        case "macbookair-29", "duo": return "Duo (laptop)"
        default: return key
        }
    }

    public struct RunRef: Identifiable, Equatable, Sendable {
        public var id: String, file: String, device: String, day: String, title: String
        public var tokens: Double, usd: Double, turns: Int
    }
    public struct Job: Equatable, Sendable {
        public var key: String, job: String, area: String
        public var asks: [String], branches: [String]
        public var kinds: [Row]
        public var tokens: Double, usd: Double
        public var runs: [RunRef]
    }

    /// One job from jobs-<YYYY-MM>.json.
    public static func job(_ text: String, key: String) -> Job? {
        guard let v = try? JSONValue.parse(text), let j = v["jobs"]?[key] else { return nil }
        let kinds = (j["kinds"]?.object ?? []).map { Row(key: $0.0, label: kindNames[$0.0] ?? $0.0, tokens: $0.1.number ?? 0, usd: 0, runs: 0) }.sorted { $0.tokens > $1.tokens }
        let runs = (j["runs"]?.array ?? []).map { r in
            RunRef(id: r["id"]?.string ?? "", file: r["file"]?.string ?? "", device: r["device"]?.string ?? "", day: r["day"]?.string ?? "", title: r["title"]?.string ?? "",
                   tokens: r["tokens"]?.number ?? 0, usd: r["usd"]?.number ?? 0, turns: Int(r["turns"]?.number ?? 0))
        }
        return Job(key: key, job: j["job"]?.string ?? key, area: j["area"]?.string ?? "",
                   asks: (j["asks"]?.array ?? []).compactMap { $0["title"]?.string }, branches: (j["branches"]?.array ?? []).compactMap(\.string),
                   kinds: kinds, tokens: j["tokens"]?.number ?? 0, usd: j["usd"]?.number ?? 0, runs: runs)
    }

    public struct ModelUse: Identifiable, Equatable, Sendable {
        public var id: String { model }
        public var model: String
        public var input: Double, output: Double, cacheWrite: Double, cacheRead: Double, usd: Double
        public var tokens: Double { input + output + cacheWrite + cacheRead }
    }
    public struct Run: Equatable, Sendable {
        public var title: String, device: String, day: String, turns: Int
        public var models: [ModelUse]
        public var kinds: [Row]
        public var tools: [(name: String, count: Int)]
        public var where_: String
        public var tokens: Double { models.reduce(0) { $0 + $1.tokens } }
        public var usd: Double { models.reduce(0) { $0 + $1.usd } }
        public static func == (a: Run, b: Run) -> Bool { a.title == b.title && a.models == b.models && a.day == b.day }
    }

    static func models(_ v: JSONValue?) -> [ModelUse] {
        (v?.object ?? []).map { m in
            ModelUse(model: m.0, input: m.1["in"]?.number ?? 0, output: m.1["out"]?.number ?? 0, cacheWrite: m.1["cw"]?.number ?? 0,
                     cacheRead: m.1["cr"]?.number ?? 0, usd: m.1["usd"]?.number ?? 0)
        }.sorted { $0.usd > $1.usd }
    }

    /// One run from its runs file: a Claude Code session (runs{}), a day of one Nexus job (rows, id "nexus:<device>:<day>:<job slug>"), or a
    /// cloud session (reports, cumulative: the newest is the whole session).
    public static func run(_ text: String, id: String) -> Run? {
        guard let v = try? JSONValue.parse(text) else { return nil }
        if let r = v["runs"]?[id] {
            let kinds = (r["kinds"]?.object ?? []).map { Row(key: $0.0, label: kindNames[$0.0] ?? $0.0, tokens: $0.1.number ?? 0, usd: 0, runs: 0) }.sorted { $0.tokens > $1.tokens }
            let tools = (r["tools"]?.object ?? []).map { (name: $0.0, count: Int($0.1.number ?? 0)) }.sorted { $0.count > $1.count }
            return Run(title: r["title"]?.string ?? id, device: r["device"]?.string ?? "", day: r["day"]?.string ?? "", turns: Int(r["turns"]?.number ?? 0),
                       models: models(r["models"]), kinds: kinds, tools: tools, where_: r["where"]?.string ?? r["cwd"]?.string ?? "")
        }
        if let reports = v["reports"]?.array {
            let sid = id.hasPrefix("cloud:") ? String(id.dropFirst(6)) : id
            guard let last = reports.filter({ $0["session"]?.string == sid }).max(by: { ($0["at"]?.string ?? "") < ($1["at"]?.string ?? "") }) else { return nil }
            return Run(title: last["title"]?.string ?? sid, device: "cloud", day: String((last["at"]?.string ?? "").prefix(10)), turns: Int(last["turns"]?.number ?? 0),
                       models: models(last["models"]), kinds: [], tools: [], where_: "Cloud session " + sid)
        }
        if let rows = v["rows"]?.object {
            let parts = id.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 4 else { return nil }
            let day = parts[2], job = parts[3...].joined(separator: ":")
            let mine = rows.map { $0.1 }.filter { $0["day"]?.string == day && slug($0["job"]?.string ?? "") == job }
            guard let first = mine.first else { return nil }
            let ms = mine.map { r in
                ModelUse(model: r["model"]?.string ?? "", input: r["in"]?.number ?? 0, output: r["out"]?.number ?? 0, cacheWrite: r["cw"]?.number ?? 0,
                         cacheRead: r["cr"]?.number ?? 0, usd: r["usd"]?.number ?? 0)
            }
            let device = v["device"]?.string ?? ""
            return Run(title: first["job"]?.string ?? job, device: device, day: day, turns: mine.reduce(0) { $0 + Int($1["calls"]?.number ?? 0) },
                       models: ms, kinds: [], tools: [], where_: "Nexus on " + deviceName(device))
        }
        return nil
    }

    public struct Finding: Identifiable, Equatable, Sendable {
        public var id: String, title: String, why: String, suggestion: String, saving: Double
    }
    /// audit.json -> its findings and the total it could save.
    public static func audit(_ text: String) -> (at: String, saving: Double, findings: [Finding])? {
        guard let v = try? JSONValue.parse(text), let fs = v["findings"]?.array else { return nil }
        let f = fs.map { Finding(id: $0["id"]?.string ?? "", title: $0["title"]?.string ?? "", why: $0["why"]?.string ?? "", suggestion: $0["suggestion"]?.string ?? "", saving: $0["saving"]?.number ?? 0) }
        return (v["at"]?.string ?? "", v["saving"]?.number ?? 0, f)
    }

    // MARK: words

    public static func tokens(_ n: Double) -> String {
        n >= 1e9 ? String(format: "%.1fB", n / 1e9) : n >= 1e6 ? String(format: "%.1fM", n / 1e6) : n >= 1e3 ? "\(Int((n / 1e3).rounded()))k" : "\(Int(n.rounded()))"
    }
    public static func usd(_ x: Double) -> String {
        x >= 100 ? "$\(Int(x.rounded()))" : (x > 0 && x < 0.01) ? "<$0.01" : String(format: "$%.2f", x)
    }
}
