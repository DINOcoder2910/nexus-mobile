import Foundation

/// Checklists he keeps: a named list he reuses on any task (Packing, Exam bag). One file each, `checklists/<Name>.md`, a bullet an
/// item, two spaces deeper for one under the item above, `(30m)` at the end for how long it takes. Adding one to a task makes its
/// items subtasks. The laptop has the same rules in Rust (nexus core/src/checklist.rs); dev/shared/checklists/cases.json holds both
/// to the same answers (SharedCasesTests here).
public struct Checklist: Identifiable, Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var title: String
        public var depth: Int
        public var est: String?
        public init(title: String, depth: Int, est: String? = nil) {
            self.title = title; self.depth = depth; self.est = est
        }
    }

    public var name: String
    public var items: [Item]
    public var id: String { name }
    /// How many items it has, as he counts them: the top ones, as the laptop says it.
    public var count: Int { Checklists.top(items) }
    public init(name: String, items: [Item]) { self.name = name; self.items = items }
}

public enum Checklists {
    public static let folder = "checklists"
    static func top(_ items: [Checklist.Item]) -> Int { items.filter { $0.depth == 0 }.count }
    public static func path(_ name: String) -> String { "\(folder)/\(name).md" }

    /// What shows while the folder has no list (the cases file's `starters`; a test holds them equal).
    public static let starters: [(name: String, text: String)] = [
        ("Packing", """
        - Passport, tickets and money
        - Phone and laptop chargers
        - Plug adapter
        - Clothes
          - Underwear and socks
          - Something warm
          - Something smart
        - Toothbrush and wash bag
        - Medicines
        - Headphones
        - Water bottle

        """),
        ("Exam bag", """
        - ID or candidate card
        - Two black pens
        - Pencil, ruler and eraser
        - Calculator, charged and allowed for this paper
        - Clear water bottle
        - Watch
        - Check the room and the start time

        """),
        ("IA hand-in", """
        - Check it against the criteria (45m)
        - Word count under the limit
        - Every source cited and in the bibliography
        - Figures and tables numbered and labelled
        - No name or school in it
        - Read the PDF once from start to end (30m)
        - Upload it and check that it opens

        """),
    ]

    // MARK: reading

    /// A list's file: its bullets are the items, every other line is his own words.
    public static func read(_ text: String) -> [Checklist.Item] { items(lines(text).map(bullet)) }

    /// The editor's text: as the file, but a line needs no dash.
    public static func typed(_ text: String) -> [Checklist.Item] {
        items(lines(text).map { line in
            if let b = bullet(line) { return b }
            let words = line.trimmingCharacters(in: .whitespaces)
            // (a dash with nothing after it is a line he hasn't written yet)
            return words.isEmpty || ["-", "*", "+"].contains(words) ? nil : (indent(line), words)
        })
    }

    /// The items as the editor shows them: no dashes, two spaces for each level.
    public static func plain(_ items: [Checklist.Item]) -> String { items.map { line($0, dash: "") }.joined(separator: "\n") }

    private static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\u{feff}", with: "").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    /// How far in a line starts; a tab counts as two.
    private static func indent(_ line: String) -> Int {
        var n = 0
        for c in line {
            if c == "\t" { n += 2 } else if c == " " { n += 1 } else { break }
        }
        return n
    }

