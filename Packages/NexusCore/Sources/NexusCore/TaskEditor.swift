import Foundation

/// One write to one task file, with what it said before, so Undo can put it back (only while nobody else changed the file since).
public struct Change {
    public var file: String
    public var before: String
    public var after: String
    /// What happened, for the undo bar ("Done: Physics HW sheet").
    public var message: String
    /// After a tick: the parent whose last open subtask this was, so the screen can offer to tick it too.
    public var offerParent: String?
    /// More files the same step wrote (Applications: a school's workstream.yaml and its tasks.yaml, a system's campuses), undone with it.
    public var also: [Change] = []
    /// The step made the file (Undo takes it away instead of leaving it empty).
    public var created = false
    /// The step took the file away (a checklist deleted or renamed): Undo writes it back.
    public var removed = false
    /// The step moved a folder (a workstream to another group): Undo moves it back, after putting its files' text back.
    public var moved: Moved?

    public struct Moved: Equatable {
        public var from: String
        public var to: String
        public init(from: String, to: String) { self.from = from; self.to = to }
    }

    public init(file: String, before: String, after: String, message: String, offerParent: String? = nil, also: [Change] = []) {
        self.file = file; self.before = before; self.after = after; self.message = message; self.offerParent = offerParent; self.also = also
    }

    /// Every file the step wrote, relative to the folder; nil when it moved a folder (then anything under it may have changed).
    public var paths: [String]? {
        guard moved == nil else { return nil }
        var out = [file]
        for c in also {
            guard let more = c.paths else { return nil }
            out += more
        }
        return out
    }
}

/// The edits the iPad makes, each a line-level patch of one file, checked by parsing the result before it is written.
public struct TaskEditor {
    public enum Failure: Error, CustomStringConvertible {
        case readOnly(String)
        case changedOnDisk
        case wouldBreak(String)
        public var description: String {
            switch self {
            case .readOnly(let why): return why
            case .changedOnDisk: return "The file changed since; nothing was undone"
            case .wouldBreak(let why): return "That edit would break the file (\(why)), so it was not saved"
            }
        }
    }

    public var root: URL
    /// Reads and writes a file of the folder. The app wraps these in file coordination; tests use the plain ones.
    public var read: (URL) throws -> String
    public var write: (URL, String) throws -> Void

    public init(root: URL,
                read: @escaping (URL) throws -> String = { String(decoding: try Data(contentsOf: $0), as: UTF8.self) },
                write: @escaping (URL, String) throws -> Void = { try Data($1.utf8).write(to: $0, options: .atomic) }) {
        self.root = root; self.read = read; self.write = write
    }

    // MARK: the edits

    /// Done, with every open task under it (one date for all). Says when this was the parent's last open subtask.
    /// `day`: the day it is ticked on (a Planner card's day; today when nil), which a repeat records (the laptop's `tick` `day`).
    public func tick(_ t: NexusTask, in s: Snapshot, today: String, on day: String? = nil) throws -> Change {
        // a live repeat: its day goes into `ticked:` instead, so it comes back on its next day (the laptop's core repeat.rs)
        if let d = t.tickDay(day ?? today) {
            return try writeTicked(t, Repeat.ticked(t.tickedDays, day: d, done: true, today: today, long: t.repeatRule?.long != nil), in: s,
                              message: d == today ? "Done for today: \(t.text)" : "Done for \(Days.label(d)): \(t.text)")
        }
        let open = ([t] + s.descendants(of: t)).filter { !$0.done }
        var c = try edit(t, in: s, message: open.count > 1 ? "Ticked “\(t.text)” and \(open.count - 1) open subtask\(open.count == 2 ? "" : "s")" : "Done: \(t.text)") { text in
            try open.reduce(text) { try YamlEdit.setField($0, id: $1.id, key: "done", yaml: today) }
        }
        if let p = t.parent.flatMap({ s.tasks[$0] }), !p.done {
            let ticked = Set(open.map(\.id))
            if s.descendants(of: p).allSatisfy({ $0.done || ticked.contains($0.id) }) { c.offerParent = p.id }
        }
        return c
    }

    /// A repeat's `ticked:` list written (none left removes the field).
    func writeTicked(_ t: NexusTask, _ days: [String], in s: Snapshot, message: String) throws -> Change {
        try field(t, "ticked", days.isEmpty ? nil : YamlEdit.flow(days), in: s, message: message)
    }

