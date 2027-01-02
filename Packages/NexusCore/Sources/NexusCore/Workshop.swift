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
        /// what is still to do about one that isn't there yet
        public var todo: String {
            switch self {
            case .print: return "to print"
            case .buy: return "to buy"
            case .make: return "to make"
            case .kit: return "comes in a kit"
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
        /// the shop it comes from
        public var supplier: String
        public var link: String
        public var note: String
        /// the day its last print failed, when nothing finished after it
        public var failed: String?

        public var printFile: File? { files.first { $0.kind == "print" } }
        public var printFiles: Int { files.filter { $0.kind == "print" }.count }
        /// how many are still to get
        public var left: Double { max(0, qty - ready) }
        /// "2 of 4", or only how many there are of a part that comes inside something else
        public var count: String { how == .kit ? Workshop.figure(qty) : "\(Workshop.figure(ready)) of \(Workshop.figure(qty))" }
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

    /// A part he asked to have made differently: Claude makes it, he sees it before and after and keeps it or not. Nothing of it counts
    /// (its files, its size) until he keeps it.
    public struct Change: Identifiable, Equatable, Sendable {
        public enum State: String, Sendable { case asked, made, kept, dropped }
        public var id: String
        /// the part's id and its name
        public var part: String
        public var name: String
        /// his words, and what Claude says it changed
        public var ask: String
        public var did: String
        public var state: State
        /// the part's shape on each side, files in the data folder
        public var before: String?
        public var after: String?
        /// the new print and CAD files
        public var files: [File]
        public var was: Look
        public var set: Look

        public struct Look: Equatable, Sendable {
            public var size = ""
            public var grams: Double?
            public var material = ""
            public var settings = ""
        }

        /// what is different: its name, how it was, how it is. A size measured on the shapes themselves goes before the lists'
        public func facts(measuredBefore: String? = nil, measuredAfter: String? = nil) -> [Fact] {
            var out: [Fact] = []
            func add(_ k: String, _ a: String, _ b: String) { if !b.isEmpty && a != b { out.append(Fact(name: k, was: a.isEmpty ? "not known" : a, now: b)) } }
            add("Size", measuredBefore ?? was.size, measuredAfter ?? set.size)
            add("Weight", was.grams.map { "\(Workshop.figure($0)) g" } ?? "", set.grams.map { "\(Workshop.figure($0)) g" } ?? "")
            add("Filament", was.material, set.material)
            add("Settings", was.settings, set.settings)
            return out
        }
        public struct Fact: Identifiable, Equatable, Sendable {
            public var name: String
            public var was: String
            public var now: String
            public var id: String { name }
        }

        /// what a Claude chat needs to know to make it (the laptop's words, workshop/Changes.tsx)
        public func brief(build: String) -> String {
            "On my Nexus Workshop build “\(build)”, make the change \(id) to the part “\(name)” (\(part)). What I want: \(ask)\n\nRead the build with Nexus’s workshop tool, get the part’s files as they are now from build_files (change: \(id)), change the part, and check its sizes and that it still fits the parts around it. Then send before.stl, after.stl and the new print file back with build_files, and say what you changed with change_build. Don’t print anything."
        }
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
        public var budget: Double?
        public var steps = 0
        public var stepsDone = 0

        public var share: Double { parts == 0 ? 0 : Double(ready) / Double(parts) }
        /// the parts' prices in one line, for the project's own page; nil while none has a price
        public var costLine: (main: String, more: String)? {
            guard cost > 0 else { return nil }
            let spent = ((cost - left) * 100).rounded() / 100
            let main = "Parts: \(Workshop.money(spent, currency)) so far, " + (left > 0 ? "\(Workshop.money(left, currency)) left to buy" : "nothing left to buy")
            let more = [budget.flatMap { $0 > 0 ? "of a budget of \(Workshop.money($0, currency))" : nil }, unpriced > 0 ? "\(unpriced) without a price" : nil]
            return (main, more.compactMap { $0 }.joined(separator: ", "))
        }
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
        /// changed parts that wait for him to look
        public var made = 0
        /// its 3D model in the data folder, and when that file last changed (0 from an older library)
        public var model: String?
        public var modelAt = 0.0
        /// its parts, for the front's find (empty from an older library: `names(_:)` reads them from the build itself)
        public var names: [PartName] = []

        /// done, or put aside for now: apart from what is being built
        public var resting: Bool { parked || stage == "done" || stage == "paused" }
        /// "Paused" when it waits, nothing otherwise
        public var paused: Bool { parked || stage == "paused" }
    }

    public struct PartName: Equatable, Sendable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    /// what the front's find found: builds by name, and parts in any of them
    public struct Found: Equatable, Sendable {
        public struct Part: Identifiable, Equatable, Sendable {
            public var build: String
            public var buildName: String
            public var part: String
            public var name: String
            public var id: String { build + "/" + part }
        }
        public var builds: [Card] = []
        public var parts: [Part] = []
        /// parts found past the ones listed
        public var more = 0
        public var isEmpty: Bool { builds.isEmpty && parts.isEmpty }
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
        /// newest first
        public var changes: [Change] = []
        /// files no part is named after
        public var loose: [File]
        /// it has a bench for a Dry run, how the last run went, and the rows of the parts list that stand on it
        public var bench = false
        public var dry: DryRun.Run?
        public var onBench: Set<String> = []

        public func part(_ id: String?) -> Part? { id.flatMap { id in parts.first { $0.id == id } } }
        /// the part a piece of the 3D model is
        public func part(node: String) -> Part? { parts.first { $0.nodes.contains(node) } }
        /// a piece of the model as he calls it
        public func name(node: String) -> String { part(node: node)?.name ?? node.replacingOccurrences(of: "_", with: " ") }
        /// the pieces of the model a step shows: its parts', or a name the list doesn't have as it is
        public func nodes(of step: Step) -> Set<String> { Set(step.parts.flatMap { part($0)?.nodes ?? [$0] }) }
        /// what a step waits for: its parts that aren't ready
        public func waits(_ step: Step) -> [Part] { step.done != nil ? [] : step.parts.compactMap { part($0) }.filter { $0.status != .ready } }
        /// the changes still open: asked for, or waiting for him to look
        public var open: [Change] { changes.filter { $0.state == .asked || $0.state == .made } }
        /// a part's newest change that wasn't turned down
        public func change(of part: String) -> Change? { changes.first { $0.part == part && $0.state != .dropped } }
        /// the step to do now
        public var next: Step? { steps.first { $0.done == nil } }
    }

    /// Which parts the list shows.
    public enum Filter: String, CaseIterable, Sendable {
        case all, print, buy
        public var words: String {
            switch self {
            case .all: return "All"
            case .print: return "Print"
            case .buy: return "Buy"
            }
        }
        func takes(_ p: Part) -> Bool {
            switch self {
            case .all: return true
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
                        cover: b["cover"]?.string, coverAt: b["coverAt"]?.number ?? 0, lastLog: b["lastLog"]?.string, sum: sum(b["sum"]), made: Int(b["made"]?.number ?? 0),
                        model: b["model"]?.string, modelAt: b["modelAt"]?.number ?? 0, names: partNames(b["names"]))
        }, projects: (v["projects"]?.array ?? []).compactMap { p in p["id"]?.string.map { Front.Named(id: $0, name: str(p, "name")) } })
    }

    private static func partNames(_ v: JSONValue?) -> [PartName] {
        (v?.array ?? []).compactMap { (pair: JSONValue) -> PartName? in
            guard let two = pair.array, two.count > 1, let id = two[0].string, let name = two[1].string else { return nil }
            return PartName(id: id, name: name)
        }
    }

    /// The front's find: every typed word is in the name, in any order, capitals or not. `names`: the parts of builds whose card has
    /// none. At most `limit` parts are listed.
    public static func find(_ text: String, in builds: [Card], names: [String: [PartName]] = [:], limit: Int = 60) -> Found {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
        var out = Found()
        guard !words.isEmpty else { return out }
        func has(_ s: String) -> Bool {
            let low = s.lowercased()
            return words.allSatisfy { low.contains($0) }
        }
        for b in builds {
            if has(b.name) { out.builds.append(b) }
            let parts = b.names.isEmpty ? names[b.id] ?? [] : b.names
            for p in parts where has(p.name + " " + p.id) {
                if out.parts.count < limit {
                    out.parts.append(Found.Part(build: b.id, buildName: b.name, part: p.id, name: p.name))
                } else {
                    out.more += 1
                }
            }
        }
        return out
    }

    public static func build(_ v: JSONValue) -> Build? {
        guard let id = v["id"]?.string, let folder = v["folder"]?.string else { return nil }
        return Build(id: id, name: str(v, "name"), folder: folder, model: v["model"]?.string, models: files(v["models"]), live: v["about"]?["live"]?.string,
                     sum: sum(v["sum"]), parts: (v["parts"]?.array ?? []).compactMap(part), steps: (v["steps"]?.array ?? []).compactMap(step),
                     changes: (v["changes"]?.array ?? []).compactMap(change), loose: files(v["loose"]), bench: v["bench"]?.bool ?? false,
                     dry: v["dry"].flatMap(DryRun.run), onBench: Set((v["onBench"]?.array ?? []).compactMap(\.string)))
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
                    material: str(v, "material"), settings: str(v, "settings"), size: str(v, "size"), cost: v["cost"]?.number, supplier: str(v, "supplier"), link: str(v, "link"),
                    note: str(v, "note"), failed: failed)
    }
    private static func change(_ v: JSONValue) -> Change? {
        guard let id = v["id"]?.string else { return nil }
        func look(_ x: JSONValue?) -> Change.Look {
            guard let x else { return Change.Look() }
            return Change.Look(size: str(x, "size"), grams: x["grams"]?.number, material: str(x, "material"), settings: str(x, "settings"))
        }
        return Change(id: id, part: str(v, "part"), name: str(v, "name"), ask: str(v, "ask"), did: str(v, "did"), state: Change.State(rawValue: str(v, "state")) ?? .asked,
                      before: v["before"]?.string, after: v["after"]?.string, files: files(v["files"]), was: look(v["was"]), set: look(v["set"]))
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
                   left: v["left"]?.number ?? 0, unpriced: n("unpriced"), currency: v["currency"]?.string ?? "INR", budget: v["budget"]?.number, steps: n("steps"), stepsDone: n("stepsDone"))
    }

    // MARK: the lists

    /// A build's parts as its page lists them: what is still needed first, then what is ready, each under its groups.
    public struct PartLists: Equatable, Sendable {
        /// "3 of 4 ready" beside each group, counted over the whole build whatever is looked for
        public var needed: [Group<Part>]
        public var ready: [Group<Part>]
        public var neededCount: Int { needed.reduce(0) { $0 + $1.rows.count } }
        public var readyCount: Int { ready.reduce(0) { $0 + $1.rows.count } }
        /// Ready starts folded only when it is long and something is still needed
        public var startsFolded: Bool { neededCount > 0 && readyCount > 8 }
        public func has(_ id: String) -> Bool { (needed + ready).contains { $0.rows.contains { $0.id == id } } }
    }

    public static func partLists(_ b: Build, _ f: Filter = .all, find: String = "") -> PartLists {
        let words = find.lowercased().split(whereSeparator: \.isWhitespace)
        let rows = b.parts.filter { p in
            let all = "\(p.name) \(p.id) \(p.group) \(p.material)".lowercased()
            return f.takes(p) && words.allSatisfy { all.contains($0) }
        }
        func under(_ of: [Part], note: Bool) -> [Group<Part>] {
            let groups = grouped(of) { $0.group }
            return groups.map { g in
                let mine = b.parts.filter { $0.group == g.title }
                let have = mine.filter { $0.status == .ready }.count
                // parts of no group need a name only beside others that have one
                let title = !g.title.isEmpty ? g.title : groups.count > 1 ? "Everything else" : ""
                return Group(title: title, note: note ? "\(have) of \(mine.count) ready" : "", rows: g.rows)
            }
        }
        return PartLists(needed: under(rows.filter { $0.status != .ready }, note: true), ready: under(rows.filter { $0.status == .ready }, note: false))
    }

    /// The part on the printer right now.
    public struct Printing: Equatable, Sendable {
        public var part: String
        /// "printing", or "paused"
        public var words: String
        /// when it is done, as HH:MM
        public var until: String?
    }

    /// which part of the build the printer is on, by the job's name; an old report says nothing
    public static func printing(_ b: Build, _ now: Printer.Now?, at: Date) -> Printing? {
        guard let now, now.busy, !Printer.stale(now, at: at) else { return nil }
        let job = bare(now.job)
        guard !job.isEmpty, let p = b.parts.first(where: { bare($0.name) == job || bare($0.id) == job }) else { return nil }
        let paused = now.state == "PAUSE"
        return Printing(part: p.id, words: paused ? "paused" : "printing", until: paused ? nil : now.eta)
    }

    /// a job's name without the plate and the file ending Bambu Studio adds (the laptop's printer/queueorder.ts)
    private static func bare(_ s: String) -> String {
        var t = s.lowercased()
        for (find, by) in [(#"\.(gcode|3mf|stl)"#, ""), (#"[\s_-]*plate[\s_-]*\d+"#, ""), (#"[\s_-]+"#, " ")] {
            t = t.replacingOccurrences(of: find, with: by, options: .regularExpression)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// how a part stands, in a word or two: beside its name on the model
    public static func state(_ p: Part, _ on: Printing?) -> String {
        if let on, on.part == p.id { return on.words }
        return p.status.words.lowercased()
    }

    /// the small line under a part's name: how it stands, of what, from where, what it costs
    public static func line(_ p: Part, _ on: Printing?, currency: String) -> String {
        var out: [String] = []
        if let on, on.part == p.id {
            out.append(on.words)
            if let u = on.until { out.append("done at \(AppsResults.clockAp(u))") }
        } else {
            switch p.status {
            case .queued, .ordered: out.append(p.status.words.lowercased())
            case .ready: out.append(p.how.words.lowercased())
            case .missing: out.append(p.how.todo)
            }
        }
        out += [p.material, p.supplier]
        if let c = p.cost { out.append(money(c * p.qty, currency)) }
        return out.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// How high the picked part may stand at the foot of the lists, at most. nil: too little of the list would be left over it, so it
    /// takes the list's place (an iPhone); beside the model it always stands at the foot.
    public static func foot(column: Double, tabs: Double, under: Bool) -> Double? {
        let most = (column * 0.45).rounded()
        if under && column - tabs - most < 160 { return nil }
        return Swift.max(120, most)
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
