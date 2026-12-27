import Foundation

/// An Internal Assessment's page (nexus docs/data-format.md "IAs"; the laptop's desktop/backend/src/ias.rs): two files in the IA's own
/// folder. `ia.yaml` is his (the question, his drafts, what a teacher said outside the Doc, the comments he ticked off) and is edited
/// line by line; `ia-docs.json` is what the laptop last read of the Google Docs (comments, word counts), only read here. Both apps
/// give the same places, counts and groups: dev/shared/ias/cases.json. Nothing here writes or suggests an IA's words.
public struct IA: Equatable, Sendable {
    public static let file = "ia.yaml"
    public static let docsFile = "ia-docs.json"

    // MARK: which project is an IA

    public enum Kind: String, Sendable {
        case science, maths, economics, other

        /// The words an IA of this kind may have; nil where there is no word limit.
        public var limit: Int? { self == .science ? 3000 : self == .economics ? 800 : nil }
        /// The pages it should fill, where it is counted in pages.
        public var pages: String? { self == .maths ? "12 to 20 pages" : nil }
        /// What it is marked on, and the most each gives; empty where Nexus doesn't know.
        public var criteria: [Criterion] {
            switch self {
            case .science:
                return [Criterion("Research design", 6), Criterion("Data analysis", 6), Criterion("Conclusion", 6), Criterion("Evaluation", 6)]
            case .maths:
                return [Criterion("Presentation", 4), Criterion("Mathematical communication", 4), Criterion("Personal engagement", 3),
                        Criterion("Reflection", 3), Criterion("Use of mathematics", 6)]
            case .economics, .other: return []
            }
        }
    }

    public struct Criterion: Equatable, Sendable {
        public let name: String
        public let marks: Int
        init(_ name: String, _ marks: Int) { self.name = name; self.marks = marks }

        /// Whether a part of the draft is the one this is marked on: "1 Research design" is, and "2 Data" is Data analysis.
        public func covers(_ part: String) -> Bool {
            let a = IA.plainPart(part), b = IA.plainPart(name)
            return a == b || a.count >= 4 && b.hasPrefix(a + " ") || a.hasPrefix(b + " ")
        }
    }