    /// Not done; a done task above it opens again too (as on the laptop). With `today`, a repeat ticked for that day (or its coming
    /// day) is unticked for that day only; `day` (a Planner card's) in place of today.
    public func untick(_ t: NexusTask, in s: Snapshot, today: String? = nil, on day: String? = nil) throws -> Change {
        if let today, let d = t.untickDay(day ?? today) {
            return try writeTicked(t, Repeat.ticked(t.tickedDays, day: d, done: false, today: today, long: t.repeatRule?.long != nil), in: s,
                                   message: d == today ? "Not done today: \(t.text)" : "Not done for \(Days.label(d)): \(t.text)")
        }
        let above = s.ancestors(of: t).filter(\.done)
        return try edit(t, in: s, message: above.isEmpty ? "Not done: \(t.text)" : "Reopened “\(above.last!.text)” too") { text in
            try ([t] + above).reduce(text) { try YamlEdit.setField($0, id: $1.id, key: "done", yaml: nil) }
        }
    }

    public func setPlan(_ t: NexusTask, _ plan: [PlanEntry], in s: Snapshot, message: String? = nil) throws -> Change {
        let sorted = plan.sorted { $0.raw < $1.raw }
        var seen = Set<String>()
        let unique = sorted.filter { seen.insert($0.day).inserted }
        return try field(t, "plan", unique.isEmpty ? nil : YamlEdit.flow(unique.map(\.raw)), in: s,
                         message: message ?? (unique.isEmpty ? "Off the plan: \(t.text)" : "Planned: \(t.text)"))
    }

    /// Plans it for `day` (keeping its other days), with an optional time. A time replaces that day's old one.
    public func plan(_ t: NexusTask, on day: String, time: String? = nil, in s: Snapshot) throws -> Change {
        var p = t.plan.filter { $0.day != day }
        p.append(PlanEntry(day: day, time: time ?? t.time(on: day)))
        return try setPlan(t, p, in: s, message: "Planned for \(Days.label(day)): \(t.text)")
    }

    public func unplan(_ t: NexusTask, from day: String, in s: Snapshot) throws -> Change {
        try setPlan(t, t.plan.filter { $0.day != day }, in: s, message: "Off \(Days.label(day)): \(t.text)")
    }

    /// Moves a task planned for `from` onto `to` (the Planner's drag, "Move to today").
    public func move(_ t: NexusTask, from: String?, to: String, in s: Snapshot) throws -> Change {
        var p = t.plan.filter { $0.day != to && $0.day != from }
        p.append(PlanEntry(day: to, time: from.flatMap { t.time(on: $0) }))
        return try setPlan(t, p, in: s, message: "Moved to \(Days.label(to)): \(t.text)")
    }

    public func setDue(_ t: NexusTask, _ day: String?, in s: Snapshot) throws -> Change {
        try field(t, "due", day, in: s, message: day.map { "Deadline \(Days.label($0)): \(t.text)" } ?? "No deadline: \(t.text)")
    }

    public func setKey(_ t: NexusTask, _ on: Bool, in s: Snapshot) throws -> Change {
        try field(t, "key", on ? "true" : nil, in: s, message: on ? "★ \(t.text)" : "Not key: \(t.text)")
    }

    public func setSomeday(_ t: NexusTask, _ on: Bool, in s: Snapshot) throws -> Change {
        try field(t, "someday", on ? "true" : nil, in: s, message: on ? "Someday: \(t.text)" : "Back from Someday: \(t.text)")
    }

    /// a week or a month instead of a day (`sometime: week 2026-12-14` / `month 2026-12`, Sometime.swift); nil takes it off
    public func setSometime(_ t: NexusTask, _ value: String?, in s: Snapshot) throws -> Change {
        let words = value.flatMap { Sometime.info($0, today: Days.today()) }.map { "\($0.label): \(t.text)" } ?? "No week or month: \(t.text)"
        return try field(t, "sometime", value, in: s, message: words)
    }

    /// whom to ask it when you next meet them (`ask: Papa`, AskNext.swift); nil or empty takes the key off
    public func setAsk(_ t: NexusTask, _ who: String?, in s: Snapshot) throws -> Change {
        let w: String = who?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if w.isEmpty { return try field(t, "ask", nil, in: s, message: "Not waiting to be asked: \(t.text)") }
        return try field(t, "ask", YamlEdit.scalar(w), in: s, message: "\(AskNext.chip(w)): \(t.text)")
    }

    /// its other places (`also: [robotics, theo-fenwick]`, one task several places): workstream ids, never its own home, each
    /// once; empty takes the key off
    public func setAlso(_ t: NexusTask, _ ids: [String], in s: Snapshot) throws -> Change {
        var keep: [String] = []
        for id in ids where id != t.workstream && s.workstreams[id] != nil && !keep.contains(id) { keep.append(id) }
        let added = keep.first { !t.also.contains($0) }.flatMap { s.workstreams[$0]?.name }
        let words = added.map { "Shown in \($0) too: \(t.text)" } ?? "Places changed: \(t.text)"
        return try field(t, "also", keep.isEmpty ? nil : "[\(keep.joined(separator: ", "))]", in: s, message: words)
    }

