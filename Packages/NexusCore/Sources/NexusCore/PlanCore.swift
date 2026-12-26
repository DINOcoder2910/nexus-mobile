import Foundation
import NexusRust

/// A snapshot's planning, answered by the laptop's own rules in the shared Rust core (nexus `core/src/planview.rs` and `dayorder.rs`,
/// through `core/ffi/src/plan.rs`): Today, the week, what slipped, key dates, the Tasks lenses. There is no Swift copy of them.
/// Planning, TodayPlan, WeekPlan and TaskLenses ask here and turn the answers into tasks.
///
/// The core names a task by where it is written, `file#line`, so one without an id is found too.
final class PlanCore: @unchecked Sendable {
    let index: PlanIndex
    private let lock = NSLock()
    /// where each task is written -> its id in the snapshot
    private var ids: [String: String]?

    init(_ index: PlanIndex, ids: [String: String]? = nil) { self.index = index; self.ids = ids }

    static func at(_ file: String, _ line: Int) -> String { file + "#" + String(line) }

    /// The snapshot's tasks at these places, in their order (one the snapshot left out, an id used twice, is not there).
    func tasks(_ at: [String], in s: Snapshot) -> [NexusTask] {
        if at.isEmpty { return [] }
        let ids = places(s)
        return at.compactMap { ids[$0].flatMap { s.tasks[$0] } }
    }
    func task(_ at: String?, in s: Snapshot) -> NexusTask? { at.flatMap { places(s)[$0] }.flatMap { s.tasks[$0] } }

    private func places(_ s: Snapshot) -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let ids { return ids }
        var made: [String: String] = [:]
        made.reserveCapacity(s.order.count)
        for id in s.order { if let t = s.tasks[id], let n = t.line { made[PlanCore.at(t.file, n)] = id } }
        ids = made
        return made
    }

    static func spans(_ l: [TodayPlan.Span]) -> [PlanSpan] { l.map { PlanSpan(start: UInt32(clamping: $0.start), end: UInt32(clamping: $0.end)) } }
    static func span(_ s: PlanSpan) -> TodayPlan.Span { TodayPlan.Span(Int(s.start), Int(s.end)) }

    // MARK: a snapshot made in code

    /// The index of a snapshot no files stand behind (the parts gallery, tests), or one changed after it was read: its tasks written
    /// out as the files would have them, so the same rules answer.
    convenience init(madeFrom s: Snapshot) {
        var files: [String: String] = ["nexus.yaml": "nexus: 2\n"]
        var ids: [String: String] = [:]
        func say(_ v: String) -> String { JSONValue.string(v).text }
        func list(_ v: [String]) -> String { "[" + v.map(say).joined(separator: ", ") + "]" }
        func manifest(_ folder: String, id: String, name: String, status: String) {
            files[folder + "/workstream.yaml"] = "id: \(say(id))\nname: \(say(name))\nstatus: \(say(status))\n"
        }
        for g in s.groups { files[g.id + "/group.yaml"] = "label: \(say(g.label))\norder: \(g.order)\n" }
        for w in s.workstreams.values { manifest(w.folder, id: w.id, name: w.name, status: w.status) }
        func file(_ t: NexusTask) -> String {
            guard let w = t.workstream else { return "inbox.yaml" }
            if let ws = s.workstreams[w] { return ws.tasksFile }
            // a subject the snapshot doesn't have still counts as an active one
            let parts = t.file.split(separator: "/")
            let folder = parts.count == 3 && parts[2] == "tasks.yaml" ? parts[0] + "/" + parts[1] : "made/" + w
            manifest(folder, id: w, name: w, status: "active")
            return folder + "/tasks.yaml"
        }
        var under: [String: [NexusTask]] = [:], tops: [NexusTask] = []
        let known = Set(s.order)
        for t in s.order.compactMap({ s.tasks[$0] }) {
            if let p = t.parent, known.contains(p) { under[p, default: []].append(t) } else { tops.append(t) }
        }
        var lines: [String: [String]] = [:]
        func write(_ t: NexusTask, to file: String, indent: String) {
            var out = lines[file] ?? ["tasks:"]
            let more = indent + "  "
            ids[PlanCore.at(file, out.count + 1)] = t.id
            out.append(indent + "- title: " + say(t.title))
            if t.hasId { out.append(more + "id: " + say(t.id)) }
            if t.done { out.append(more + "done: " + (t.doneOn.map(say) ?? "true")) }
            if let d = t.due { out.append(more + "due: " + say(d)) }
            if t.key { out.append(more + "key: true") }
            if !t.plan.isEmpty { out.append(more + "plan: " + list(t.plan.map(\.raw))) }
            if let e = t.est { out.append(more + "est: " + say(e)) }
            if let w = t.waitingOn {
                out.append(more + "waiting: {on: " + say(w) + (t.waitingSince.map { ", since: " + say($0) } ?? "") + "}")
            }
            if let e = t.every {
                out.append(more + "every: {freq: " + say(e.freq) + (e.on.isEmpty ? "" : ", on: " + say(e.on.joined(separator: ", ")))
                    + (e.until.map { ", until: " + say($0) } ?? "") + "}")
            } else if let e = t.everyRaw { out.append(more + "every: " + say(e)) }
            if !t.tickedDays.isEmpty { out.append(more + "ticked: " + list(t.tickedDays)) }
            if t.ownSomeday || t.someday { out.append(more + "someday: true") }
            if let v = t.sometime { out.append(more + "sometime: " + say(v)) }
            if !t.also.isEmpty { out.append(more + "also: " + list(t.also)) }
            if !t.tags.isEmpty { out.append(more + "tags: " + list(t.tags)) }
            if let a = t.added { out.append(more + "added: " + say(a)) }
            let kids = under[t.id] ?? []
            if !kids.isEmpty { out.append(more + "subtasks:") }
            lines[file] = out
            for k in kids { write(k, to: file, indent: more + "  ") }
        }
        for t in tops { write(t, to: file(t), indent: "  ") }
        for (f, l) in lines { files[f] = l.joined(separator: "\n") + "\n" }
        self.init(PlanIndex(files: PlanKeeper.inOrder(files.keys).map { PlanFile(path: $0, text: files[$0]) }), ids: ids)
    }
}