    /// A bullet's indent and words, without a `[ ]` or `[x]`; nil for any other line, and for a bullet with nothing in it.
    private static func bullet(_ line: String) -> (indent: Int, words: String)? {
        let rest = line.trimmingCharacters(in: .whitespaces)
        guard let mark = rest.first, "-*+".contains(mark), let gap = rest.dropFirst().first, gap == " " || gap == "\t" else { return nil }
        var words = rest.dropFirst().trimmingCharacters(in: .whitespaces)
        if let box = words.range(of: #"^\[[ xX]\](\s+|$)"#, options: .regularExpression) { words.removeSubrange(box) }
        return words.isEmpty ? nil : (indent(line), words)
    }

    /// Each one deeper than the nearest item above with less indent.
    private static func items(_ found: [(indent: Int, words: String)?]) -> [Checklist.Item] {
        var above: [Int] = []
        var out: [Checklist.Item] = []
        for case let f? in found {
            while let last = above.last, last >= f.indent { above.removeLast() }
            let (title, est) = estimate(f.words)
            out.append(Checklist.Item(title: title, depth: above.count, est: est))
            above.append(f.indent)
        }
        return out
    }

    /// A last `(30m)`, `(1h)` or `(1h 30m)` after a title is how long it takes, kept without the space.
    private static func estimate(_ words: String) -> (title: String, est: String?) {
        guard let r = words.range(of: #"\s*\(\s*([0-9]{1,4}\s*h(\s*[0-9]{1,4}\s*m)?|[0-9]{1,4}\s*m)\s*\)$"#, options: [.regularExpression, .caseInsensitive]), r.lowerBound > words.startIndex else { return (words, nil) }
        let est = words[r].lowercased().filter { !$0.isWhitespace && $0 != "(" && $0 != ")" }
        return (String(words[..<r.lowerBound]), est)
    }

    // MARK: writing

    private static func line(_ x: Checklist.Item, dash: String) -> String {
        let title = x.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let est: String = x.est.map { " (\($0))" } ?? ""
        return String(repeating: "  ", count: x.depth) + dash + title + est
    }

    /// The file's text with these items: a list he has (`old`) keeps his words before its first item and after its last.
    public static func write(_ items: [Checklist.Item], old: String?) -> String {
        let new = items.map { line($0, dash: "- ") }
        guard let old, !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return new.isEmpty ? "" : new.joined(separator: "\n") + "\n" }
        // (nothing changed: his file stays as he wrote it)
        if read(old) == items { return old }
        let eol = old.contains("\r\n") ? "\r\n" : "\n"
        var all = lines(old)
        let at = all.indices.filter { bullet(all[$0]) != nil }
        if let first = at.first, let last = at.last {
            all.replaceSubrange(first...last, with: last == all.count - 1 ? new + [""] : new)
        } else {
            while all.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { all.removeLast() }
            all += [""] + new + [""]
        }
        return all.joined(separator: eol)
    }

    /// A list's name as its file can have it; nil when nothing is left.
    public static func cleanName(_ typed: String) -> String? {
        let spaced = String(typed.map { "/\\:*?\"<>|".contains($0) ? " " : $0 })
        let squeezed = spaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = squeezed.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? nil : name
    }

    /// The same name in another case is the same list.
    public static func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

    // MARK: with a task

    /// What a list adds to a task that has `has` at its top level: a top item it has already is left out with what is under it.
    /// `skipped` counts those top items.
    public static func addPlan(_ items: [Checklist.Item], has: [String]) -> (added: [Checklist.Item], skipped: Int) {
        func key(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let there = Set(has.map(key))
        var added: [Checklist.Item] = []
        var skipped = 0
        var skipping = false
        for x in items {
            if x.depth == 0 {
                skipping = there.contains(key(x.title))
                if skipping { skipped += 1 }
            }
            if !skipping { added.append(x) }
        }
        return (added, skipped)
    }

    /// A task's subtasks as a list: titles, order, depth and estimates; not ticks, days, notes or ids.
    public static func items(from t: NexusTask, in s: Snapshot) -> [Checklist.Item] {
        func under(_ t: NexusTask, _ depth: Int) -> [Checklist.Item] {
            s.children(of: t).flatMap { [Checklist.Item(title: $0.title, depth: depth, est: length($0))] + under($0, depth + 1) }
        }
        return under(t, 0)
    }

    /// An estimate in the one shape a list reads ("1.5h" is "1h30m").
    private static func length(_ t: NexusTask) -> String? {
        guard let hours = t.estHours else { return nil }
        let m = Int((hours * 60).rounded())
        guard m > 0 else { return nil }
        return (m >= 60 ? "\(m / 60)h" : "") + (m % 60 > 0 ? "\(m % 60)m" : "")
    }

    /// What adding says, top items counted: "Added 8 from Packing · 2 were already there"
    public static func addedWords(_ name: String, added: Int, skipped: Int) -> String {
        if added == 0 { return skipped == 0 ? "\(name) has nothing in it yet" : "\(name) is already on this task" }
        let rest = skipped == 0 ? "" : skipped == 1 ? " · 1 was already there" : " · \(skipped) were already there"
        return "Added \(added) from \(name)\(rest)"
    }
}

/// The lists of a data folder. Every change answers a `Change`, so the Undo bar puts it back (TaskEditor.undo).
public struct ChecklistFolder {
    public enum Failure: Error, CustomStringConvertible {
        case noName
        case taken(String)
        case gone(String)
        case long
        public var description: String {
            switch self {
            case .noName: return "A checklist needs a name"
            case .taken(let n): return "You already have a checklist called “\(n)”"
            case .long: return "That name is too long for a checklist"
            case .gone(let n): return "“\(n)” is gone: it was removed or renamed since"
            }
        }
    }

    public var root: URL
    public var read: (URL) throws -> String
    public var write: (URL, String) throws -> Void
    public init(_ editor: TaskEditor) { root = editor.root; read = editor.read; write = editor.write }

    /// the longest name, as on the laptop
    static let longest = 120
    private struct Kept { var name: String; var text: String; var onDisk: Bool }

    /// The names of the lists in the folder, in order.
    private func names() -> [String] {
        FolderScan.items(root.appendingPathComponent(Checklists.folder).path)
            .filter { !$0.isFolder && $0.name.hasSuffix(".md") && !$0.name.hasPrefix(".") }
            .map { String($0.name.dropLast(3)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func kept() throws -> [Kept] {
        let names = names()
        if names.isEmpty { return Checklists.starters.map { Kept(name: $0.name, text: $0.text, onDisk: false) } }
        return try names.map { Kept(name: $0, text: try read(root.appendingPathComponent(Checklists.path($0))), onDisk: true) }
    }

    /// His lists, or the starters while he has none (showing or using one writes nothing).
    public func lists() -> [Checklist] {
        let names = names()
        if names.isEmpty { return Checklists.starters.map { Checklist(name: $0.name, items: Checklists.read($0.text)) } }
        return names.compactMap { n in
            (try? read(root.appendingPathComponent(Checklists.path(n)))).map { Checklist(name: n, items: Checklists.read($0)) }
        }
    }

    /// Writes a list. `was`: the one being edited (another name now renames it); nil makes one. `replace`: a name he has is written
    /// over (Save these as a checklist) instead of refused. A name that only changes its case keeps its file: on the laptop's disk both
    /// are one file, and a sync that removes the one would take the other.
    public func save(_ typedName: String, _ items: [Checklist.Item], was: String? = nil, replace: Bool = false) throws -> Change {
        guard let name = Checklists.cleanName(typedName) else { throw Failure.noName }
        guard name.count <= Self.longest else { throw Failure.long }
        let all = try kept()
        let old = try was.map { w in
            guard let k = all.first(where: { Checklists.same($0.name, w) }) else { throw Failure.gone(w) }
            return k
        }
        let there = all.first { Checklists.same($0.name, name) }
        if let there, there.name != old?.name, !replace { throw Failure.taken(there.name) }
        let target = there?.name ?? name
        var after: [(name: String, text: String?)] = [(target, Checklists.write(items, old: (old ?? there)?.text))]
        if let old, old.name != target { after.append((old.name, nil)) }
        return try apply(after, all, message: was == nil ? "Saved the checklist “\(target)”" : "Changed the checklist “\(target)”")
    }

    public func delete(_ name: String) throws -> Change {
        let all = try kept()
        guard let k = all.first(where: { Checklists.same($0.name, name) }) else { throw Failure.gone(name) }
        return try apply([(k.name, nil)], all, message: "Deleted the checklist “\(k.name)”")
    }

    /// Writes what changed (nil: the file goes), and with it, the first time, the starters he didn't touch: from then on they are his.
    private func apply(_ after: [(name: String, text: String?)], _ all: [Kept], message: String) throws -> Change {
        var parts: [Change] = []
        for x in after {
            let k = all.first { $0.name == x.name }
            let onDisk = k?.onDisk == true
            if x.text == nil && !onDisk { continue } // a starter taken out is one not written
            var c = Change(file: Checklists.path(x.name), before: onDisk ? k?.text ?? "" : "", after: x.text ?? "", message: message)
            c.created = !onDisk
            c.removed = x.text == nil
            parts.append(c)
        }
        for k in all where !k.onDisk && !after.contains(where: { $0.name == k.name }) {
            var c = Change(file: Checklists.path(k.name), before: "", after: k.text, message: message)
            c.created = true
            parts.append(c)
        }
        guard var head = parts.first else { return Change(file: Checklists.folder, before: "", after: "", message: message) }
        var done: [Change] = []
        do {
            for c in parts {
                let url = root.appendingPathComponent(c.file)
                if c.removed { try FileManager.default.removeItem(at: url) } else {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try write(url, c.after)
                }
                done.append(c)
            }
        } catch {
            let editor = TaskEditor(root: root, read: read, write: write)
            for c in done.reversed() { try? editor.undo(c) }
            throw error
        }
        head.also = Array(parts.dropFirst())
        return head
    }
}

extension TaskEditor {
    /// A list's items under a task, at the end of its subtasks, as one write.
    public func addItems(_ items: [Checklist.Item], under t: NexusTask, in s: Snapshot, today: String, message: String) throws -> Change {
        guard t.hasId else { throw Failure.readOnly("This task has no id yet; open it and tap Give it an id") }
        guard s.canEdit(t.file) else { throw Failure.readOnly(s.readOnlyReason ?? "\(t.file) does not parse; fix it on the laptop first") }
        let url = root.appendingPathComponent(t.file)
        let before = try read(url)
        var taken = Set(s.tasks.keys).union(YamlEdit.ids(before))
        var text = before
        var parents = [t.id]
        for x in items {
            let id = TaskIds.new(taken: taken)
            taken.insert(id)
            let depth = min(max(x.depth, 0), parents.count - 1)
            var fields: [(String, String)] = []
            if let est = x.est { fields.append(("est", YamlEdit.scalar(est))) }
            fields.append(("added", today))
            text = try YamlEdit.addTask(text, id: id, title: x.title, fields: fields, parent: parents[depth])
            parents = Array(parents.prefix(depth + 1)) + [id]
        }
        let made = text
        try check(made, file: t.file, workstream: t.workstream, expect: { $0.contains { $0.id == t.id } }, count: countIn(before, t.file) + items.count)
        try write(url, made)
        return Change(file: t.file, before: before, after: made, message: message)
    }

    /// A captured line with a list: the task, what its `;` parts say, then the list's items, as one step with one Undo.
    public func addCaptured(_ p: CaptureParsed, list: [Checklist.Item], to file: String, parent: NexusTask?, due: String?, plan: [PlanEntry], key: Bool,
                            est: String?, in s: Snapshot, today: String, message: String) throws -> (change: Change, id: String, subs: Int) {
        let (first, id) = try add(title: p.title, to: file, parent: parent, due: due, plan: plan, key: key, est: est, in: s, today: today)
        var whole = first
        whole.message = message
        do {
            func made(_ id: String) throws -> (NexusTask, Snapshot) {
                let now = DataFolder.load(root)
                guard let t = now.tasks[id] else { throw Failure.wouldBreak("the task went missing") }
                return (t, now)
            }
            try extras(p.facts, id, made) { whole.after = $0.after }
            for x in p.subtasksToAdd {
                let (t, now) = try made(id)
                let (c, sub) = try add(title: x.title, to: file, parent: t, due: x.facts.due, plan: x.facts.planEntries, key: x.facts.key, est: x.facts.est,
                                       in: now, today: today)
                whole.after = c.after
                try extras(x.facts, sub, made) { whole.after = $0.after }
            }
            let typed = p.subtasksToAdd.map(\.title)
            let adds = Checklists.addPlan(list, has: typed).added
            let (t, now) = try made(id)
            if !adds.isEmpty { whole.after = try addItems(adds, under: t, in: now, today: today, message: message).after }
            return (whole, id, typed.count + Checklists.top(adds))
        } catch {
            try? undo(whole)
            throw error
        }
    }

    /// A typed repeat, waiting on, #tags and week or month, written onto a task just made.
    private func extras(_ x: CaptureFacts, _ id: String, _ made: (String) throws -> (NexusTask, Snapshot), _ wrote: (Change) -> Void) throws {
        guard x.every != nil || x.waiting != nil || !x.tags.isEmpty || x.sometime != nil || x.ask != nil else { return }
        let (t, s) = try made(id)
        if let r = x.every { wrote(try setRepeat(t, Repeat(freq: r.freq, on: r.on.map { [$0] } ?? []), in: s)) }
        if let w = x.waiting { wrote(try setWaiting(t, on: w.on, since: w.since, in: s)) }
        if !x.tags.isEmpty { wrote(try setTags(t, x.tags, in: s)) }
        if let v = x.sometime { wrote(try setSometime(t, v, in: s)) }
        if let who = x.ask { wrote(try setAsk(t, who, in: s)) }
    }
}