    /// The kind of IA a project's name says it is; nil when it isn't one (an Extended Essay, a Paper binder).
    public static func kind(_ name: String) -> Kind? {
        guard name.range(of: #"\bIA\b|\binternal assessment\b"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        let n = name.lowercased()
        if n.contains("physics") || n.contains("chem") || n.contains("biolog") { return .science }
        if n.contains("math") { return .maths }
        if n.contains("econ") { return .economics }
        return .other
    }

    public static func kind(_ w: Workstream) -> Kind? { w.kind == "project" ? kind(w.name) : nil }

    // MARK: the two files

    public struct Draft: Equatable, Sendable {
        public var url: String
        public var label: String
        public var main: Bool
        public var id: String? { GoogleDocLink.docId(url) }
    }

    public struct Feedback: Equatable, Sendable {
        public var id: String
        public var who: String
        public var from: String
        public var at: String
        public var part: String
        public var quote: String
        public var text: String
        public var link: String
        public var done: String?
        public init(id: String = "", who: String, from: String, at: String, part: String = "", quote: String = "", text: String, link: String = "", done: String? = nil) {
            self.id = id; self.who = who; self.from = from; self.at = at; self.part = part; self.quote = quote; self.text = text
            self.link = link; self.done = done
        }
    }

    public struct Reply: Equatable, Sendable {
        public var who: String
        public var mine: Bool
        public var at: String
        public var text: String
    }

    public struct Comment: Equatable, Sendable {
        public var id: String
        public var who: String
        public var mine: Bool
        public var at: String
        public var text: String
        public var quote: String
        public var part: String
        /// The Doc's tab it is in when that isn't the draft's own (an older draft, notes); it then has no part.
        public var tab: String
        public var placed: Bool
        public var resolved: Bool
        public var replies: [Reply]
    }

    public struct Part: Equatable, Sendable {
        public var name: String
        public var words: Int
    }

    public struct Doc: Equatable, Sendable {
        public var id: String
        public var name: String
        public var modified: String
        public var words: Int
        public var parts: [Part]
        public var sources: [String]
        public var comments: [Comment]
        /// The day it was last edited, here ("2026-12-04"); nil when Google gave none.
        public var editedDay: String? { IA.day(modified) }
    }

    /// A draft written in LaTeX (nexus docs/data-format.md "LaTeX projects and Overleaf"): what `<IA>/latex/` says about itself, read by
    /// the laptop's own code in the shared core. The laptop keeps it the same as Overleaf; from here it is only read.
    public struct Latex: Equatable, Sendable {
        /// The project on Overleaf, when it is connected to one.
        public var overleaf: URL?
        /// The pages of the last PDF made of it; nil when there is none yet.
        public var pages: Int?
        public var parts: [String]
        public var sources: [String]
        public var name: String { overleaf == nil ? "LaTeX draft" : "Overleaf draft" }
    }

    public var kind: Kind
    public var question = ""
    /// The words it may have: his own number, else the kind's.
    public var limit: Int?
    public var drafts: [Draft] = []
    public var feedback: [Feedback] = []
    public var ticks: [String: String] = [:]
    /// When the laptop last read the Docs; nil when it hasn't.
    public var syncedAt: Date?
    public var docs: [Doc] = []
    /// Its LaTeX project, once `latex(_:_:)` has read it.
    public var latex: Latex?
    /// ia.yaml can't be read, so nothing in it may be changed from here.
    public var problem: String?

    public init(kind: Kind, yaml: String?, docs json: String?) {
        self.kind = kind
        limit = kind.limit
        do { read(try YamlValue.document(yaml ?? "")) } catch { problem = "\(error)" }
        if let json, let v = try? JSONValue.parse(json) { readDocs(v) }
    }

    /// The two files as JSON values (the shared cases give ia.yaml so).
    init(kind: Kind, ia: JSONValue, docs: JSONValue?) {
        self.kind = kind
        limit = kind.limit
        read(ia)
        if let docs { readDocs(docs) }
    }

    /// An IA read from the data folder.
    public static func load(_ root: URL, _ w: Workstream) -> IA? {
        guard let k = kind(w) else { return nil }
        return IA(kind: k, yaml: DataFolder.text(root, w.folder + "/" + file), docs: DataFolder.text(root, w.folder + "/" + docsFile))
    }

    /// The core's answer, with the project's id out of latex.yaml (IAsLatex.swift).
    static func latex(_ v: JSONValue?, yaml: String?, pages: Int?) -> Latex? {
        guard let v, v.object != nil else { return nil }
        let id = (try? YamlValue.document(yaml ?? ""))?["overleaf"]?["project"]?.text1 ?? ""
        let real = id.count == 24 && id.allSatisfy { $0.isASCII && $0.isHexDigit }
        return Latex(overleaf: real ? URL(string: "https://www.overleaf.com/project/" + id) : nil, pages: pages.flatMap { $0 > 0 ? $0 : nil },
                     parts: (v["parts"]?.array ?? []).compactMap { $0["name"]?.text1 }, sources: (v["sourcesList"]?.array ?? []).compactMap(\.text1))
    }

    private mutating func read(_ v: JSONValue) {
        func s(_ v: JSONValue, _ k: String) -> String { v[k]?.text1 ?? "" }
        question = s(v, "question").trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = v["limit"]?.num, n > 0, n < 1_000_000 { limit = Int(n) }
        drafts = (v["docs"]?.array ?? []).compactMap { d in
            let url = s(d, "url")
            return url.isEmpty ? nil : Draft(url: url, label: s(d, "label"), main: d["main"]?.bool ?? false)
        }
        feedback = (v["feedback"]?.array ?? []).compactMap { f in
            let id = s(f, "id")
            guard !id.isEmpty else { return nil }
            let done = s(f, "done")
            return Feedback(id: id, who: s(f, "who"), from: s(f, "from"), at: s(f, "at"), part: s(f, "part"), quote: s(f, "quote"),
                            text: s(f, "text"), link: s(f, "link"), done: done.isEmpty || done == "false" ? nil : done)
        }
        for (k, x) in v["ticks"]?.object ?? [] { if let t = x.text1, t != "false" { ticks[k] = t } }
    }

    private mutating func readDocs(_ v: JSONValue) {
        func s(_ v: JSONValue, _ k: String) -> String { v[k]?.text1 ?? "" }
        func n(_ v: JSONValue, _ k: String) -> Int { Int(max(0, min(v[k]?.num ?? 0, 10_000_000))) }
        if let ms = v["syncedAt"]?.num, ms > 0 { syncedAt = Date(timeIntervalSince1970: ms / 1000) }
        docs = (v["docs"]?.array ?? []).map { d in
            let parts = (d["parts"]?.array ?? []).map { Part(name: s($0, "name"), words: n($0, "words")) }
            let comments = (d["comments"]?.array ?? []).map { c in
                let replies = (c["replies"]?.array ?? []).map { r in Reply(who: s(r, "who"), mine: r["mine"]?.bool ?? false, at: s(r, "at"), text: s(r, "text")) }
                return Comment(id: s(c, "id"), who: s(c, "who"), mine: c["mine"]?.bool ?? false, at: s(c, "at"), text: s(c, "text"), quote: s(c, "quote"),
                               part: s(c, "part"), tab: s(c, "tab"), placed: c["placed"]?.bool ?? false, resolved: c["resolved"]?.bool ?? false, replies: replies)
            }
            return Doc(id: s(d, "id"), name: s(d, "name"), modified: s(d, "modified"), words: n(d, "words"), parts: parts,
                       sources: (d["sources"]?.array ?? []).compactMap(\.text1), comments: comments)
        }
    }

    // MARK: the drafts

    /// The draft he is writing: the one marked main, else the first linked, else the first the laptop read.
    public var mainDraft: Draft? { drafts.first(where: \.main) ?? drafts.first }
    public var mainDoc: Doc? {
        guard let m = mainDraft else { return docs.first }
        return doc(m)
    }
    /// The LaTeX draft, when that is the one he is writing: no Google Doc is linked (the laptop's `latexDraft`).
    public var latexDraft: Latex? { drafts.isEmpty ? latex : nil }
    /// The parts of the draft he is writing, in its order.
    public var partNames: [String] { latexDraft?.parts ?? (mainDoc?.parts ?? []).map(\.name) }
    /// The sources that draft cites.
    public var sources: [String] { latexDraft?.sources ?? mainDoc?.sources ?? [] }
    public func doc(_ d: Draft) -> Doc? { docs.first { $0.id == d.id } }
    /// What a Doc is called here: his label for it, else its name in Google.
    public func label(_ d: Doc) -> String {
        if let mine = drafts.first(where: { $0.id == d.id })?.label, !mine.isEmpty { return mine }
        return d.name.isEmpty ? "another draft" : d.name
    }

    // MARK: the feedback

    public enum Place: String, CaseIterable, Sendable {
        case todo, answered, settled, note
        case noteSettled = "note-settled"
    }

    /// One piece of feedback: a Doc's comment, or what he added by hand.
    public struct Item: Identifiable, Equatable, Sendable {
        /// The comment's id in Google, or the feedback's in ia.yaml.
        public var itemId: String
        /// The Doc it is in; nil when he added it.
        public var docId: String?
        public var place: Place
        public var group: String
        public var who: String
        /// How it was said, for one he added ("in person").
        public var from: String
        public var at: String
        public var text: String
        public var quote: String
        public var replies: [Reply]
        /// Settled in Google Docs itself: not his tick, so it can't be unticked here.
        public var resolved: Bool
        public var link: String
        public var id: String { (docId ?? "") + "/" + itemId }
        public var byHand: Bool { docId == nil }
        public var settled: Bool { place == .settled || place == .noteSettled }
        public var day: String? { IA.day(at) }

        /// Where a tap goes: the comment in its Doc, or the link he added with it.
        public var url: URL? {
            guard let docId else { return link.isEmpty ? nil : URL(string: link) }
            var u = URLComponents(string: "https://docs.google.com/document/d/\(docId)/edit")
            u?.queryItems = [URLQueryItem(name: "disco", value: itemId)]
            return u?.url
        }
    }

    public struct Group: Identifiable, Equatable, Sendable {
        public var part: String
        public var items: [Item]
        public var id: String { part }
        public init(part: String, items: [Item]) { self.part = part; self.items = items }
    }

    public static let beforeFirst = "Before the first part"
    public static let whole = "The whole IA"
    public static let changed = "Its words have changed since"

    /// A part's name for matching: no leading number, any case.
    static func plainPart(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^[0-9]+([.][0-9]+)*[.):]?\s+"#, with: "", options: .regularExpression)
            .lowercased().trimmingCharacters(in: .whitespaces)
    }