/// Each folder's last index and the files it was made of, so a load hands the core only what changed since (a tick is one file of
/// thirty). The index before it is not touched: a snapshot still on screen answers from its own.
final class PlanKeeper: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String: (files: [String: Data], index: PlanIndex)] = [:]

    func index(_ folder: String, _ files: [String: Data]) -> PlanIndex {
        lock.lock()
        let was = kept[folder]
        lock.unlock()
        func text(_ d: Data) -> String { String(decoding: d, as: UTF8.self) }
        let made: PlanIndex
        if let was, files.keys.allSatisfy({ was.files[$0] != nil }) {
            var changed: [PlanFile] = []
            for (path, old) in was.files {
                guard let new = files[path] else { changed.append(PlanFile(path: path, text: nil)); continue }
                if new != old { changed.append(PlanFile(path: path, text: text(new))) }
            }
            if changed.isEmpty { return was.index }
            made = was.index.changed(files: changed)
        } else {
            // the first time, or a new file: read afresh, so it has its place in the file order
            made = PlanIndex(files: PlanKeeper.inOrder(files.keys).map { PlanFile(path: $0, text: files[$0].map(text)) })
        }
        lock.lock(); defer { lock.unlock() }
        kept[folder] = (files, made)
        return made
    }

    /// Folder by folder, by name, as the laptop walks a data folder: what file order means where two tasks are otherwise the same.
    static func inOrder<S: Sequence>(_ paths: S) -> [String] where S.Element == String {
        paths.map { (parts: $0.split(separator: "/").map { Array($0.utf8) }, path: $0) }
            .sorted { a, b in
                for (x, y) in zip(a.parts, b.parts) where x != y { return x.lexicographicallyPrecedes(y) }
                return a.parts.count < b.parts.count
            }.map(\.path)
    }
}
