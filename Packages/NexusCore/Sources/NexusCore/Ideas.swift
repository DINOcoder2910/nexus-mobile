import Foundation
import NexusRust

/// Ideas: the inbox in the data folder's nexus-ideas.yaml (nexus docs/data-format.md "Ideas"), the same file the laptop's Customize ›
/// Ideas shows. The user dumps ideas as they come (dictation is fine); Claude sorts the new ones in batches (a topic, a tidy title, a
/// repeat linked to the idea it repeats) and never changes what was written ("text"). Each idea has who does it: Claude or me.
/// The rules are the laptop's own (its renderer/src/ideas.js, ported in the shared Rust core: nexus core/src/ideas.rs, through
/// core/ffi/src/ideas.rs; both answer dev/shared/ideas), so the file is written in the same style and a sync merge sees only the lines
/// that changed. This file only carries ideas to the core and back. A conflict copy the hub made is folded in by id.
public struct Idea: Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var title: String?
    public var note: String?
    public var topic: String?
    public var kind: String?
    /// a photo captured with it (the Capture sheet, the laptop's quick capture), a data-folder path in Capture/
    public var file: String?
    /// App feedback (the dock's feedback button): the screen it was sent from; with topic "App feedback" and kind nexus.
    public var screen: String?
    public var added: String?
    public var from: String?
    public var organised: String?
    public var sameAs: String?
    public var who: String?
    public var sent: String?
    public var reply: String?
    public var done: String?
    public var edited: String?
    /// Keys of the user's own, kept as written (key, YAML for its value as it stands after the colon).
    public var extra: [Extra] = []

    public struct Extra: Equatable, Sendable {
        public var key: String
        public var yaml: String
        public init(key: String, yaml: String) { self.key = key; self.yaml = yaml }
    }

    public init(id: String, text: String) { self.id = id; self.text = text }
    public var shownTitle: String { (title?.isEmpty == false ? title : nil) ?? text }
    /// What was written, shown under a tidied title when it says more than the title and its note.
    public var originalShown: Bool { ideaOriginalShown(text: text, title: title, note: note) }
    public var isWaiting: Bool { done == nil && organised == nil }
    /// App feedback: sent from the feedback button (a screen), or filed under its topic.
    public var isFeedback: Bool { ideaIsFeedback(screen: screen, topic: topic) }
}

// MARK: to the core and back

extension Idea {
    init(_ r: IdeaRecord) {
        self.init(id: r.id, text: r.text)
        title = r.title; note = r.note; topic = r.topic; kind = r.kind; file = r.file; screen = r.screen; added = r.added; from = r.from
        organised = r.organised; sameAs = r.sameAs; who = r.who; sent = r.sent; reply = r.reply; done = r.done; edited = r.edited
        if !r.extra.isEmpty { extra = r.extra.map { Extra(key: $0.key, yaml: $0.yaml) } }
    }
    var record: IdeaRecord {
        IdeaRecord(id: id, text: text, title: title, note: note, topic: topic, kind: kind, screen: screen, file: file, added: added, from: from,
                   organised: organised, sameAs: sameAs, who: who, sent: sent, reply: reply, done: done, edited: edited,
                   extra: extra.map { IdeaExtra(key: $0.key, yaml: $0.yaml) })
    }
    /// the keys that decide where it shows
    var head: IdeaHead {
        IdeaHead(id: id, topic: topic, screen: screen, added: added, organised: organised, sameAs: sameAs, who: who, done: done, edited: edited)
    }
}

public enum Ideas {
    private static let words = ideasWords()
    public static let file = words.file
    public static let todoFile = words.todoFile
    public static let kinds = words.kinds
    /// App feedback's topic
    public static let feedbackTopic = words.feedbackTopic
    public static let kindLabel = Dictionary(uniqueKeysWithValues: zip(words.kinds, words.kindLabels))
    public static let batchMax = Int(words.batchMax)
    public static let batchAt = Int(words.batchAt)

    /// The id of an idea written without one: from its words, the same on every device.
    public static func wordsId(_ s: String, prefix: String = "w") -> String { ideaWordsId(text: s, prefix: prefix) }

    // MARK: reading and writing

    public struct Parsed: Equatable, Sendable {
        public var items: [Idea]
        public var error: String?
        /// The ideas came from the To-do list (there is no nexus-ideas.yaml yet).
        public var fromTodo = false
    }