    static func place(_ c: Comment, ticked: Bool) -> Place {
        let over = c.resolved || ticked
        if c.mine { return over ? .noteSettled : .note }
        if over { return .settled }
        let last = c.replies.last { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return last?.mine == true ? .answered : .todo
    }

    /// Every piece of feedback, in the files' order.
    public var items: [Item] {
        var out: [Item] = []
        let main = mainDoc
        for d in docs {
            for c in d.comments {
                let group: String
                if d.id != main?.id { group = "On " + label(d) }
                else if !c.placed { group = Self.changed }
                else if !c.tab.isEmpty { group = "In the tab " + c.tab }
                else { group = c.part.isEmpty ? Self.beforeFirst : c.part }
                out.append(Item(itemId: c.id, docId: d.id, place: Self.place(c, ticked: ticks[c.id] != nil), group: group, who: c.who, from: "", at: c.at,
                                text: c.text, quote: c.quote, replies: c.replies, resolved: c.resolved, link: ""))
            }
        }
        let parts = partNames
        for f in feedback {
            let typed = f.part.trimmingCharacters(in: .whitespaces)
            let found = parts.first { Self.plainPart($0) == Self.plainPart(typed) }
            let group = typed.isEmpty ? Self.whole : found ?? typed
            out.append(Item(itemId: f.id, docId: nil, place: f.done == nil ? .todo : .settled, group: group, who: f.who, from: f.from, at: f.at, text: f.text,
                            quote: f.quote, replies: [], resolved: false, link: f.link))
        }
        return out
    }

    /// The items in these places by where they sit in the draft, newest first in each.
    public func groups(_ places: Set<Place> = [.todo]) -> [Group] { Self.grouped(items.filter { places.contains($0.place) }, parts: partNames) }

    static func grouped(_ items: [Item], parts: [String]) -> [Group] {
        var order: [String] = [beforeFirst] + parts
        var typed: [String] = [], other: [String] = [], tabs: [String] = []
        for i in items where !order.contains(i.group) && i.group != whole && i.group != changed {
            if i.docId != nil && i.group.hasPrefix("On ") { if !other.contains(i.group) { other.append(i.group) } }
            else if i.docId != nil && i.group.hasPrefix("In the tab ") { if !tabs.contains(i.group) { tabs.append(i.group) } }
            else if !typed.contains(i.group) { typed.append(i.group) }
        }
        order += typed + other + tabs + [whole, changed]
        var seen: Set<String> = []
        var out: [Group] = []
        for g in order where seen.insert(g).inserted {
            let list = items.filter { $0.group == g }.enumerated().sorted { a, b in
                a.element.at == b.element.at ? a.offset < b.offset : a.element.at > b.element.at
            }.map(\.element)
            if !list.isEmpty { out.append(Group(part: g, items: list)) }
        }
        return out
    }

    public struct Counts: Equatable, Sendable {
        public var todo = 0, answered = 0, settled = 0, notes = 0
    }

    public var counts: Counts {
        var c = Counts()
        for i in items {
            switch i.place {
            case .todo: c.todo += 1
            case .answered: c.answered += 1
            case .settled: c.settled += 1
            case .note: c.notes += 1
            case .noteSettled: break
            }
        }
        return c
    }

    /// The people who have said something on this IA, the latest first (Add feedback's quick picks).
    public var people: [String] {
        var out: [String] = []
        for i in items.sorted(by: { $0.at > $1.at }) where i.place != .note && i.place != .noteSettled && !i.who.isEmpty && !out.contains(i.who) { out.append(i.who) }
        return out
    }

    /// How a criterion stands from its own part of the draft: "4 to do", "3 answered", "nothing open"; nil when the draft has no such part.
    public func standing(_ c: Criterion) -> String? {
        guard partNames.contains(where: { c.covers($0) }) else { return nil }
        let own = items.filter { c.covers($0.group) && !($0.docId != nil && $0.group.hasPrefix("In the tab ")) }
        let todo = own.filter { $0.place == .todo }.count, answered = own.filter { $0.place == .answered }.count
        return todo > 0 ? "\(todo) to do" : answered > 0 ? "\(answered) answered" : "nothing open"
    }

    /// The local day of "2026-12-04" or "2026-12-04T09:37:25.123Z".
    static func day(_ at: String) -> String? {
        if Days.isIso(at) { return at }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: at) { return Days.iso(d) }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: at) { return Days.iso(d) }
        let head = String(at.prefix(10))
        return Days.isIso(head) ? head : nil
    }
}

