import Foundation
import Yams
import NexusRust

/// Reads a `tasks.yaml` / `inbox.yaml` (and the small `*.yaml` settings files) into plain values. Reading never writes.
public enum TaskFile {
    public struct Parsed {
        /// Every task, depth first, in file order.
        public var tasks: [NexusTask]
        public var top: [String]
    }

    public enum Failure: Error, CustomStringConvertible {
        case yaml(String)
        case shape(String)
        public var description: String {
            switch self {
            case .yaml(let m): return m
            case .shape(let m): return m
            }
        }
    }

    /// Reads a task list as the laptop reads it: the shared Rust core's `parse_container` (nexus core/src/container.rs, through
    /// `tasksRead`), the same reader the laptop's Today, Planner and Tasks use, so both devices see the same tasks in the same
    /// file (stage 4 of moving the iPad's logic onto the core, Dec 5 2026). The task's fields are the core's; `ticked`, `source` and
    /// the repeat's words come from the task as written (`raw`).
    public static func parse(_ text: String, file: String, workstream: String?) throws -> Parsed {
        guard let v = try? JSONValue.parse(tasksRead(text: text, path: file)) else { throw Failure.yaml("does not parse") }
        if v["ok"]?.bool != true {
            let message = v["error"]?["message"]?.string ?? "does not parse"
            if message.contains("must be a mapping") { throw Failure.shape("not a task list (expected tasks:)") }
            throw Failure.yaml(message)
        }
        for w in v["warnings"]?.array ?? [] where (w["message"]?.string ?? "").contains("must be a list") {
            throw Failure.shape("tasks: is not a list")
        }
        var out: [NexusTask] = []
        var missing = 0
        func walk(_ items: [JSONValue], parent: NexusTask?, depth: Int) -> [String] {
            var ids: [String] = []
            for c in items {
                let raw = c["raw"] ?? .object([])
                let rawId = word(c["id"])
                let hasId = !(rawId ?? "").isEmpty
                missing += hasId ? 0 : 1
                let id = hasId ? rawId! : "?\(file)#\(missing)"
                var t = NexusTask(id: id, hasId: hasId, title: word(c["title"]) ?? "", file: file, workstream: workstream)
                t.depth = depth
                t.parent = parent?.id
                t.done = c["done"]?.bool == true
                t.doneOn = word(c["doneOn"]).flatMap { Days.isIso($0) ? $0 : nil }
                if let d = word(c["due"]), Days.isIso(String(d.prefix(10))) { t.due = String(d.prefix(10)) }
                t.key = c["key"]?.bool == true
                t.plan = strings(c["plan"]).compactMap(PlanEntry.init)
                t.est = word(c["est"])
                if let w = c["waiting"], w.object != nil {
                    // a waiting with no one named keeps the words written (the laptop shows it as waiting either way)
                    let said = raw["waiting"].flatMap { word($0) }.flatMap { Days.isIso($0) ? nil : $0 }
                    t.waitingOn = word(w["on"]) ?? said ?? ""
                    t.waitingSince = word(w["since"])
                }
                if let e = raw["every"], c["every"]?.object != nil { (t.every, t.everyRaw) = repeatOf(e) }
                t.tickedDays = list(raw["ticked"]).filter(Days.isIso)
                t.ownSomeday = c["ownSomeday"]?.bool == true
                t.someday = c["someday"]?.bool == true || (parent?.someday ?? false)
                t.tags = strings(c["tags"])
                // a week or a month instead of a day, kept by the core as an extra key (Sometime.swift)
                t.sometime = raw["sometime"].flatMap { word($0) }.flatMap { Sometime.read($0) == nil ? nil : $0 }
                // someone to ask it when you next meet them (AskNext.swift)
                t.ask = word(raw["ask"]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty || $0 == "null" ? nil : $0 }
                // its other places (an extra key the core keeps): ids as written, never its own
                t.also = list(raw["also"]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != workstream }
                t.note = word(c["note"])
                t.email = word(c["email"])
                if let s = raw["source"], s.object != nil {
                    t.sourceURL = word(s["url"])
                    t.sourceLabel = word(s["label"])
                }
                t.added = word(c["added"])
                // a school's decision step (`step: loci`), read from the task's own keys as the core kept them
                t.step = word(raw["step"])
                // who added it, when a Claude did (ClaudeAsks.swift)
                t.by = word(raw["by"]).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
                t.remind = remindEntries(raw["remind"])
                if let e = raw["event"], e.object != nil, let day = word(e["day"]), Days.isIso(day) {
                    t.event = TaskEventLink(id: word(e["id"]), title: word(e["title"]) ?? "", day: day, start: word(e["start"]))
                }
                t.board = word(raw["board"]).flatMap { $0.hasSuffix(".board") && !$0.contains("..") ? $0 : nil }
                t.order = out.count
                let index = out.count
                out.append(t)
                if let subs = c["subtasks"]?.array, !subs.isEmpty {
                    out[index].children = walk(subs, parent: out[index], depth: depth + 1)
                }
                ids.append(id)
            }
            return ids
        }
        let top = walk(v["tasks"]?.array ?? [], parent: nil, depth: 0)
        return Parsed(tasks: out, top: top)
    }