    public func setTitle(_ t: NexusTask, _ title: String, in s: Snapshot) throws -> Change {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw Failure.wouldBreak("a task needs a title") }
        return try field(t, "title", YamlEdit.scalar(clean), in: s, message: "Renamed: \(clean)")
    }

    public func setEstimate(_ t: NexusTask, _ est: String?, in s: Snapshot) throws -> Change {
        let e = est?.trimmingCharacters(in: .whitespaces)
        return try field(t, "est", (e?.isEmpty ?? true) ? nil : YamlEdit.scalar(e!), in: s, message: "Estimate: \(t.text)")
    }

    /// A new task at the end of `file` (or under `parent`). `fields` are written in the laptop's field order after id and title;
    /// `added` is stamped with today, as capture does.
    public func add(title: String, to file: String, parent: NexusTask? = nil, due: String? = nil, plan: [PlanEntry] = [], key: Bool = false,
                    est: String? = nil, in s: Snapshot, today: String) throws -> (Change, String) {
        guard s.canEdit(file) else { throw Failure.readOnly(s.readOnlyReason ?? "\(file) does not parse; fix it on the laptop first") }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw Failure.wouldBreak("a task needs a title") }
        let url = root.appendingPathComponent(file)
        let before = (try? read(url)) ?? ""
        let id = TaskIds.new(taken: Set(s.tasks.keys).union(YamlEdit.ids(before)))
        var fields: [(String, String)] = []
        if let due { fields.append(("due", due)) }
        if key { fields.append(("key", "true")) }
        if !plan.isEmpty { fields.append(("plan", YamlEdit.flow(plan.map(\.raw)))) }
        if let est, !est.isEmpty { fields.append(("est", YamlEdit.scalar(est))) }
        fields.append(("added", today))
        let after = try YamlEdit.addTask(before, id: id, title: clean, fields: fields, parent: parent?.id)
        try check(after, file: file, workstream: parent?.workstream ?? s.workstreams.values.first { $0.tasksFile == file }?.id,
                  expect: { $0.contains { $0.id == id && $0.title == clean } }, count: countIn(before, file) + 1)
        try write(url, after)
        return (Change(file: file, before: before, after: after, message: "Added: \(clean)"), id)
    }

    /// Deletes a task and everything under it (Undo puts it back).
    public func delete(_ t: NexusTask, in s: Snapshot) throws -> Change {
        guard t.hasId else { throw Failure.readOnly("This task has no id yet; open it and tap Give it an id") }
        guard s.canEdit(t.file) else { throw Failure.readOnly(s.readOnlyReason ?? "\(t.file) does not parse; fix it on the laptop first") }
        let url = root.appendingPathComponent(t.file)
        let before = try read(url)
        let r = try YamlEdit.removeTask(before, id: t.id)
        let gone = 1 + s.descendants(of: t).count
        try check(r.text, file: t.file, workstream: t.workstream, expect: { !$0.contains { $0.id == t.id } }, count: countIn(before, t.file) - gone)
        try write(url, r.text)
        return Change(file: t.file, before: before, after: r.text, message: "Deleted: \(t.text)")
    }

    /// Moves a task, with everything under it, to the end of another subject's list (nil: the Inbox). One Undo puts both files back.
    public func moveTask(_ t: NexusTask, to workstream: String?, in s: Snapshot) throws -> Change {
        guard t.hasId else { throw Failure.readOnly("This task has no id yet; open it and tap Give it an id") }
        let target = workstream.flatMap { s.workstreams[$0]?.tasksFile } ?? "inbox.yaml"
        let name = workstream.flatMap { s.workstreams[$0]?.name } ?? "Inbox"
        guard target != t.file || t.parent != nil else { return Change(file: t.file, before: "", after: "", message: "Already in \(name)") }
        for f in [t.file, target] where !s.canEdit(f) {
            throw Failure.readOnly(s.readOnlyReason ?? "\(f) does not parse; fix it on the laptop first")
        }
        let gone = 1 + s.descendants(of: t).count
        let fromURL = root.appendingPathComponent(t.file)
        let before = try read(fromURL)
        let r = try YamlEdit.removeTask(before, id: t.id)
        let toURL = root.appendingPathComponent(target)
        let same = target == t.file
        let targetBefore = same ? r.text : ((try? read(toURL)) ?? "")
        let targetAfter = YamlEdit.appendTask(targetBefore, lines: r.lines, from: r.dashIndent)
        if same {
            try check(targetAfter, file: t.file, workstream: t.workstream, expect: { $0.contains { $0.id == t.id && $0.parent == nil } }, count: countIn(before, t.file))
            try write(fromURL, targetAfter)
            return Change(file: t.file, before: before, after: targetAfter, message: "Out of its parent: \(t.text)")
        }
        try check(r.text, file: t.file, workstream: t.workstream, expect: { !$0.contains { $0.id == t.id } }, count: countIn(before, t.file) - gone)
        try check(targetAfter, file: target, workstream: workstream, expect: { $0.contains { $0.id == t.id } }, count: countIn(targetBefore, target) + gone)
        let created = !FileManager.default.fileExists(atPath: toURL.path)
        if created { try? FileManager.default.createDirectory(at: toURL.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try write(toURL, targetAfter)
        do { try write(fromURL, r.text) } catch { try? write(toURL, targetBefore); throw error }
        var other = Change(file: target, before: targetBefore, after: targetAfter, message: "")
        other.created = created
        return Change(file: t.file, before: before, after: r.text, message: "Moved to \(name): \(t.text)", also: [other])
    }

    /// Several moves as one step (the Inbox's "File N where they point"): each as `moveTask`, and one Change holding each file's
    /// text from before the first move and after the last, so one Undo puts every file back. A move that fails stops the rest.
    public func moveTasks(_ moves: [(task: NexusTask, to: String?)], in s: Snapshot, message: String) throws -> Change {
        var done: [Change] = []
        for m in moves { done.append(try moveTask(m.task, to: m.to, in: s)) }
        return Self.joined(done, message: message)
    }

    /// Several edits as one step with one Undo (the Inbox: a place, a day and a length at once, or the same for several tasks). One
    /// that fails takes the ones before it back.
    public func together(_ steps: [(TaskEditor) throws -> Change], message: String) throws -> Change {
        var done: [Change] = []
        do { for step in steps { done.append(try step(self)) } } catch {
            if !done.isEmpty { try? undo(Self.joined(done, message: message)) }
            throw error
        }
        return Self.joined(done, message: message)
    }

    /// Puts a task, with everything under it, under `parent` (nil: the top of its file) before `before` (nil: last), in the same
    /// file: the checklist's nest, bring out and move up / down.
    public func place(_ t: NexusTask, parent: NexusTask?, before: NexusTask?, in s: Snapshot, message: String) throws -> Change {
        if let p = parent, p.file != t.file || p.id == t.id || s.ancestors(of: p).contains(where: { $0.id == t.id }) {
            throw Failure.readOnly("A task can't go under itself or into another file here")
        }
        if let b = before, b.file != t.file || b.parent != parent?.id || b.id == t.id { throw Failure.readOnly("That place isn't beside it") }
        guard t.hasId, parent?.hasId ?? true, before?.hasId ?? true else {
            throw Failure.readOnly("This task has no id yet; open it and tap Give it an id")
        }
        return try edit(t, in: s, message: message) { text in
            let r = try YamlEdit.removeTask(text, id: t.id)
            let after = try YamlEdit.placeTask(r.text, lines: r.lines, from: r.dashIndent, parent: parent?.id, before: before?.id)
            let parsed = try? TaskFile.parse(after, file: t.file, workstream: t.workstream)
            guard parsed?.tasks.first(where: { $0.id == t.id })?.parent == parent?.id else { throw Failure.wouldBreak("it didn't land where it should") }
            return after
        }
    }

    /// The tasks beside `t` (its parent's subtasks, or its file's top-level tasks), in file order.
    public func siblings(_ t: NexusTask, in s: Snapshot) -> [NexusTask] {
        if let p = t.parent.flatMap({ s.tasks[$0] }) { return s.children(of: p) }
        return (s.top[t.file] ?? []).compactMap { s.tasks[$0] }
    }

    /// Nests a task under the one above it (as its last subtask).
    public func nest(_ t: NexusTask, in s: Snapshot) throws -> Change {
        let sib = siblings(t, in: s)
        guard let i = sib.firstIndex(where: { $0.id == t.id }), i > 0 else { throw Failure.readOnly("There is nothing above it to go under") }
        return try place(t, parent: sib[i - 1], before: nil, in: s, message: "Under \(sib[i - 1].text): \(t.text)")
    }

    /// Brings a subtask out one level, just after the task it was under.
    public func unnest(_ t: NexusTask, in s: Snapshot) throws -> Change {
        guard let p = t.parent.flatMap({ s.tasks[$0] }) else { throw Failure.readOnly("It is already at the top") }
        let outer = siblings(p, in: s)
        let next = outer.firstIndex(where: { $0.id == p.id }).flatMap { $0 + 1 < outer.count ? outer[$0 + 1] : nil }
        return try place(t, parent: p.parent.flatMap { s.tasks[$0] }, before: next, in: s, message: "Out of \(p.text): \(t.text)")
    }

    /// Moves a task one place up (-1) or down (+1) among the tasks beside it.
    public func shift(_ t: NexusTask, by step: Int, in s: Snapshot) throws -> Change {
        let sib = siblings(t, in: s)
        guard let i = sib.firstIndex(where: { $0.id == t.id }) else { throw Failure.readOnly("It isn't in its list any more") }
        let j = i + step
        guard j >= 0, j < sib.count else { throw Failure.readOnly(step < 0 ? "It is already first" : "It is already last") }
        let parent = t.parent.flatMap { s.tasks[$0] }
        // up: before the one above; down: before the one two below (or last)
        let before: NexusTask? = step < 0 ? sib[j] : (j + 1 < sib.count ? sib[j + 1] : nil)
        return try place(t, parent: parent, before: before, in: s, message: (step < 0 ? "Moved up: " : "Moved down: ") + t.text)
    }

    /// Puts a file back as it was before `c`, if it still holds what `c` wrote.
    /// Every file it wrote (`also` too) must still hold what it wrote; they are put back last first.
    public func undo(_ c: Change) throws {
        var head = c; head.also = []
        let all = [head] + c.also.flatMap { x -> [Change] in var y = x; y.also = []; return [y] + x.also }
        for x in all where x.removed {
            guard !FileManager.default.fileExists(atPath: root.appendingPathComponent(x.file).path) else { throw Failure.changedOnDisk }
        }
        for x in all where x.before != x.after && !x.removed {
            guard (try? read(root.appendingPathComponent(x.file))) == x.after else { throw Failure.changedOnDisk }
        }
        if let m = c.moved, FileManager.default.fileExists(atPath: root.appendingPathComponent(m.from).path) { throw Failure.changedOnDisk }
        for x in all.reversed() where x.before != x.after || x.removed {
            let url = root.appendingPathComponent(x.file)
            if x.removed {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try write(url, x.before)
                continue
            }
            if x.before.isEmpty, x.created {
                try? FileManager.default.removeItem(at: url)
                // a folder the step made (a new workstream's) goes with its last file
                let dir = url.deletingLastPathComponent()
                if x.file.contains("/"), ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? ["x"]).isEmpty { try? FileManager.default.removeItem(at: dir) }
            } else { try write(url, x.before) }
        }
        if let m = c.moved {
            try FileManager.default.moveItem(at: root.appendingPathComponent(m.to), to: root.appendingPathComponent(m.from))
        }
    }

    // MARK: plumbing

    func field(_ t: NexusTask, _ key: String, _ value: String?, in s: Snapshot, message: String) throws -> Change {
        try edit(t, in: s, message: message) { try YamlEdit.setField($0, id: t.id, key: key, yaml: value) }
    }

    func edit(_ t: NexusTask, in s: Snapshot, message: String, _ change: (String) throws -> String) throws -> Change {
        guard t.hasId else { throw Failure.readOnly("This task has no id yet; open it and tap Give it an id") }
        guard s.canEdit(t.file) else { throw Failure.readOnly(s.readOnlyReason ?? "\(t.file) does not parse; fix it on the laptop first") }
        let url = root.appendingPathComponent(t.file)
        let before = try read(url)
        let after = try change(before)
        if after == before { return Change(file: t.file, before: before, after: after, message: message) }
        try check(after, file: t.file, workstream: t.workstream, expect: { $0.contains { $0.id == t.id } }, count: countIn(before, t.file))
        try write(url, after)
        return Change(file: t.file, before: before, after: after, message: message)
    }

    func countIn(_ text: String, _ file: String) -> Int {
        (try? TaskFile.parse(text, file: file, workstream: nil).tasks.count) ?? 0
    }

    func check(_ text: String, file: String, workstream: String?, expect: ([NexusTask]) -> Bool, count: Int) throws {
        let parsed: TaskFile.Parsed
        do { parsed = try TaskFile.parse(text, file: file, workstream: workstream) } catch { throw Failure.wouldBreak("\(error)") }
        guard parsed.tasks.count == count else { throw Failure.wouldBreak("\(parsed.tasks.count) tasks instead of \(count)") }
        guard expect(parsed.tasks) else { throw Failure.wouldBreak("the task went missing") }
    }
}