/// The edits of ia.yaml, each of its own lines only: what the file holds beyond them, comments and keys Nexus doesn't know included,
/// stays as it was. Every result is parsed and compared with what was meant before it is returned (else it throws and nothing is
/// written); a list or map written in one line (`{…}`, `[…]`) is written again as a block, that key alone.
public enum IAEdit {
    public enum Failure: Error, CustomStringConvertible, Equatable {
        case missing
        public var description: String { "That feedback isn't in ia.yaml any more, so nothing was changed" }
    }

    public static func question(_ text: String, _ q: String) throws -> String {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        return try DetailEdit.set(text, key: "question", q.isEmpty ? nil : .string(q))
    }

    /// Ticks a Doc's comment off (`day`), or takes the tick away (nil).
    public static func tick(_ text: String, comment id: String, day: String?) throws -> String {
        let before = try YamlValue.document(text)
        let had = before["ticks"]?.object == nil ? JSONValue.object([]) : before["ticks"]!
        let want = had.setting(id, day.map { .string($0) })
        if DetailEdit.same(had, want) { return text }
        return try changed(text, "ticks", want, before) { lines, r in
            var children: [(line: Int, key: String?)] = []
            var pad = 2
            for n in (r.lowerBound + 1)..<r.upperBound where !YamlEdit.isBlank(lines[n]) && !YamlEdit.isComment(lines[n]) {
                let ind = YamlEdit.indent(lines[n])
                if children.isEmpty { pad = ind }
                guard ind == pad else { return false }
                children.append((n, DetailEdit.keyOf(String(lines[n].dropFirst(ind)))))
            }
            let new = day.map { DetailEdit.emit(id, .string($0), indent: pad) } ?? []
            if let at = children.first(where: { $0.key == id })?.line { lines.replaceSubrange(at...at, with: new) }
            else { lines.insert(contentsOf: new, at: (children.last?.line ?? r.lowerBound) + 1) }
            return true
        }
    }