    /// The file's text (nil: no file yet; then the To-do list's items, its starter when it has no file either).
    public static func parse(_ text: String?, todo: String? = nil) -> Parsed {
        let r = ideasParse(text: text, todo: todo)
        let error = r.error.map { e in r.line == nil ? e : "does not parse (" + (e.hasSuffix(":") ? String(e.dropLast()) : e) + ")" }
        return Parsed(items: r.items.map(Idea.init), error: error, fromTodo: r.fromTodo)
    }
    public static func serialize(_ items: [Idea]) -> String { ideasSerialize(items: items.map(\.record)) }
    /// A string as the laptop's yaml package writes it (YAML 1.2 core schema).
    public static func scalar(_ s: String) -> String { ideaScalar(text: s) }

    // MARK: the edits (each returns the new list; the same list when nothing changes)

    public static func stamp(_ d: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }
    static func change(_ items: [Idea], _ id: String, now: String?, _ fn: (inout Idea) -> Bool) -> [Idea] {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return items }
        var y = items[i]
        guard fn(&y) else { return items }
        if let now { y.edited = now }
        var out = items; out[i] = y; return out
    }
    private static func edit(_ items: [Idea], _ id: String, _ edit: IdeaEdit, now: String?) -> [Idea] {
        guard let i = items.firstIndex(where: { $0.id == id }), let y = ideaEdit(idea: items[i].record, edit: edit, now: now) else { return items }
        var out = items; out[i] = Idea(y); return out
    }
    /// `screen`: app feedback (the dock's feedback button): filed under "App feedback", kind nexus, with the screen it was sent from.
    public static func add(_ items: [Idea], _ text: String, today: String?, now: String?, from: String?, file: String? = nil, screen: String? = nil) -> [Idea] {
        let with = IdeaNew(today: today, now: now, from: from, file: file, screen: screen)
        guard let x = ideaNew(taken: items.map(\.id), text: text, with: with) else { return items }
        return items + [Idea(x)]
    }
    public static func rename(_ items: [Idea], _ id: String, _ title: String, now: String?) -> [Idea] { edit(items, id, .rename(title: title), now: now) }
    /// who does it: claude, me, unclear (owner unclear), or nil (undecided); the same one again is undecided.
    public static func setWho(_ items: [Idea], _ id: String, _ who: String?, now: String?) -> [Idea] { edit(items, id, .who(who: who), now: now) }
    public static func markSent(_ items: [Idea], _ id: String, today: String, reply: String?, now: String?) -> [Idea] {
        edit(items, id, .sent(today: today, reply: reply), now: now)
    }
    public static func tick(_ items: [Idea], _ id: String, today: String, now: String?) -> [Idea] { edit(items, id, .tick(today: today), now: now) }
    public static func unmerge(_ items: [Idea], _ id: String, now: String?) -> [Idea] { edit(items, id, .unmerge, now: now) }
    public static func remove(_ items: [Idea], _ id: String) -> [Idea] { items.filter { $0.id != id } }

    // MARK: Capture (shared cases dev/shared/capture-kind and capture-project)

    public struct CaptureKind: Equatable, Sendable { public var kind: String; public var text: String; public var said: Bool }
    /// A line as a task or an idea: a typed "idea:" or "task:" says which and is taken off; else a line with a date, time, plan or
    /// estimate (hasFacts) is a task, one that reads like a thought an idea, anything else a task.
    public static func captureKind(_ text: String, hasFacts: Bool) -> CaptureKind {
        let k = NexusRust.captureKind(text: text, hasFacts: hasFacts)
        return CaptureKind(kind: k.idea ? "idea" : "task", text: k.text, said: k.said)
    }

    public struct CaptureProject: Equatable, Sendable {
        public var project: String?
        public var ask: Bool
        public init(project: String?, ask: Bool) { self.project = project; self.ask = ask }
    }
    /// The project an idea's or a Keep's words name (it goes to that project's log), and whether to ask which: it is about a talk, a
    /// meeting or "the project" and names none, or two equally. `projects`: (id, name) of the open ones.
    public static func captureProject(_ text: String, projects: [(id: String, name: String)]) -> CaptureProject {
        let r = NexusRust.captureProject(text: text, projects: projects.map { CaptureName(id: $0.id, name: $0.name) })
        return CaptureProject(project: r.project, ask: r.ask)
    }

    // MARK: what the screen shows

    public struct Row: Equatable, Sendable, Identifiable { public var idea: Idea; public var repeats: [Idea]; public var id: String { idea.id } }
    public struct Topic: Equatable, Sendable, Identifiable { public var name: String; public var rows: [Row]; public var id: String { name } }
    public struct Grouped: Equatable, Sendable { public var waiting: [Idea]; public var topics: [Topic]; public var done: [Row] }

    /// New ones as written; topics by name, owner unclear first, then undecided, Claude's, mine; a repeat under the idea it repeats
    /// (followed to the first that isn't one); done apart, latest first.
    public static func group(_ items: [Idea]) -> Grouped {
        let g = ideasGroup(items: items.map(\.head))
        let rows = { (l: [IdeaRow]) in l.map { r in Row(idea: items[Int(r.at)], repeats: r.repeats.map { items[Int($0)] }) } }
        return Grouped(waiting: g.waiting.map { items[Int($0)] }, topics: g.topics.map { Topic(name: $0.name, rows: rows($0.rows)) }, done: rows(g.done))
    }
    public static func openCount(_ items: [Idea]) -> Int { Int(ideasOpenCount(items: items.map(\.head))) }
    public static func countLine(_ items: [Idea]) -> String { ideasCountLine(items: items.map(\.head)) }
    /// The open app feedback, oldest first.
    public static func openFeedback(_ items: [Idea]) -> [Idea] { ideasOpenFeedback(items: items.map(\.head)).map { items[Int($0)] } }
    /// Ideas dumped in a row are sorted together this long after the last one.
    public static let quiet = TimeInterval(words.quietMs) / 1000
    /// A batch is due: 5 or more waiting, one waiting since before today, or (with `now`) the newest waiting one written `quiet` ago or more.
    public static func due(_ items: [Idea], today: String, now: Date? = nil) -> Bool {
        ideasDue(items: items.map(\.head), today: today, nowMs: now.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) })
    }
    /// The status line for waiting ideas.
    public static func waitLine(_ n: Int) -> String { ideasWaitLine(n: UInt32(clamping: n)) }
    /// Sorting a batch: Haiku (quick and cheap; the laptop's setting can pick Sonnet there). Working on one idea: Sonnet.
    public static let sortModel = words.sortModel
    public static let workModel = words.workModel

    // MARK: sorting a batch with Claude

    public static let organiseSystem = words.organiseSystem
    /// The iPad asks without a schema (the Messages API and the hub take plain text), so it says the shape too.
    public static let organiseSystemPlain = words.organiseSystem + words.organiseShape

    /// -> the batch (ids, oldest first, at most 20) and the prompt.
    public static func organisePrompt(_ items: [Idea]) -> (batch: [String], prompt: String) {
        let r = ideasOrganisePrompt(items: items.map(\.record))
        return (r.batch, r.prompt)
    }

    public struct Sorted: Equatable, Sendable {
        public var id, title, note, topic, kind, sameAs: String
        public init(id: String, title: String, note: String = "", topic: String, kind: String, sameAs: String = "") { self.id = id; self.title = title; self.note = note; self.topic = topic; self.kind = kind; self.sameAs = sameAs }
    }
    /// Claude's answer: JSON in a fenced block or bare. nil when there is none.
    public static func readReply(_ text: String) -> [Sorted]? {
        ideasReadReply(text: text)?.map { Sorted(id: $0.id, title: $0.title, note: $0.note, topic: $0.topic, kind: $0.kind, sameAs: $0.sameAs) }
    }
    /// Claude's answer onto the list: only the batch, each once, only what checks out; "text" is never touched.
    public static func applyOrganise(_ items: [Idea], _ reply: [Sorted], batch: [String], today: String, now: String?) -> (items: [Idea], sorted: Int, topics: [String]) {
        let said = reply.map { IdeaSorted(id: $0.id, title: $0.title, note: $0.note, topic: $0.topic, kind: $0.kind, sameAs: $0.sameAs) }
        let r = ideasApplyOrganise(items: items.map(\.record), reply: said, batch: batch, today: today, now: now)
        return (r.items.map(Idea.init), Int(r.sorted), r.topics)
    }
    public static func sortedLine(_ n: Int, _ topics: [String]) -> String { ideasSortedLine(n: UInt32(clamping: n), topics: topics) }

    // MARK: sending one to Claude

    /// A change to Nexus waits for the laptop's change door; anything else Claude works on here.
    public static func goesToDoor(_ x: Idea) -> Bool { ideaGoesToDoor(kind: x.kind) }
    public static let workSystem = words.workSystem
    public static func workPrompt(_ x: Idea, repeats: [Idea] = []) -> String { ideaWorkPrompt(idea: x.record, repeats: repeats.map(\.record)) }

    // MARK: a sync conflict copy

    public static func isConflict(_ name: String) -> Bool { ideasIsConflict(name: name) }
    /// Folds a conflict copy's ideas in by id: one only in the copy is added; one in both keeps the side edited last.
    public static func fold(_ items: [Idea], _ other: [Idea]) -> (items: [Idea], changed: Bool) {
        guard let l = ideasFold(items: items.map(\.record), other: other.map(\.record)) else { return (items, false) }
        return (l.map(Idea.init), true)
    }
}
