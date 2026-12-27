import Foundation

/// A project's test log (nexus desktop/backend/src/trials.rs, docs/data-format.md "Test log"): every try of a thing he builds,
/// counted. The commands `trials`, `trialGet`, `trialAdd`… answer JSON; here it is read into types, with the words around a chart,
/// where a chart's dots and ticks stand, and what the forms send. The counting itself is the backend's (`sums`), never done again here.
public enum TestLog {
    // MARK: what the backend answers

    /// What a try holds in one field: an option's name, or a number.
    public enum Value: Equatable, Hashable, Sendable {
        case text(String), number(Double)

        public init?(_ v: JSONValue?) {
            if let s = v?.string { self = .text(s) } else if let n = v?.number { self = .number(n) } else { return nil }
        }
        public var json: JSONValue {
            switch self {
            case .text(let s): return .string(s)
            case .number(let n): return .number(n)
            }
        }
        /// "Foam", "2.5"
        public var words: String {
            switch self {
            case .text(let s): return s
            case .number(let n): return JSONValue.format(n)
            }
        }
        public var number: Double? { if case .number(let n) = self { return n }; return nil }
    }

    /// A project's test in the list (`trials`), the latest tried first.
    public struct Summary: Equatable, Identifiable, Sendable {
        public var test: String
        public var title: String
        public var count: Int
        public var headline: String?
        public var id: String { test }
    }

    /// What a try records: a setting he changes between tries (`set`) or a result he sees.
    public struct Field: Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var isResult: Bool
        public var isNumber: Bool
        public var options: [String] = []
        /// a result's options that count as worked
        public var good: [String] = []
        public var unit: String = ""
        public var hidden: Bool = false