    /// Adds what someone said; its id is made here when it has none. Returns the file and the id.
    public static func add(_ text: String, _ f: IA.Feedback) throws -> (text: String, id: String) {
        let before = try YamlValue.document(text)
        let had = before["feedback"]?.array ?? []
        let taken = Set(had.compactMap { $0["id"]?.text1 })
        let id = f.id.isEmpty ? newId(taken) : f.id
        let all: [(String, String)] = [("id", id), ("who", f.who), ("from", f.from), ("at", f.at), ("part", f.part), ("quote", f.quote), ("text", f.text),
                                       ("link", f.link), ("done", f.done ?? "")]
        let item = JSONValue.object(all.filter { !$0.1.isEmpty }.map { ($0.0, .string($0.1)) })
        let out = try changed(text, "feedback", .array(had + [item]), before) { lines, r in
            let blocks = Self.blocks(lines, r)
            if blocks.isEmpty && !had.isEmpty { return false }
            lines.insert(contentsOf: DetailEdit.item(item, indent: blocks.last?.dashIndent ?? 2), at: blocks.last?.end ?? r.upperBound)
            return true
        }
        return (out, id)
    }

    /// Changes one he added: each field set, or removed (nil or empty); the others and their order stay.
    public static func change(_ text: String, feedback id: String, _ fields: [(String, String?)]) throws -> String {
        try fields.reduce(text) { t, f in try set(t, id, f.0, (f.1 ?? "").isEmpty ? nil : f.1) }
    }

    /// Ticks one he added off (`day`), or takes the tick away (nil).
    public static func done(_ text: String, feedback id: String, day: String?) throws -> String { try change(text, feedback: id, [("done", day)]) }

    public static func remove(_ text: String, feedback id: String) throws -> String {
        let before = try YamlValue.document(text)
        var list = before["feedback"]?.array ?? []
        guard let i = index(list, id) else { throw Failure.missing }
        list.remove(at: i)
        return try changed(text, "feedback", list.isEmpty ? nil : .array(list), before) { lines, r in
            let blocks = Self.blocks(lines, r)
            guard blocks.count == list.count + 1 else { return false }
            lines.removeSubrange(blocks[i].item..<blocks[i].end)
            return true
        }
    }