    /// A value the core read, as the words written: a string as it is, a number or yes/no as YAML writes it, null as nil.
    static func word(_ v: JSONValue?) -> String? {
        guard let v else { return nil }
        switch v {
        case .string(let s): return s
        case .number(let n): return JSONValue.format(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    /// A list the core read (each item's words).
    static func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap { word($0) } }

    /// A list as written: a YAML list, or one line of words split at commas.
    static func list(_ v: JSONValue?) -> [String] {
        guard let v else { return [] }
        if let a = v.array { return a.compactMap { word($0) } }
        if let s = word(v), !s.isEmpty {
            return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    /// The repeat as written (`every:`): its rule and its words.
    static func repeatOf(_ v: JSONValue) -> (Repeat?, String?) {
        if v.object != nil {
            let freq = word(v["freq"]) ?? ""
            let on = list(v["on"])
            let until = word(v["until"])
            let from = word(v["from"])
            var parts: [String] = []
            if !freq.isEmpty { parts.append(freq) }
            if !on.isEmpty { parts.append("on " + on.joined(separator: ", ")) }
            if let until { parts.append("until " + until) }
            return (Repeat(freq: freq.lowercased(), on: on, until: until, from: from), parts.joined(separator: " "))
        }
        guard let s = word(v) else { return (nil, nil) }
        // "week on fri until 2026-11-30", "day", "weekdays", "month until 2027-06-01" (a longer one has no day in words, as the core reads it)
        var freq = s, on: [String] = [], until: String?
        if let r = freq.range(of: " until ") { until = String(freq[r.upperBound...]).trimmingCharacters(in: .whitespaces); freq = String(freq[..<r.lowerBound]) }
        if let r = freq.range(of: " on "), !Repeat.isLong(String(freq[..<r.lowerBound])) {
            on = freq[r.upperBound...].split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
            freq = String(freq[..<r.lowerBound])
        }
        return (Repeat(freq: freq.trimmingCharacters(in: .whitespaces).lowercased(), on: on, until: until), s)
    }

    /// A small settings file (`nexus.yaml`, `group.yaml`, `workstream.yaml`) as key -> node.
    public static func settings(_ text: String) throws -> [String: Node] {
        let node: Node?
        do { node = try Yams.compose(yaml: text) } catch { throw Failure.yaml(yamlMessage(error)) }
        guard let map = node?.mapping else { return [:] }
        var out: [String: Node] = [:]
        for (k, v) in map { if let key = k.scalar?.string { out[key] = v } }
        return out
    }

    // MARK: helpers

    static func value(_ m: Node.Mapping, _ key: String) -> Node? {
        for (k, v) in m where k.scalar?.string == key { return v }
        return nil
    }

    public static func string(_ n: Node?) -> String? {
        guard let s = n?.scalar else { return nil }
        if s.string == "~" || (s.string == "null" && s.style == .plain) { return nil }
        return s.string
    }

    public static func truthy(_ n: Node?) -> Bool {
        guard let s = string(n)?.lowercased() else { return false }
        return ["true", "yes", "on", "y"].contains(s)
    }

    /// `remind:` as a list or one value, only the well-formed "YYYY-MM-DD HH:MM" entries (as the laptop's notify.rs reads it)
    static func remindEntries(_ n: Node?) -> [String] {
        var raw: [String] = []
        if let seq = n?.sequence { raw = seq.compactMap { string($0) } } else if let one = string(n) { raw = [one] }
        return remindEntries(raw)
    }

    /// `remind:` as the core read it (a list or one value)
    static func remindEntries(_ v: JSONValue?) -> [String] {
        if let a = v?.array { return remindEntries(a.compactMap { word($0) }) }
        return remindEntries(word(v).map { [$0] } ?? [])
    }

    static func remindEntries(_ raw: [String]) -> [String] {
        var out: [String] = []
        for r in raw {
            let e: String = r.trimmingCharacters(in: .whitespaces)
            let ok: Bool = Reminders.remindAt(e) != nil
            if ok { out.append(e) }
        }
        return out
    }

    public static func list(_ n: Node?) -> [String] {
        guard let n else { return [] }
        if let seq = n.sequence { return seq.compactMap { string($0) } }
        if let s = string(n), !s.isEmpty {
            return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return []
    }

    static func yamlMessage(_ error: Error) -> String {
        let text = "\(error)"
        return text.split(separator: "\n").first.map(String.init) ?? text
    }
}