        public init(id: String, name: String, isResult: Bool, isNumber: Bool, options: [String] = [], good: [String] = [], unit: String = "", hidden: Bool = false) {
            self.id = id; self.name = name; self.isResult = isResult; self.isNumber = isNumber
            self.options = options; self.good = good; self.unit = unit; self.hidden = hidden
        }
    }

    public struct Try: Equatable, Identifiable, Sendable {
        public var id: String
        /// his local time, "2026-12-23T14:05"
        public var at: String
        public var v: [String: Value]
        public var note: String
        /// paths from the data folder's top
        public var photos: [String]
        /// the Claude who wrote it
        public var by: String?
        /// left out of the chart, and why
        public var out: Bool
        public var why: String
    }

    public struct Count: Equatable, Sendable {
        public var label: String
        public var n: Int
        public var share: Double
    }

    /// One place on the chart (or all the tries: `Sums.overall`, with no label).
    public struct Group: Equatable, Sendable {
        public var label: String
        public var x: Value?
        public var n: Int
        public var good: Int
        public var share: Double
        public var counts: [Count]
        public var mean: Double?
        public var few: Bool
    }

    public struct Point: Equatable, Sendable {
        public var x: Value
        public var y: Double
        public var attempt: String
    }

    public enum Kind: String, Sendable { case worked, counts, number }

    public struct Sums: Equatable, Sendable {
        public var of: String
        /// a setting's id, "day", or nil: each try in order
        public var by: String?
        public var kind: Kind
        public var groups: [Group]
        public var overall: Group
        public var headline: String?
        public var out: Int
        public var blank: Int
        public var noBy: Int
        public var points: [Point]
        public var unit: String
        public var xUnit: String
    }

    /// One test, whole (`trialGet`); its tries newest first.
    public struct Detail: Equatable, Sendable {
        public var test: String
        public var path: String
        public var title: String
        public var ask: String
        public var fields: [Field]
        /// the settings of the latest try, which the next one starts with
        public var last: [String: Value]
        public var sums: Sums
        public var tries: [Try]

        public var settings: [Field] { fields.filter { !$0.isResult && !$0.hidden } }
        public var results: [Field] { fields.filter { $0.isResult && !$0.hidden } }
        /// a test with one result that is a choice: a tap on the result is the whole try
        public var oneTap: Field? {
            let r = results
            return r.count == 1 && !r[0].isNumber ? r[0] : nil
        }
        public func field(_ id: String?) -> Field? { fields.first { $0.id == id } }
    }

    public static func summaries(_ v: JSONValue) -> [Summary]? {
        guard let list = v["tests"]?.array else { return nil }
        return list.compactMap { t in
            guard let slug = t["test"]?.string else { return nil }
            return Summary(test: slug, title: t["title"]?.string ?? slug, count: int(t["count"]), headline: t["headline"]?.string)
        }
    }

    public static func detail(_ v: JSONValue) -> Detail? {
        guard let test = v["test"]?.string, let about = v["about"], let s = v["sums"].flatMap(sums) else { return nil }
        return Detail(test: test, path: v["path"]?.string ?? "", title: about["title"]?.string ?? test, ask: about["ask"]?.string ?? "",
                      fields: (about["fields"]?.array ?? []).compactMap(field), last: values(v["last"]), sums: s,
                      tries: (v["tries"]?.array ?? []).compactMap(attempt))
    }

    static func field(_ v: JSONValue) -> Field? {
        guard let id = v["id"]?.string else { return nil }
        return Field(id: id, name: v["name"]?.string ?? id, isResult: v["role"]?.string == "result", isNumber: v["kind"]?.string == "number",
                     options: strings(v["options"]), good: strings(v["good"]), unit: v["unit"]?.string ?? "", hidden: v["hidden"]?.bool ?? false)
    }

    static func attempt(_ v: JSONValue) -> Try? {
        guard let id = v["id"]?.string else { return nil }
        return Try(id: id, at: v["at"]?.string ?? "", v: values(v["v"]), note: v["note"]?.string ?? "", photos: strings(v["photos"]),
                   by: v["by"]?.string, out: v["out"]?.bool ?? false, why: v["why"]?.string ?? "")
    }

    static func sums(_ v: JSONValue) -> Sums? {
        guard let of = v["of"]?.string, let kind = Kind(rawValue: v["kind"]?.string ?? ""), let all = v["overall"] else { return nil }
        let left = v["left"]
        var points: [Point] = []
        for p in v["points"]?.array ?? [] {
            if let x = Value(p["x"]), let y = p["y"]?.number { points.append(Point(x: x, y: y, attempt: p["try"]?.string ?? "")) }
        }
        return Sums(of: of, by: v["by"]?.string, kind: kind, groups: (v["groups"]?.array ?? []).map(group), overall: group(all),
                    headline: v["headline"]?.string, out: int(left?["out"]), blank: int(left?["blank"]), noBy: int(left?["noBy"]),
                    points: points, unit: v["unit"]?.string ?? "", xUnit: v["xUnit"]?.string ?? "")
    }

    static func group(_ v: JSONValue) -> Group {
        let counts: [Count] = (v["counts"]?.array ?? []).map { c in
            Count(label: c["label"]?.string ?? "", n: int(c["n"]), share: c["share"]?.number ?? 0)
        }
        return Group(label: v["label"]?.string ?? "", x: Value(v["x"]), n: int(v["n"]), good: int(v["good"]), share: v["share"]?.number ?? 0,
                     counts: counts, mean: v["mean"]?.number, few: v["few"]?.bool ?? false)
    }

    private static func int(_ v: JSONValue?) -> Int { Int(v?.number ?? 0) }
    private static func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }
    private static func values(_ v: JSONValue?) -> [String: Value] {
        var out: [String: Value] = [:]
        for (k, x) in v?.object ?? [] { if let y = Value(x) { out[k] = y } }
        return out
    }

    // MARK: words

    public static func tries(_ n: Int) -> String { "\(n) \(n == 1 ? "try" : "tries")" }

    /// "6 V", "50%"
    public static func withUnit(_ n: Double, _ unit: String) -> String {
        let t = JSONValue.format(tidy(n))
        if unit.isEmpty { return t }
        return unit == "%" || unit == "°" ? t + unit : "\(t) \(unit)"
    }

    /// What a try holds in `fields`, joined: "Foam · 6 V" (a field it leaves blank says nothing).
    public static func words(_ v: [String: Value], _ fields: [Field]) -> String {
        var out: [String] = []
        for f in fields {
            guard let x = v[f.id] else { continue }
            if let n = x.number { out.append(withUnit(n, f.unit)) } else { out.append(x.words) }
        }
        return out.joined(separator: " · ")
    }

    /// A group's name as the chart writes it: a day in words, else the backend's label.
    public static func name(_ g: Group, by: String?) -> String { by == "day" ? Days.label(g.label) : g.label }

    /// Under the chart: "50 tries counted · 3 left out · 2 with no Pad".
    public static func countWords(_ d: Detail) -> String {
        let s = d.sums
        var out = ["\(tries(s.overall.n)) counted"]
        if s.out > 0 { out.append("\(s.out) left out") }
        if s.blank > 0 { out.append("\(s.blank) with no \(d.field(s.of)?.name ?? "result")") }
        if s.noBy > 0 { out.append("\(s.noBy) with no \(d.field(s.by)?.name ?? "setting")") }
        return out.joined(separator: " · ")
    }

    /// The places that hold too few tries to go by: "Only 3 tries at 6 V, 1 at 9 V"; nil when none do.
    public static func fewWords(_ d: Detail) -> String? {
        let s = d.sums
        if s.by == nil { return s.overall.few ? "Only \(tries(s.overall.n)) so far" : nil }
        let few = s.groups.filter(\.few)
        guard !few.isEmpty else { return nil }
        let at = s.by == "day" ? "on" : (d.field(s.by)?.isNumber ?? false) ? "at" : "with"
        var out: [String] = []
        for g in few.prefix(3) {
            let n = out.isEmpty ? tries(g.n) : String(g.n)
            out.append("\(n) \(at) \(name(g, by: s.by))")
        }
        let more = few.count - out.count
        return "Only " + out.joined(separator: ", ") + (more > 0 ? ", and \(more) more like that" : "")
    }

    /// What the chart shows, for its menu and the picture: "Lifted by Pad".
    public static func chartName(_ d: Detail) -> String {
        let of = d.field(d.sums.of)?.name ?? ""
        guard let by = d.sums.by else { return d.sums.kind == .number ? "\(of), each try" : of }
        return "\(of) by \(by == "day" ? "day" : d.field(by)?.name ?? "")"
    }

    /// The words he sends with (or without) the picture: the title, the sentence, each place's count.
    public static func shareText(_ d: Detail) -> String {
        var lines = [d.title]
        if let h = d.sums.headline { lines.append(h) }
        for g in d.sums.groups {
            let who = name(g, by: d.sums.by)
            switch d.sums.kind {
            case .worked: lines.append("\(who): \(g.good) of \(g.n)")
            case .counts: lines.append("\(who): " + g.counts.filter { $0.n > 0 }.map { "\($0.label) \($0.n)" }.joined(separator: ", "))
            case .number: lines.append("\(who): average \(withUnit(short(g.mean ?? 0), d.sums.unit)) over \(tries(g.n))")
            }
        }
        lines.append(countWords(d))
        return lines.joined(separator: "\n")
    }

    // MARK: numbers

    /// Quiet the last digits a sum leaves (0.30000000000000004).
    static func tidy(_ x: Double) -> Double {
        guard x.isFinite, abs(x) < 1e6 else { return x }
        return (x * 1e9).rounded() / 1e9
    }

    /// Three figures that count: 3.14159 is 3.14, 1234.5 is 1235 (a mean's label).
    public static func short(_ x: Double) -> Double {
        guard x.isFinite, x != 0 else { return x }
        let places = max(0, 2 - Int(floor(log10(abs(x)))))
        let m = pow(10, Double(min(places, 9)))
        return (x * m).rounded() / m
    }

    /// A number as typed: "2,5" and "−3" too; nil when it isn't one.
    public static func number(_ typed: String) -> Double? {
        var t = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2212}", with: "-")
        if !t.contains(".") { t = t.replacingOccurrences(of: ",", with: ".") }
        // Double() also reads "nan", "inf" and "0x10"
        guard !t.isEmpty, t.allSatisfy({ "0123456789.-+eE".contains($0) }), let n = Double(t), n.isFinite else { return nil }
        return n
    }

    /// The decimal keypad has no minus: a button puts one in front, or takes it away.
    public static func flipped(_ typed: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("-") || t.hasPrefix("\u{2212}") ? String(t.dropFirst()) : "-" + t
    }

    /// The numbers a setting has had, low to high, as chips (the `most` latest used).
    public static func used(_ field: String, _ tries: [Try], most: Int = 6) -> [Double] {
        var out: [Double] = []
        for t in tries where out.count < most {
            if let n = t.v[field]?.number, !out.contains(n) { out.append(n) }
        }
        return out.sorted()
    }

    // MARK: the chart

    /// A bar: its name, how far it goes (0 to 1) and what it says ("18 of 20").
    public struct Bar: Equatable, Sendable {
        public var label: String
        public var share: Double
        public var says: String
    }
    /// Bars that belong together, under a name (none: the chart has one set).
    public struct Bars: Equatable, Sendable {
        public var title: String?
        public var bars: [Bar]
    }

    /// `worked`: a bar for each place, the share that worked. `counts`: a bar for each option, a set for each place.
    public static func bars(_ s: Sums) -> [Bars] {
        switch s.kind {
        case .number: return []
        case .worked:
            var out: [Bar] = []
            for g in s.groups { out.append(Bar(label: name(g, by: s.by), share: g.share, says: "\(g.good) of \(g.n)")) }
            if out.isEmpty && s.overall.n > 0 { out.append(Bar(label: "All tries", share: s.overall.share, says: "\(s.overall.good) of \(s.overall.n)")) }
            return out.isEmpty ? [] : [Bars(title: nil, bars: out)]
        case .counts:
            if s.groups.isEmpty { return s.overall.n > 0 ? [Bars(title: nil, bars: countBars(s.overall))] : [] }
            return s.groups.map { Bars(title: "\(name($0, by: s.by)) (\(tries($0.n)))", bars: countBars($0)) }
        }
    }

    private static func countBars(_ g: Group) -> [Bar] {
        g.counts.map { Bar(label: $0.label, share: $0.share, says: "\($0.n) of \(g.n)") }
    }

    public struct Tick: Equatable, Sendable {
        /// 0 (left, bottom) to 1
        public var at: Double
        public var label: String
    }
    public struct Dot: Equatable, Sendable {
        public var x: Double
        public var y: Double
        /// 0, 1, -1, 2…: dots on the same spot stand beside each other
        public var beside: Int
    }
    /// Where a number's chart draws things, each from 0 to 1 (y up).
    public struct Plot: Equatable, Sendable {
        public var dots: [Dot] = []
        /// each place's mean, with its number
        public var means: [Dot] = []
        public var meanLabels: [String] = []
        public var xTicks: [Tick] = []
        public var yTicks: [Tick] = []
    }

    public static func plot(_ s: Sums) -> Plot? {
        guard s.kind == .number, let first = s.points.first else { return nil }
        var lo = first.y, hi = first.y
        for p in s.points { lo = min(lo, p.y); hi = max(hi, p.y) }
        // a scale that would start near zero starts at it
        if lo > 0 && lo < hi * 0.4 { lo = 0 }
        let y = nice(lo, hi)
        var out = Plot()
        for v in y.ticks { out.yTicks.append(Tick(at: along(v, y.lo, y.hi), label: JSONValue.format(v))) }

        let isTrue = s.by == nil || s.groups.contains { $0.x?.number != nil }
        var place: (Value) -> Double? = { _ in nil }
        if isTrue {
            var xs: [Double] = []
            for g in s.groups { if let n = g.x?.number { xs.append(n) } }
            if s.by == nil { xs = s.points.compactMap(\.x.number) }
            let least = xs.min() ?? 0, most = xs.max() ?? 1
            // room at both ends, so the first and last dots aren't cut
            let room = most > least ? (most - least) * 0.08 : max(1, abs(least) * 0.1)
            let from = least - room, to = most + room
            place = { v in v.number.map { along($0, from, to) } }
            for v in xTicks(xs, whole: s.by == nil) { out.xTicks.append(Tick(at: along(v, from, to), label: withUnit(v, s.xUnit))) }
        } else {
            let n = Double(max(1, s.groups.count))
            var at: [Value: Double] = [:]
            for (i, g) in s.groups.enumerated() {
                let mid = (Double(i) + 0.5) / n
                if let x = g.x { at[x] = mid }
                out.xTicks.append(Tick(at: mid, label: name(g, by: s.by)))
            }
            place = { at[$0] }
        }

        var taken: [String: Int] = [:]
        for p in s.points {
            guard let x = place(p.x) else { continue }
            let up = along(p.y, y.lo, y.hi)
            let spot = "\(Int((x * 200).rounded()))|\(Int((up * 28).rounded()))"
            let k = taken[spot, default: 0]
            taken[spot] = k + 1
            out.dots.append(Dot(x: x, y: up, beside: k % 2 == 1 ? (k + 1) / 2 : -(k / 2)))
        }
        for g in s.groups {
            guard let m = g.mean, let v = g.x, let x = place(v) else { continue }
            out.means.append(Dot(x: x, y: along(m, y.lo, y.hi), beside: 0))
            out.meanLabels.append(JSONValue.format(tidy(short(m))))
        }
        return out
    }

    /// The x ticks of a true scale: the places themselves when they are few and stand apart, else round numbers between them.
    static func xTicks(_ xs: [Double], whole: Bool) -> [Double] {
        let all = Array(Set(xs)).sorted()
        guard let a = all.first, let b = all.last, b > a else { return all }
        var apart = true
        for i in 1..<all.count where (all[i] - all[i - 1]) / (b - a) < 0.14 { apart = false }
        if apart && all.count <= 6 { return all }
        return nice(a, b).ticks.filter { $0 >= a && $0 <= b && (!whole || $0 == $0.rounded()) }
    }

    /// A scale from one round number to another around `lo` to `hi`, with about four steps.
    static func nice(_ lo: Double, _ hi: Double) -> (lo: Double, hi: Double, ticks: [Double]) {
        var a = lo, b = hi
        if !(b > a) {
            let room = abs(a) > 0 ? abs(a) * 0.1 : 1
            a -= room; b += room
        }
        let raw = (b - a) / 4
        let ten = pow(10, floor(log10(raw)))
        let r = raw / ten
        let step = (r <= 1 ? 1 : r <= 2 ? 2 : r <= 5 ? 5 : 10) * ten
        let from = (a / step).rounded(.down), to = (b / step).rounded(.up)
        guard to > from, to - from < 50 else { return (a, b, [a, b]) }
        var ticks: [Double] = []
        for i in 0...Int(to - from) { ticks.append(tidy((from + Double(i)) * step)) }
        return (from * step, to * step, ticks)
    }

    static func along(_ v: Double, _ lo: Double, _ hi: Double) -> Double { hi > lo ? (v - lo) / (hi - lo) : 0.5 }

    // MARK: what is sent

    /// At most this many photos at once (trials.rs, as projLog's).
    public static let photosMax = 12

    public static func photoArgs(_ jpegs: [Data]) -> JSONValue {
        var out: [JSONValue] = []
        for (i, d) in jpegs.prefix(photosMax).enumerated() {
            out.append(.object([("name", .string("Photo \(i + 1).jpg")), ("data", .string(d.base64EncodedString()))]))
        }
        return .array(out)
    }

    /// `trialAdd`'s arguments after id and test; nil for a try with nothing on it but its settings.
    public static func addArgs(_ v: [String: Value], fields: [Field], note: String = "", photos: [Data] = []) -> [(String, JSONValue)]? {
        var out: [(String, JSONValue)] = [("v", valuesJson(v, fields))]
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { out.append(("note", .string(n))) }
        if !photos.isEmpty { out.append(("photos", photoArgs(photos))) }
        let seen = fields.contains { $0.isResult && v[$0.id] != nil }
        return seen || out.count > 1 ? out : nil
    }

    private static func valuesJson(_ v: [String: Value], _ fields: [Field]) -> JSONValue {
        var o: [(String, JSONValue)] = []
        for f in fields where !f.hidden { if let x = v[f.id] { o.append((f.id, x.json)) } }
        return .object(o)
    }

    /// a try's time as the file writes it, his local time: 2026-12-23T14:05
    public static func stamp(_ d: Date) -> String { clock.string(from: d) }
    public static func moment(_ at: String) -> Date? { clock.date(from: String(at.prefix(16))) }
    private static var clock: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f
    }

    /// `trialEdit`'s arguments for what changed on a try (after id, test and try); nil when nothing did.
    public static func editArgs(_ was: Try, v: [String: Value], fields: [Field], note: String, dropped: [String] = [], photos: [Data] = [],
                                out: Bool, why: String, at: Date? = nil) -> [(String, JSONValue)]? {
        var args: [(String, JSONValue)] = []
        if let at, let old = moment(was.at), stamp(at) != stamp(old) { args.append(("at", .string(stamp(at)))) }
        var changed: [(String, JSONValue)] = []
        for f in fields where !f.hidden && was.v[f.id] != v[f.id] { changed.append((f.id, v[f.id]?.json ?? .null)) }
        if !changed.isEmpty { args.append(("v", .object(changed))) }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines), w = why.trimmingCharacters(in: .whitespacesAndNewlines)
        if n != was.note { args.append(("note", .string(n))) }
        if !dropped.isEmpty { args.append(("dropPhotos", .array(dropped.map { .string($0) }))) }
        if !photos.isEmpty { args.append(("photos", photoArgs(photos))) }
        if out != was.out || (out && w != was.why) {
            args.append(("out", .bool(out)))
            if out { args.append(("why", .string(w))) }
        }
        return args.isEmpty ? nil : args
    }

    // MARK: the form

    public struct OptionDraft: Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var name: String
        /// its name on the test now (nil: a new one)
        public var was: String?
        public var good: Bool
        public init(_ name: String = "", was: String? = nil, good: Bool = false) { self.name = name; self.was = was; self.good = good }
    }

    public struct FieldDraft: Equatable, Identifiable, Sendable {
        public var id = UUID()
        /// the field's id on the test (nil: a new one)
        public var field: String?
        public var isResult: Bool
        public var name: String
        public var isNumber: Bool
        public var options: [OptionDraft]
        public var unit: String

        public init(field: String? = nil, isResult: Bool, name: String = "", isNumber: Bool = false, options: [OptionDraft] = [OptionDraft(), OptionDraft()], unit: String = "") {
            self.field = field; self.isResult = isResult; self.name = name; self.isNumber = isNumber; self.options = options; self.unit = unit
        }
        public init(_ f: Field) {
            self.init(field: f.id, isResult: f.isResult, name: f.name, isNumber: f.isNumber,
                      options: f.options.map { OptionDraft($0, was: $0, good: f.good.contains($0)) }, unit: f.unit)
        }

        /// the options with a name, trimmed
        var named: [OptionDraft] {
            var out: [OptionDraft] = []
            for o in options {
                var x = o
                x.name = x.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !x.name.isEmpty { out.append(x) }
            }
            return out
        }

        /// the field as the backend takes it, without its id and role
        var sent: [(String, JSONValue)] {
            var o: [(String, JSONValue)] = [("name", .string(name.trimmingCharacters(in: .whitespacesAndNewlines))), ("kind", .string(isNumber ? "number" : "choice"))]
            if isNumber {
                o.append(("unit", .string(unit.trimmingCharacters(in: .whitespacesAndNewlines))))
            } else {
                o.append(("options", .array(named.map { .string($0.name) })))
                if isResult { o.append(("good", .array(named.filter(\.good).map { .string($0.name) }))) }
            }
            return o
        }
    }

    /// The three shapes a test starts from, in plain words (the laptop's TestForm).
    public enum Shape: String, CaseIterable, Sendable {
        case worked = "Did it work?", happened = "What happened?", number = "Measure a number"

        public var field: FieldDraft {
            switch self {
            case .worked: return FieldDraft(isResult: true, name: "Result", options: [OptionDraft("Worked", good: true), OptionDraft("Didn\u{2019}t")])
            case .happened: return FieldDraft(isResult: true, name: "What happened", options: [OptionDraft(), OptionDraft(), OptionDraft()])
            case .number: return FieldDraft(isResult: true, isNumber: true)
            }
        }
    }

    /// What the form still needs before it can be saved; nil when it is ready.
    public static func missing(title: String, fields: [FieldDraft]) -> String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give the test a name first" }
        for f in fields {
            let name = f.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { return f.isResult ? "Say what you write down each time" : "Say what you change between tries, or take it off" }
            if !f.isNumber && f.named.count < 2 { return "\(name) needs at least two choices" }
        }
        return fields.contains(where: \.isResult) ? nil : "Say what you write down each time"
    }

    /// `trialStart`'s arguments: what he changes first, then what he writes down.
    public static func startArgs(project: String, title: String, ask: String, fields: [FieldDraft]) -> [(String, JSONValue)] {
        var out: [(String, JSONValue)] = [("id", .string(project)), ("title", .string(title.trimmingCharacters(in: .whitespacesAndNewlines)))]
        let a = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { out.append(("ask", .string(a))) }
        var list: [JSONValue] = []
        for f in fields.filter({ !$0.isResult }) + fields.filter(\.isResult) { list.append(.object([("role", .string(f.isResult ? "result" : "set"))] + f.sent)) }
        out.append(("fields", .array(list)))
        return out
    }

    /// The `trialSet` calls (after id and test) that turn the test into the form: each one change, renames before what else a field
    /// changed, so tries keep the option they were logged with.
    public static func setCalls(_ d: Detail, title: String, ask: String, fields: [FieldDraft]) -> [[(String, JSONValue)]] {
        var out: [[(String, JSONValue)]] = []
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines), a = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != d.title || a != d.ask { out.append([("title", .string(t)), ("ask", .string(a))]) }
        for f in fields {
            guard let old = d.field(f.field) else {
                out.append([("field", .object([("role", .string(f.isResult ? "result" : "set"))] + f.sent))])
                continue
            }
            // what the field is once its options are renamed: only what still differs is sent
            var then = old
            if !f.isNumber && !old.isNumber {
                for o in f.named {
                    guard let was = o.was, was != o.name else { continue }
                    out.append([("rename", .object([("field", .string(old.id)), ("from", .string(was)), ("to", .string(o.name))]))])
                    then.options = then.options.map { $0 == was ? o.name : $0 }
                    then.good = then.good.map { $0 == was ? o.name : $0 }
                }
                then.good = then.options.filter { then.good.contains($0) }
            }
            if JSONValue.object(FieldDraft(then).sent) == JSONValue.object(f.sent) { continue }
            var sent: [(String, JSONValue)] = [("id", .string(old.id))] + f.sent
            if old.isNumber != f.isNumber { sent += f.isNumber ? [("options", .null), ("good", .null)] : [("unit", .null)] }
            out.append([("field", .object(sent))])
        }
        // last, so a test whose only result is replaced never has none
        for f in d.fields where !f.hidden && !fields.contains(where: { $0.field == f.id }) { out.append([("removeField", .string(f.id))]) }
        return out
    }
}