    // MARK: how

    private static func set(_ text: String, _ id: String, _ key: String, _ value: String?) throws -> String {
        let before = try YamlValue.document(text)
        var list = before["feedback"]?.array ?? []
        guard let i = index(list, id) else { throw Failure.missing }
        let v = value.map { JSONValue.string($0) }
        if list[i][key]?.text1 == value { return text }
        list[i] = list[i].setting(key, v)
        return try changed(text, "feedback", .array(list), before) { lines, r in
            let blocks = Self.blocks(lines, r)
            guard blocks.count == list.count else { return false }
            let b = blocks[i]
            let new = v.map { DetailEdit.emit(key, $0, indent: b.fieldIndent) } ?? []
            guard let k = b.keys.first(where: { $0.name == key }) else { lines.insert(contentsOf: new, at: b.end); return true }
            if k.start == b.item {
                // the key on the dash's own line: only a new value can go there
                guard var first = new.first else { return false }
                first = String(lines[b.item].prefix(b.fieldIndent)) + first.dropFirst(b.fieldIndent)
                lines.replaceSubrange(k.start..<k.end, with: [first] + new.dropFirst())
            } else {
                // a comment under the value stays
                var end = k.end
                while end > k.start + 1, YamlEdit.isComment(lines[end - 1]), YamlEdit.indent(lines[end - 1]) <= b.fieldIndent { end -= 1 }
                lines.replaceSubrange(k.start..<end, with: new)
            }
            return true
        }
    }

    private static func index(_ list: [JSONValue], _ id: String) -> Int? { list.firstIndex { $0["id"]?.text1 == id } }

    private static func newId(_ taken: Set<String>) -> String {
        var id = ""
        repeat { id = "f" + TaskIds.new(taken: []) } while taken.contains(id)
        return id
    }

    /// The items of a block list under the key whose lines are `r`.
    private static func blocks(_ lines: [String], _ r: Range<Int>) -> [YamlEdit.Block] {
        let part = Array(lines[..<r.upperBound])
        var out: [YamlEdit.Block] = []
        for n in (r.lowerBound + 1)..<r.upperBound {
            guard !YamlEdit.isComment(lines[n]), let (d, f) = YamlEdit.dash(lines[n]), out.first == nil || out[0].dashIndent == d else { continue }
            out.append(YamlEdit.block(part, item: n, dashIndent: d, fieldIndent: f))
        }
        return out
    }

    /// `key` made `want`: by `edit` on the key's own lines when that reads back as meant, else the whole key written again.
    private static func changed(_ text: String, _ key: String, _ want: JSONValue?, _ before: JSONValue,
                                _ edit: (inout [String], Range<Int>) -> Bool) throws -> String {
        func empty(_ v: JSONValue?) -> Bool { v == nil || v!.isNull || v!.array?.isEmpty == true || v!.object?.isEmpty == true }
        var (lines, _) = YamlEdit.split(text)
        if let i = lines.firstIndex(where: { DetailEdit.keyOf($0) == key }) {
            var j = i + 1
            while j < lines.count && (DetailEdit.belongs(lines[j]) || YamlEdit.isComment(lines[j])) { j += 1 }
            // comments and blank lines at the end belong to what comes next
            while j > i + 1, YamlEdit.isBlank(lines[j - 1]) || lines[j - 1].hasPrefix("#") { j -= 1 }
            if edit(&lines, i..<j) {
                let out = lines.joined(separator: "\n") + "\n"
                if let after = try? YamlValue.document(out), before.setting(key, nil) == after.setting(key, nil),
                   DetailEdit.same(after[key], want) || empty(after[key]) && empty(want) {
                    // the last one gone: a bare `key:` with nothing under it goes too
                    if empty(want), i + 1 >= lines.count || !DetailEdit.belongs(lines[i + 1]) || YamlEdit.isBlank(lines[i + 1]) {
                        return try DetailEdit.set(out, key: key, nil)
                    }
                    return out
                }
            }
        }
        return try DetailEdit.set(text, key: key, empty(want) ? nil : want)
    }
}
