import Foundation

/// The Workshop: one page for each physical thing he builds (nexus desktop/backend workshop.rs, docs/data-format.md "Workshop";
/// the laptop's screens are desktop/src/workshop). The shared backend answers `workshop` (every build) and `workshopGet` (one build's
/// page) from the project's `build/` folder; this reads those answers for Sources/Workshop. What a part's status is, which file
/// belongs to it and what is left to pay is all worked out there, once for every device.
public enum Workshop {
    public enum How: String, CaseIterable, Sendable {
        case print, buy, make, kit
        public var words: String {
            switch self {
            case .print: return "Printed"
            case .buy: return "Bought"
            case .make: return "Made"
            case .kit: return "In a kit"
            }
        }
    }

    public enum Status: String, CaseIterable, Sendable {
        case ready, queued, ordered, missing
        public var words: String {
            switch self {
            case .ready: return "Ready"
            case .queued: return "In the print queue"
            case .ordered: return "Ordered"
            case .missing: return "Still needed"
            }
        }
    }

    public struct File: Identifiable, Equatable, Sendable {
        /// in the data folder
        public var path: String
        public var name: String
        /// print, cad or model
        public var kind: String
        public var id: String { path }
    }

    public struct Part: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var group: String
        public var how: How
        public var qty: Double
        public var ready: Double
        public var status: Status
        /// its names in the 3D model
        public var nodes: [String]
        /// newest first
        public var files: [File]
        public var material: String
        public var settings: String
        public var size: String
        public var cost: Double?
        public var link: String
        public var note: String
        /// the day its last print failed, when nothing finished after it
        public var failed: String?

        public var printFile: File? { files.first { $0.kind == "print" } }
        public var printFiles: Int { files.filter { $0.kind == "print" }.count }
        /// how many are still to get
        public var left: Double { max(0, qty - ready) }
        /// "2/4", or only how many there are of a part that comes inside something else
        public var count: String { how == .kit ? Workshop.figure(qty) : "\(Workshop.figure(ready))/\(Workshop.figure(qty))" }
        /// how it is got, and of what
        public var line: String { [how.words, material].filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    public struct Step: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var text: String
        /// part ids
        public var parts: [String]
        public var done: String?
        public var group: String
    }

    public struct Sum: Equatable, Sendable {
        public var parts = 0
        public var ready = 0
        public var queued = 0
        public var ordered = 0
        public var missing = 0
        public var cost = 0.0
        public var left = 0.0
        public var unpriced = 0
        public var currency = "INR"
        public var steps = 0
        public var stepsDone = 0

        public var share: Double { parts == 0 ? 0 : Double(ready) / Double(parts) }
        /// where a build stands, in a line
        public var stand: String {
            if parts == 0 { return "No parts yet" }
            return ready == parts ? "All \(Workshop.plural(parts, "part")) ready" : "\(ready) of \(Workshop.plural(parts, "part")) ready"
        }
    }

