import Foundation

/// Dry run: a build's sketch run on pretend parts before he builds it (nexus docs/dry-run.md). The bench is `build/bench.yaml`, read and
/// changed by the shared backend (`benchGet`, `benchDo`, `benchRan`), as the laptop does; the drawing and the sums are the laptop's own, one
/// page in a web view (Resources/Tools/dryrun.html). Here is what the app's own screen makes of both: the backend's answer, what the page
/// says, and the words. What the page and the app tell each other is written at the top of nexus desktop/src/dryrun/embed.tsx.
public enum DryRun {
    // MARK: the bench, as the backend answers it

    public struct Run: Identifiable, Equatable, Sendable {
        public var at: String
        public var verdict: String
        public var title: String
        public var id: String { at }
    }
    public struct Source: Equatable, Sendable {
        public var name: String
        public var text: String
        public init(name: String, text: String) { self.name = name; self.text = text }
        public var json: JSONValue { .object([("name", .string(name)), ("text", .string(text))]) }
    }
    public struct OnBench: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        /// its row in the build's parts list
        public var row: String?
    }
    public struct Bench: Equatable, Sendable {
        public var id: String
        public var name: String
        public var folder: String
        /// the bench as it is in the file, for the page
        public var raw: JSONValue
        public var parts: [OnBench]
        public var start: String?
        /// newest first
        public var runs: [Run]
        public var code: String?
        public var files: [Source]
        public var hash: String
        /// why the sketch can't be read, in the backend's words
        public var problem: String?
        public var sketches: [String]
        /// the sketch was read from the copy the computer leaves beside the bench
        public var copied = false

        public var file: String { folder + "/build/bench.yaml" }
        public var sketch: String? { code.map(DryRun.base) }
        /// the sketch is in one of his repos, which only a computer has
        public var elsewhere: Bool { code?.hasPrefix("~code/") == true }
        public static func == (a: Bench, b: Bench) -> Bool {
            a.raw.text == b.raw.text && a.id == b.id && a.name == b.name && a.folder == b.folder && a.runs == b.runs && a.code == b.code && a.files == b.files
                && a.hash == b.hash && a.problem == b.problem && a.sketches == b.sketches && a.copied == b.copied
        }
    }

    public static func bench(_ v: JSONValue) -> Bench? {
        guard let id = v["id"]?.string, let folder = v["folder"]?.string, let raw = v["bench"] else { return nil }
        let code = v["code"]
        let parts = (raw["parts"]?.array ?? []).compactMap { (p: JSONValue) -> OnBench? in
            p["id"]?.string.map { OnBench(id: $0, name: p["name"]?.string ?? $0, row: p["part"]?.string) }
        }
        return Bench(id: id, name: v["name"]?.string ?? id, folder: folder, raw: raw, parts: parts, start: raw["about"]?["start"]?.string,
                     runs: (v["runs"]?.array ?? []).compactMap(run), code: code?["path"]?.string, files: sources(code?["files"]),
                     hash: code?["hash"]?.string ?? "", problem: code?["problem"]?.string, sketches: (v["sketches"]?.array ?? []).compactMap(\.string))
    }
    public static func run(_ v: JSONValue) -> Run? {
        v["at"]?.string.map { Run(at: $0, verdict: v["verdict"]?.string ?? "", title: v["title"]?.string ?? "") }
    }
    private static func sources(_ v: JSONValue?) -> [Source] {
        (v?.array ?? []).compactMap { f in
            guard let n = f["name"]?.string, let t = f["text"]?.string else { return nil }
            return Source(name: n, text: t)
        }
    }

    /// Where the computer leaves a copy of a sketch that is in a repo, in the build's folder.
    public static let copies = "build/bench-code"
    private static let code: Set<String> = ["ino", "h", "hpp", "c", "cpp"]
    private static let most = 300_000

    /// A bench whose sketch this device hasn't got takes the copy beside it, when there is one: the sketch first, as the backend gives it.
    /// Reads files: not on the main thread.
    public static func withCopy(_ b: Bench, root: URL) -> Bench {
        guard b.files.isEmpty, let first = b.sketch else { return b }
        let dir = root.appendingPathComponent(b.folder).appendingPathComponent(copies)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { n in
            code.contains((n as NSString).pathExtension.lowercased()) && !n.hasPrefix(".")
        }
        guard names.contains(first) else { return b }
        let order = [first] + names.filter { $0 != first }.sorted()
        var out = b
        out.files = order.prefix(60).compactMap { (n: String) -> Source? in
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(n)), d.count <= most else { return nil }
            return Source(name: n, text: String(decoding: d, as: UTF8.self))
        }
        guard out.files.first?.name == first else { return b }
        out.problem = nil
        out.copied = true
        return out
    }

    private static func base(_ p: String) -> String { p.split(separator: "/").last.map(String.init) ?? p }

    /// The bench and its sketch for the page. `edits`: parts can be moved and wires drawn by hand.
    public static func load(_ b: Bench, dark: Bool, keepTrial: Bool = false, edits: Bool = false) -> JSONValue {
        .object([("do", .string("load")), ("bench", b.raw), ("sources", .array(b.files.map(\.json))), ("theme", .string(dark ? "dark" : "light")), ("trial", .bool(keepTrial)), ("edits", .bool(edits))])
    }

    // MARK: what the page says

    public struct Setting: Identifiable, Equatable, Sendable {
        public var key: String
        public var label: String
        public var unit: String
        public var value: JSONValue
        public var min: Double?
        public var max: Double?
        public var choices: [String]
        public var note: String?
        /// he changed it from what the kind of part has
        public var own: Bool
        public var id: String { key }
        public var held: Double? { value.number }
    }
    /// something that can be done to a part while it runs
    public struct Act: Identifiable, Equatable, Sendable {
        public enum How: String, Sendable { case hold, set, once }
        public var key: String
        public var label: String
        public var how: How
        public var unit: String
        public var min: Double?
        public var max: Double?
        public var value: JSONValue?
        public var choices: [String]
        public var id: String { key }
    }
    public struct End: Equatable, Sendable {
        public var wire: String
        public var part: String
        public var name: String
        public var label: String
    }
    public struct Pin: Identifiable, Equatable, Sendable {
        public var id: String
        public var label: String
        public var to: [End]
    }
    public struct Part: Identifiable, Equatable, Sendable {
        public var id: String
        public var kind: String
        public var name: String
        public var row: String?
        /// on the saved bench, not only in what is being tried
        public var mine: Bool
        public var acts: [Act]
        public var pins: [Pin]
        public var settings: [Setting]
    }
    public struct Wire: Identifiable, Equatable, Sendable {
        public var id: String
        public var ends: [End]
        public var off: Bool
        public var mine: Bool
    }
    public enum Picked: Identifiable, Equatable, Sendable {
        case part(Part), wire(Wire)
        public var id: String {
            switch self {
            case .part(let p): return "part " + p.id
            case .wire(let w): return "wire " + w.id
            }
        }
    }

    public struct Trial: Equatable, Sendable {
        /// "fix" or "break"
        public var kind: String
        public var key: String
        public var text: String
        public var ops: JSONValue
        public var fix: Bool { kind == "fix" }
        public init(kind: String, key: String, text: String, ops: JSONValue) { self.kind = kind; self.key = key; self.text = text; self.ops = ops }
        public var json: JSONValue { .object([("kind", .string(kind)), ("key", .string(key)), ("text", .string(text)), ("ops", ops)]) }
        public static func == (a: Trial, b: Trial) -> Bool { a.kind == b.kind && a.key == b.key && a.text == b.text && a.ops.text == b.ops.text }
    }
    public struct Assumed: Identifiable, Equatable, Sendable {
        public var part: String
        public var set: String
        public var label: String
        public var value: JSONValue
        public var unit: String
        public var note: String?
        public var min: Double?
        public var max: Double?
        public var id: String { part + "." + set }
    }
    public struct Finding: Identifiable, Equatable, Sendable {
        public enum Level: String, Sendable { case bad, warn, note }
        public var key: String
        public var level: Level
        public var title: String
        public var why: String
        public var on: [String]
        public var line: Int?
        public var file: String?
        public var fix: Trial?
        public var assumed: [Assumed]
        public var id: String { key }
        /// why, with the fix said after it
        public var words: String {
            guard let f = fix?.text, !f.isEmpty else { return why }
            return why + " " + f + (f.hasSuffix(".") || f.hasSuffix("!") || f.hasSuffix("?") ? "" : ".")
        }
    }
    public struct Happened: Identifiable, Equatable, Sendable {
        public var id: Int
        public var t: Double
        public var text: String
        public var kind: String
        public var line: Int?
        public var file: String?
        public var bad: Bool { kind == "trouble" || kind == "power" }
    }
    /// a line in the picture over time; a value holds until the next
    public struct Track: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var unit: String
        public var t: [Double]
        public var v: [Double]
        public var limit: Double?
        public var limitName: String

        public func value(at when: Double) -> Double? {
            guard !v.isEmpty else { return nil }
            var a = 0, b = t.count
            while a < b { let m = (a + b) / 2; if t[m] <= when + 1e-9 { a = m + 1 } else { b = m } }
            return v[Swift.max(0, a - 1)]
        }
        /// the deepest point of each time it fell under its limit
        public var dips: [(t: Double, v: Double)] {
            guard let limit else { return [] }
            var out: [(t: Double, v: Double)] = []
            var under = false
            for i in v.indices {
                if v[i] < limit {
                    if !under { out.append((t[i], v[i])) } else if let l = out.last, v[i] < l.v { out[out.count - 1] = (t[i], v[i]) }
                    under = true
                } else { under = false }
            }
            return out
        }
        /// what the picture goes from and to: a little room, and the limit in it
        public var range: (low: Double, high: Double) {
            var low = v.min() ?? 0, high = v.max() ?? 1
            if let limit { low = Swift.min(low, limit); high = Swift.max(high, limit) }
            if high - low < 1e-6 { low -= 1; high += 1 }
            let room = (high - low) * 0.06
            return (low - room, high + room)
        }
    }
    public struct Chip: Identifiable, Equatable, Sendable {
        public var name: String
        public var icon: String
        public var trial: Trial
        public var id: String { trial.key }
    }
    public struct Expected: Equatable, Sendable { public var id: String; public var ok: Bool }
    public struct Problem: Equatable, Sendable { public var file: String; public var line: Int; public var text: String }
    public struct Result: Equatable, Sendable {
        public var length: Double
        /// nocode, bad, good or ran
        public var verdict: String
        public var problems: [Problem]
        public var findings: [Finding]
        public var main: String?
        public var happened: [Happened]
        public var tracks: [Track]
        public var expect: [Expected]
        public var notDone: [String]
        public var pressed: Bool
        public var trial: Trial?
        /// the presses made while it played
        public var acts: [JSONValue]
        public var chips: [Chip]

        public static func == (a: Result, b: Result) -> Bool {
            a.length == b.length && a.verdict == b.verdict && a.findings == b.findings && a.happened == b.happened && a.trial == b.trial && a.problems == b.problems
                && a.tracks == b.tracks && a.chips == b.chips && a.acts.count == b.acts.count && a.pressed == b.pressed
        }
        public var first: Finding? { findings.first { $0.key == main } }
        public var rest: [Finding] { findings.filter { $0.key != main } }
        public var bad: Bool { verdict == "bad" || verdict == "nocode" }
        /// what it came to, in one line (the laptop's `titleOf`)
        public var title: String {
            if let f = first { return f.title }
            switch verdict {
            case "nocode": return "The sketch can’t run yet"
            case "good": return "It does what it should"
            case "bad": return "It doesn’t do what it should"
            default: return "It runs, and nothing went wrong"
            }
        }
        /// under the title when there is no finding to explain it
        public var words: String {
            if verdict == "nocode" { return problems.isEmpty ? "Choose the sketch this board runs." : "" }
            if expect.isEmpty { return "Nothing is expected of it yet, so this only says that it runs." }
            if verdict == "bad" { return "\(expect.filter { !$0.ok }.count) of \(expect.count) things you expect \(expect.filter { !$0.ok }.count == 1 ? "doesn’t" : "don’t") happen." }
            return (expect.count == 1 ? "The one thing you expect happens" : "All \(expect.count) things you expect happen") + (trial?.fix == false ? ", even so." : ".")
        }
        /// the line worth showing first: one with a limit, else any
        public var track: Track? { tracks.first { $0.limit != nil && !$0.dips.isEmpty } ?? tracks.first { $0.limit != nil } ?? tracks.first }

        /// What a tried fix did, over the run as it was without it.
        public func tried(was: Result?) -> (title: String, words: String, helped: Bool)? {
            guard let t = trial, t.fix else { return nil }
            let helped = !findings.contains { $0.key == t.key && $0.level != .note }
            let text = t.text.hasSuffix(".") ? t.text : t.text + "."
            guard helped else { return ("That doesn’t mend it", "\(text) It still goes wrong: \(title).", false) }
            if bad { return ("That helps, but something else is wrong", "\(text) \(title).", true) }
            let old = was?.findings.first { $0.key == t.key }.map { " “\($0.title)” no longer happens\(verdict == "good" ? ", and everything does what it should" : "")." } ?? ""
            return ("That mends it", text + old, true)
        }

        /// the run for `benchRan`
        public func note(hash: String) -> JSONValue {
            let f: [JSONValue] = findings.map { .object([("key", .string($0.key)), ("level", .string($0.level.rawValue)), ("title", .string($0.title))]) }
            return .object([("verdict", .string(verdict)), ("title", .string(title)), ("findings", .array(f)), ("code", .string(hash))])
        }
    }
    public struct Broken: Identifiable, Equatable, Sendable {
        public enum Does: String, Sendable { case fails, changes, same }
        public var does: Does
        /// what then happens
        public var then: String
        public var trial: Trial
        public var id: String { trial.key }
    }
    public struct Kind: Identifiable, Equatable, Sendable { public var id: String; public var name: String; public var group: String }
    public struct Example: Identifiable, Equatable, Sendable { public var id: String; public var name: String; public var about: String }

    public enum Said: Sendable {
        case ready([Kind], [Example])
        case result(Result)
        case time(t: Double, playing: Bool, speed: Double, length: Double)
        case picked(Picked?)
        case chose
        case broken(Broken, n: Int, of: Int)
        case brokeAll(of: Int)
        case edit(JSONValue)
        case example(stem: String, sources: [Source], ops: JSONValue)
        case error(String, at: String)
    }

    public static func said(_ text: String) -> Said? {
        guard let v = try? JSONValue.parse(text), let say = v["say"]?.string else { return nil }
        switch say {
        case "ready":
            let k = (v["kinds"]?.array ?? []).compactMap { k in k["key"]?.string.map { Kind(id: $0, name: str(k, "name"), group: str(k, "group")) } }
            return .ready(k, (v["examples"]?.array ?? []).compactMap { e in e["key"]?.string.map { Example(id: $0, name: str(e, "name"), about: str(e, "about")) } })
        case "result": return v["result"].map { .result(result($0, v)) }
        case "time": return .time(t: v["t"]?.number ?? 0, playing: v["playing"]?.bool ?? false, speed: v["speed"]?.number ?? 1, length: v["length"]?.number ?? 0)
        case "picked":
            if let p = v["part"], let id = p["id"]?.string { return .picked(.part(part(p, id))) }
            if let w = v["wire"], let id = w["id"]?.string {
                return .picked(.wire(Wire(id: id, ends: (w["ends"]?.array ?? []).map(end), off: w["off"]?.bool ?? false, mine: w["mine"]?.bool ?? false)))
            }
            return .picked(nil)
        case "chose": return .chose
        case "break":
            guard let b = v["one"], let t = trial(b, kind: "break") else { return nil }
            return .broken(Broken(does: Broken.Does(rawValue: str(b, "result")) ?? .same, then: str(b, "then"), trial: t), n: int(v["n"]) ?? 0, of: int(v["of"]) ?? 0)
        case "breaksDone": return .brokeAll(of: int(v["of"]) ?? 0)
        case "edit": return v["ops"].map { .edit($0) }
        case "example": return v["ops"].map { .example(stem: str(v, "stem"), sources: sources(v["sources"]), ops: $0) }
        case "error": return .error(str(v, "text"), at: str(v, "at"))
        default: return nil
        }
    }

    private static func str(_ v: JSONValue, _ k: String) -> String { v[k]?.string ?? "" }
    private static func int(_ v: JSONValue?) -> Int? { v?.number.map { Int($0) } }
    private static func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }
    private static func trial(_ v: JSONValue, kind: String) -> Trial? {
        guard let ops = v["ops"] else { return nil }
        return Trial(kind: v["kind"]?.string ?? kind, key: str(v, "key"), text: str(v, "text"), ops: ops)
    }
    private static func end(_ e: JSONValue) -> End { End(wire: str(e, "wire"), part: str(e, "part"), name: str(e, "name"), label: str(e, "label")) }
    private static func part(_ p: JSONValue, _ id: String) -> Part {
        let acts = (p["acts"]?.array ?? []).compactMap { (a: JSONValue) -> Act? in
            guard let key = a["key"]?.string, let how = Act.How(rawValue: str(a, "how")) else { return nil }
            return Act(key: key, label: str(a, "label"), how: how, unit: str(a, "unit"), min: a["min"]?.number, max: a["max"]?.number, value: a["value"], choices: strings(a["choices"]))
        }
        let settings = (p["settings"]?.array ?? []).compactMap { (s: JSONValue) -> Setting? in
            guard let key = s["key"]?.string, let now = s["now"] else { return nil }
            return Setting(key: key, label: str(s, "label"), unit: str(s, "unit"), value: now, min: s["min"]?.number, max: s["max"]?.number, choices: strings(s["choices"]),
                           note: s["note"]?.string, own: s["own"]?.bool ?? false)
        }
        let pins = (p["pins"]?.array ?? []).map { q in Pin(id: str(q, "id"), label: str(q, "label"), to: (q["to"]?.array ?? []).map(end)) }
        return Part(id: id, kind: str(p, "kindName"), name: str(p, "name"), row: p["row"]?.string, mine: p["mine"]?.bool ?? false, acts: acts, pins: pins, settings: settings)
    }
    private static func finding(_ f: JSONValue) -> Finding {
        let key = str(f, "key")
        let fix = f["fix"].flatMap { x in x["ops"].map { Trial(kind: "fix", key: key, text: str(x, "text"), ops: $0) } }
        let assumed = (f["assumed"]?.array ?? []).map { a in
            Assumed(part: str(a, "part"), set: str(a, "set"), label: str(a, "label"), value: a["value"] ?? .null, unit: str(a, "unit"), note: a["note"]?.string, min: a["min"]?.number, max: a["max"]?.number)
        }
        return Finding(key: key, level: Finding.Level(rawValue: str(f, "level")) ?? .note, title: str(f, "title"), why: str(f, "why"), on: strings(f["on"]),
                       line: int(f["line"]), file: f["file"]?.string, fix: fix, assumed: assumed)
    }
    private static func result(_ r: JSONValue, _ v: JSONValue) -> Result {
        let happened = (r["happened"]?.array ?? []).enumerated().map { i, h in
            Happened(id: i, t: h["t"]?.number ?? 0, text: str(h, "text"), kind: str(h, "kind"), line: int(h["line"]), file: h["file"]?.string)
        }
        let tracks = (r["tracks"]?.array ?? []).map { (k: JSONValue) -> Track in
            let t = (k["t"]?.array ?? []).compactMap(\.number), y = (k["v"]?.array ?? []).compactMap(\.number), n = min(t.count, y.count)
            return Track(id: str(k, "id"), name: str(k, "name"), unit: str(k, "unit"), t: Array(t.prefix(n)), v: Array(y.prefix(n)), limit: k["limit"]?["v"]?.number, limitName: k["limit"].map { str($0, "name") } ?? "")
        }
        let problems = (r["problems"]?.array ?? []).filter { str($0, "level") == "error" }.map { Problem(file: str($0, "file"), line: int($0["line"]) ?? 1, text: str($0, "text")) }
        let chips = (v["chips"]?.array ?? []).compactMap { c in trial(c, kind: "break").map { Chip(name: str(c, "name"), icon: str(c, "icon"), trial: $0) } }
        let expect = (r["expect"]?.array ?? []).map { Expected(id: str($0, "id"), ok: $0["ok"]?.bool ?? false) }
        return Result(length: r["length"]?.number ?? 0, verdict: str(r, "verdict"), problems: problems, findings: (r["findings"]?.array ?? []).map(finding), main: v["main"]?.string,
                      happened: happened, tracks: tracks, expect: expect, notDone: strings(r["notDone"]), pressed: v["pressed"]?.bool ?? false,
                      trial: v["trial"].flatMap { trial($0, kind: "fix") }, acts: v["acts"]?.array ?? [], chips: chips)
    }

    // MARK: changes to the bench

    public static func op(_ name: String, _ more: [(String, JSONValue)]) -> JSONValue { .object([("op", .string(name))] + more) }
    public static func set(_ part: String, _ key: String, _ value: JSONValue) -> JSONValue { op("set", [("id", .string(part)), ("set", .object([(key, value)]))]) }
    /// What Keep saves: a fix that is tried, and the presses made while it played.
    public static func kept(_ r: Result) -> [JSONValue] {
        (r.trial?.fix == true ? r.trial?.ops.array ?? [] : []) + r.acts.map { op("addEvent", [("event", $0)]) }
    }
    /// An example's changes, its sketch at `path`.
    public static func example(_ ops: JSONValue, path: String) -> [JSONValue] {
        (ops.array ?? []).map { o in
            guard o["op"]?.string == "about", let a = o["about"] else { return o }
            return o.setting("about", a.setting("code", .string(path)))
        }
    }

    // MARK: words

    /// A moment: the time of day when the bench has one, else seconds from the start (the laptop's `timeWord`).
    public static func time(_ t: Double, start: String? = nil, places: Int = 0) -> String {
        func two(_ n: Double) -> String { let i = Int(n); return i < 10 ? "0\(i)" : "\(i)" }
        if let s = start?.split(separator: "T").last, start?.contains("T") == true {
            let p = s.split(separator: ":").compactMap { Double($0.prefix(2)) }
            if p.count >= 2 {
                let all: Double = p[0] * 3600 + p[1] * 60 + (p.count > 2 ? p[2] : 0) + t + 1e-6
                let d = all.truncatingRemainder(dividingBy: 86400)
                return "\(Int(d / 3600)):\(two((d / 60).truncatingRemainder(dividingBy: 60))):\(two(d.truncatingRemainder(dividingBy: 60)))"
            }
        }
        if t < 60 { return places == 0 ? "\(Int(t.rounded())) s" : String(format: "%.\(places)f s", t) }
        if t < 3600 { return "\(Int(t / 60)):\(two(t.truncatingRemainder(dividingBy: 60)))" }
        return "\(Int(t / 3600)):\(two((t / 60).truncatingRemainder(dividingBy: 60))):\(two(t.truncatingRemainder(dividingBy: 60)))"
    }
    /// A number as it is: `2.43`, `12`.
    public static func figure(_ n: Double) -> String {
        let r = (n * 1000).rounded() / 1000
        return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r)
    }
    /// What he typed for a number, a comma for a point too, held between what the part allows.
    public static func number(_ text: String, min: Double?, max: Double?) -> Double? {
        guard let n = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), n.isFinite else { return nil }
        return Swift.min(max ?? .infinity, Swift.max(min ?? -.infinity, n))
    }
    /// A line of the build's page on how the last run went.
    public static func last(_ r: Run?) -> String {
        guard let r else { return "Your code on pretend parts, before you build it" }
        return r.title.isEmpty ? "Ran on \(r.at.prefix(10))" : r.title
    }

    // MARK: its place in the app

    /// The Workshop's screen `<build>/dry` is that build's Dry run (and nexus://workshop/<build>/dry).
    public static func place(_ build: String) -> String { build + "/dry" }
    /// The build whose Dry run `place` is; nil for a build's own page.
    public static func build(_ place: String) -> String? {
        guard place.hasSuffix("/dry"), place.count > 4 else { return nil }
        return String(place.dropLast(4))
    }
}