    /// a build on the Workshop's front
    public struct Card: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var parked: Bool
        public var stage: String
        public var goal: String
        /// the first step not done
        public var next: String
        /// its picture in the data folder, and when it was taken
        public var cover: String?
        public var coverAt: Double
        public var lastLog: String?
        public var sum: Sum
    }

    public struct Front: Equatable, Sendable {
        public var builds: [Card]
        /// the projects with no page here yet
        public var projects: [Named]
        public struct Named: Identifiable, Equatable, Sendable { public var id: String; public var name: String }

        public var lede: String {
            if builds.isEmpty { return "A page for each thing you build" }
            let now = builds.filter { !$0.parked }
            let left = now.reduce(0) { $0 + $1.sum.missing }
            return "\(Workshop.plural(now.count, "thing")) being built" + (left > 0 ? ", \(Workshop.plural(left, "part")) still needed" : "")
        }
    }

    public struct Build: Equatable, Sendable {
        public var id: String
        public var name: String
        public var folder: String
        /// the 3D model's file in the data folder
        public var model: String?
        public var models: [File]
        /// its claude.ai page
        public var live: String?
        public var sum: Sum
        public var parts: [Part]
        public var steps: [Step]
        /// files no part is named after
        public var loose: [File]

        public func part(_ id: String?) -> Part? { id.flatMap { id in parts.first { $0.id == id } } }
        /// the part a piece of the 3D model is
        public func part(node: String) -> Part? { parts.first { $0.nodes.contains(node) } }
        /// a piece of the model as he calls it
        public func name(node: String) -> String { part(node: node)?.name ?? node.replacingOccurrences(of: "_", with: " ") }
        /// the pieces of the model a step shows: its parts', or a name the list doesn't have as it is
        public func nodes(of step: Step) -> Set<String> { Set(step.parts.flatMap { part($0)?.nodes ?? [$0] }) }
        /// what a step waits for: its parts that aren't ready
        public func waits(_ step: Step) -> [Part] { step.done != nil ? [] : step.parts.compactMap { part($0) }.filter { $0.status != .ready } }
        /// the step to do now
        public var next: Step? { steps.first { $0.done == nil } }
    }

    /// Which parts the list shows.
    public enum Filter: String, CaseIterable, Sendable {
        case all, missing, print, buy
        public var words: String {
            switch self {
            case .all: return "All"
            case .missing: return "Not ready"
            case .print: return "Printed"
            case .buy: return "Bought"
            }
        }
        func takes(_ p: Part) -> Bool {
            switch self {
            case .all: return true
            case .missing: return p.status != .ready
            case .print: return p.how == .print
            case .buy: return p.how == .buy
            }
        }
    }

    public struct Group<Row: Equatable & Sendable>: Identifiable, Equatable, Sendable {
        public var title: String
        public var note: String
        public var rows: [Row]
        public var id: String { title }
    }

    // MARK: reading the backend's answers

    public static func front(_ v: JSONValue) -> Front {
        Front(builds: (v["builds"]?.array ?? []).compactMap { b in
            guard let id = b["id"]?.string else { return nil }
            return Card(id: id, name: str(b, "name"), parked: b["parked"]?.bool ?? false, stage: str(b, "stage"), goal: str(b, "goal"), next: str(b, "next"),
                        cover: b["cover"]?.string, coverAt: b["coverAt"]?.number ?? 0, lastLog: b["lastLog"]?.string, sum: sum(b["sum"]))
        }, projects: (v["projects"]?.array ?? []).compactMap { p in p["id"]?.string.map { Front.Named(id: $0, name: str(p, "name")) } })
    }

    public static func build(_ v: JSONValue) -> Build? {
        guard let id = v["id"]?.string, let folder = v["folder"]?.string else { return nil }
        return Build(id: id, name: str(v, "name"), folder: folder, model: v["model"]?.string, models: files(v["models"]), live: v["about"]?["live"]?.string,
                     sum: sum(v["sum"]), parts: (v["parts"]?.array ?? []).compactMap(part), steps: (v["steps"]?.array ?? []).compactMap(step), loose: files(v["loose"]))
    }

    private static func str(_ v: JSONValue, _ k: String) -> String { v[k]?.string ?? "" }
    private static func files(_ v: JSONValue?) -> [File] {
        (v?.array ?? []).compactMap { f in f["path"]?.string.map { File(path: $0, name: str(f, "name"), kind: str(f, "kind")) } }
    }
    private static func part(_ v: JSONValue) -> Part? {
        guard let id = v["id"]?.string else { return nil }
        // newest first: a failure counts until a print finishes after it
        let last = v["prints"]?.array?.first
        let failed = last?["result"]?.string == "failed" ? last?["end"]?.string.map { String($0.prefix(10)) } : nil
        let name = str(v, "name")
        return Part(id: id, name: name.isEmpty ? id.replacingOccurrences(of: "_", with: " ") : name, group: str(v, "group"),
                    how: How(rawValue: str(v, "how")) ?? .make, qty: v["qty"]?.number ?? 1, ready: v["ready"]?.number ?? 0,
                    status: Status(rawValue: str(v, "status")) ?? .missing, nodes: (v["nodes"]?.array ?? []).compactMap(\.string), files: files(v["files"]),
                    material: str(v, "material"), settings: str(v, "settings"), size: str(v, "size"), cost: v["cost"]?.number, link: str(v, "link"),
                    note: str(v, "note"), failed: failed)
    }
    private static func step(_ v: JSONValue) -> Step? {
        guard let id = v["id"]?.string else { return nil }
        let done = str(v, "done")
        return Step(id: id, title: str(v, "title"), text: str(v, "text"), parts: (v["parts"]?.array ?? []).compactMap(\.string), done: done.isEmpty ? nil : done, group: str(v, "group"))
    }
    private static func sum(_ v: JSONValue?) -> Sum {
        guard let v else { return Sum() }
        func n(_ k: String) -> Int { Int(v[k]?.number ?? 0) }
        return Sum(parts: n("parts"), ready: n("ready"), queued: n("queued"), ordered: n("ordered"), missing: n("missing"), cost: v["cost"]?.number ?? 0,
                   left: v["left"]?.number ?? 0, unpriced: n("unpriced"), currency: v["currency"]?.string ?? "INR", steps: n("steps"), stepsDone: n("stepsDone"))
    }

    // MARK: the lists

    /// the parts under their group's name, in the list's own order ("2 of 5" ready beside each name)
    public static func partGroups(_ b: Build, _ f: Filter, find: String) -> [Group<Part>] {
        let words = find.lowercased().split(whereSeparator: \.isWhitespace)
        let rows = b.parts.filter { p in
            let all = "\(p.name) \(p.id) \(p.group) \(p.material)".lowercased()
            return f.takes(p) && words.allSatisfy { all.contains($0) }
        }
        return grouped(rows) { $0.group.isEmpty ? "Everything else" : $0.group }.map { g in
            Group(title: g.title, note: "\(g.rows.filter { $0.status == .ready }.count) of \(g.rows.count)", rows: g.rows)
        }
    }

    /// what is printed, by filament, the ones still to print first
    public static func printGroups(_ b: Build) -> [Group<Part>] {
        let order: [Status: Int] = [.missing: 0, .queued: 1, .ordered: 1, .ready: 2]
        return grouped(b.parts.filter { $0.how == .print }) { $0.material.isEmpty ? "No filament set" : $0.material }.map { g in
            let left = g.rows.reduce(0) { $0 + $1.left }
            // sorted by hand so parts of one status keep the list's order
            let rows = g.rows.enumerated().sorted { a, b in
                let x = order[a.element.status] ?? 0, y = order[b.element.status] ?? 0
                return x == y ? a.offset < b.offset : x < y
            }.map(\.element)
            return Group(title: g.title, note: left > 0 ? "\(figure(left)) still to print" : "All printed", rows: rows)
        }
    }

    /// the steps in order, under a heading each time it changes ("1 of 3" done beside it)
    public static func stepGroups(_ b: Build) -> [Group<Step>] {
        var out: [Group<Step>] = []
        for s in b.steps {
            if let last = out.last, last.title == s.group { out[out.count - 1].rows.append(s) } else { out.append(Group(title: s.group, note: "", rows: [s])) }
        }
        return out.map { g in Group(title: g.title, note: "\(g.rows.filter { $0.done != nil }.count) of \(g.rows.count)", rows: g.rows) }
    }

    private static func grouped<T: Equatable & Sendable>(_ rows: [T], _ name: (T) -> String) -> [Group<T>] {
        var out: [Group<T>] = []
        for r in rows {
            let n = name(r)
            if let i = out.firstIndex(where: { $0.title == n }) { out[i].rows.append(r) } else { out.append(Group(title: n, note: "", rows: [r])) }
        }
        return out
    }

    /// A file added beside one of the same name becomes its next version ("Arm.3mf", then "Arm_v2.3mf"), so nothing is written over and
    /// the backend takes the newest.
    public static func freeName(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        let low = name.lowercased()
        let ext = low.hasSuffix(".gcode.3mf") ? String(name.suffix(10)) : (name as NSString).pathExtension.isEmpty ? "" : "." + (name as NSString).pathExtension
        var stem = String(name.dropLast(ext.count))
        var n = 2
        if let r = stem.range(of: #"_v\d{1,3}$"#, options: .regularExpression) {
            n = (Int(stem[r].dropFirst(2)) ?? 1) + 1
            stem = String(stem[..<r.lowerBound])
        }
        while taken("\(stem)_v\(n)\(ext)") { n += 1 }
        return "\(stem)_v\(n)\(ext)"
    }

    // MARK: words

    public static func plural(_ n: Int, _ one: String) -> String { "\(n) \(n == 1 ? one : one + "s")" }
    /// 4, 2.5
    public static func figure(_ n: Double) -> String { n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n) }

    /// ₹1,20,000 or $12.50: cents only under a thousand, as on the laptop
    public static func money(_ n: Double, _ currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: currency == "INR" ? "en_IN" : "en_US")
        f.currencyCode = currency
        if currency == "INR" { f.secondaryGroupingSize = 2 } // lakhs, said outright: not every system's en_IN has them
        let cents = n != n.rounded() && n < 1000
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = cents ? 2 : 0
        return f.string(from: NSNumber(value: n)) ?? "\(figure(n)) \(currency)"
    }

    /// what he types as a number: nil for an empty box, false in `ok` when it isn't one
    public static func number(_ text: String) -> (ok: Bool, value: Double?) {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        if t.isEmpty { return (true, nil) }
        guard let n = Double(t), n.isFinite, n >= 0 else { return (false, nil) }
        return (true, n)
    }
}
