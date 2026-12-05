import Foundation
import NexusRust

/// Line-level edits on a task file, the same contract as the laptop's `container.js` + `yamlpatch.js`: an edit changes only the lines
/// it must, so comments, order and formatting survive, and the laptop sees a one-line diff. Every edit is checked by parsing the result
/// (`TaskEditor`), and a file that would not parse is never written.
public enum YamlEdit {
    public enum Failure: Error, CustomStringConvertible {
        case notFound(String)
        case badFile(String)
        public var description: String {
            switch self {
            case .notFound(let id): return "Task \(id) is not in the file any more"
            case .badFile(let m): return m
            }
        }
    }

    /// The order the laptop writes a task's fields in. Keys the user added go last.
    public static let fieldOrder = ["id", "title", "done", "due", "key", "plan", "est", "waiting", "every", "someday", "tags", "email", "note", "added", "subtasks"]
    static func rank(_ key: String) -> Int { fieldOrder.firstIndex(of: key) ?? 100 }

    struct Key { var name: String; var start: Int; var end: Int }
    struct Block {
        var item: Int          // the "- " line
        var dashIndent: Int
        var fieldIndent: Int
        var end: Int           // exclusive, trailing blank lines left out
        var keys: [Key]
    }

    // MARK: lines

    static func split(_ text: String) -> (lines: [String], trailingNewline: Bool) {
        var lines = text.components(separatedBy: "\n")
        let trailing = text.hasSuffix("\n")
        if trailing { lines.removeLast() }
        return (lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }, trailing)
    }

    static func join(_ lines: [String], _ trailing: Bool) -> String {
        lines.joined(separator: "\n") + (trailing || lines.isEmpty ? "\n" : "")
    }

    static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
    static func isBlank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).isEmpty }
    static func isComment(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("#") }

    /// The key at the start of `s` ("title: x" -> "title"), or nil.
    static func keyName(_ s: Substring) -> String? {
        var name = ""
        for c in s {
            if c == ":" { return name.isEmpty ? nil : name }
            if c.isLetter || c.isNumber || c == "_" || c == "-" { name.append(c) } else { return nil }
        }
        return nil
    }

    /// For a "- key: value" line: (dash indent, field indent). nil when the line is not a list item.
    static func dash(_ line: String) -> (Int, Int)? {
        let i = indent(line)
        let rest = line.dropFirst(i)
        guard rest.hasPrefix("-"), rest.count >= 2 else { return nil }
        let after = rest.dropFirst()
        guard after.first == " " else { return nil }
        let spaces = after.prefix { $0 == " " }.count
        return (i, i + 1 + spaces)
    }

    static func unquote(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespaces)
        if let hash = v.range(of: " #") { v = String(v[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces) }
        if v.count >= 2, (v.hasPrefix("'") && v.hasSuffix("'")) || (v.hasPrefix("\"") && v.hasSuffix("\"")) { v = String(v.dropFirst().dropLast()) }
        return v
    }

    /// Finds the task with this id, first opening it into block form when it is written on one line as a flow map
    /// ("- {id: aa02, title: Background essay}", as the laptop's files may have it), so its fields can be edited line by line.
    static func findOpening(_ lines: inout [String], id: String) -> Block? {
        if let b = find(lines, id: id) { return b }
        for (n, line) in lines.enumerated() {
            guard let d = dash(line) else { continue }
            let rest = line.dropFirst(d.1).trimmingCharacters(in: .whitespaces)
            guard rest.hasPrefix("{"), rest.hasSuffix("}"), let parts = flowPairs(String(rest.dropFirst().dropLast())),
                  parts.contains(where: { $0.0 == "id" && unquote($0.1) == id }) else { continue }
            let pad = String(repeating: " ", count: d.1)
            let opened = parts.enumerated().map { i, kv in (i == 0 ? String(line.prefix(d.1)) : pad) + kv.0 + ":" + (kv.1.isEmpty ? "" : " " + kv.1) }
            lines.replaceSubrange(n...n, with: opened)
            return find(lines, id: id)
        }
        return nil
    }

    /// "id: aa02, title: 'A, B', plan: [x, y]" -> its (key, raw value) pairs; nil when it is not a plain flow map.
    static func flowPairs(_ body: String) -> [(String, String)]? {
        var parts: [String] = [], cur = "", depth = 0, quote: Character? = nil
        for c in body {
            if let q = quote { cur.append(c); if c == q { quote = nil }; continue }
            switch c {
            case "'", "\"": quote = c; cur.append(c)
            case "[", "{": depth += 1; cur.append(c)
            case "]", "}": depth -= 1; cur.append(c)
            case "," where depth == 0: parts.append(cur); cur = ""
            default: cur.append(c)
            }
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(cur) }
        var out: [(String, String)] = []
        for p in parts {
            let t = p.trimmingCharacters(in: .whitespaces)
            guard let key = keyName(Substring(t)) else { return nil }
            out.append((key, String(t.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)))
        }
        return out.isEmpty ? nil : out
    }

    /// Finds the task with this id.
    static func find(_ lines: [String], id: String) -> Block? {
        for (n, line) in lines.enumerated() {
            let i = indent(line)
            var rest = line.dropFirst(i)
            var item = n, dashIndent = -1, fieldIndent = i
            if let d = dash(line) {
                dashIndent = d.0; fieldIndent = d.1
                rest = line.dropFirst(d.1)
            }
            guard keyName(rest) == "id" else { continue }
            guard unquote(String(rest.dropFirst(3))) == id else { continue }
            if dashIndent < 0 {
                // the id is not the first key: walk up to this item's "- " line
                var m = n - 1
                var found = false
                while m >= 0 {
                    let l = lines[m]
                    if !isBlank(l), !isComment(l) {
                        if let d = dash(l), d.1 == fieldIndent { item = m; dashIndent = d.0; found = true; break }
                        if indent(l) < fieldIndent { break }
                    }
                    m -= 1
                }
                if !found { continue }
            }
            return block(lines, item: item, dashIndent: dashIndent, fieldIndent: fieldIndent)
        }
        return nil
    }

    static func block(_ lines: [String], item: Int, dashIndent: Int, fieldIndent: Int) -> Block {
        var end = item + 1
        while end < lines.count {
            let l = lines[end]
            if !isBlank(l) && indent(l) < fieldIndent { break }
            end += 1
        }
        while end > item + 1, isBlank(lines[end - 1]) || (isComment(lines[end - 1]) && indent(lines[end - 1]) <= fieldIndent) { end -= 1 }
        var keys: [Key] = []
        if let k = keyName(lines[item].dropFirst(fieldIndent)) { keys.append(Key(name: k, start: item, end: item + 1)) }
        for n in (item + 1)..<max(end, item + 1) {
            let l = lines[n]
            if indent(l) == fieldIndent, !isComment(l), let k = keyName(l.dropFirst(fieldIndent)) {
                keys.append(Key(name: k, start: n, end: n + 1))
            }
        }
        for i in keys.indices {
            var e = i + 1 < keys.count ? keys[i + 1].start : end
            while e > keys[i].start + 1, isBlank(lines[e - 1]) { e -= 1 }
            keys[i].end = e
        }
        return Block(item: item, dashIndent: dashIndent, fieldIndent: fieldIndent, end: end, keys: keys)
    }

    // MARK: values

    static let reserved: Set<String> = ["true", "false", "null", "yes", "no", "on", "off", "y", "n", "~"]

    /// A string as a YAML scalar, quoted only when it must be (the laptop's "safe quoting").
    public static func scalar(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "\n", with: " ")
        let needs = t.isEmpty || t != t.trimmingCharacters(in: .whitespaces) || t.contains(": ") || t.contains(" #") || t.hasSuffix(":")
            || "-?:,[]{}#&*!|>'\"%@`".contains(t.first!) || reserved.contains(t.lowercased())
            || Double(t) != nil || Days.isIso(t) || t.hasPrefix("0x")
        return needs ? "'" + t.replacingOccurrences(of: "'", with: "''") + "'" : t
    }

    /// A flow list: "[2026-10-27, 2026-10-29 14:00]"
    public static func flow(_ items: [String]) -> String {
        "[" + items.map { item in
            let special = item.contains(",") || item.contains("[") || item.contains("]") || item.contains("{") || item.contains("}") || item.contains(": ") || item.contains(" #")
            return special || item.isEmpty ? "'" + item.replacingOccurrences(of: "'", with: "''") + "'" : item
        }.joined(separator: ", ") + "]"
    }

    // MARK: edits

    /// One edit made by the laptop's core (nexus `core/src/ops.rs` through `tasksEdit`), so the iPad changes a file's lines exactly as
    /// the laptop would. nil when the core can't make it (the Swift edit below then does); a task that isn't there throws.
    static func core(_ text: String, _ op: JSONValue) throws -> String? {
        guard let r = RustCore.json(tasksEdit(text: text, ops: JSONValue.array([op]).text, fp: nil, today: nil, used: nil)) else { return nil }
        if r["ok"]?.bool == true { return r["text"]?.string }
        if r["code"]?.string == "missing" { throw Failure.notFound(op["id"]?.string ?? op["parentId"]?.string ?? "") }
        return nil
    }

    /// A value already written as YAML (a scalar, a flow list or map), read the way the core reads it. nil for a multi-line value.
    static func coreValue(_ yaml: String) -> JSONValue? {
        guard !yaml.contains("\n"), !yaml.isEmpty else { return nil }
        return RustCore.json(tasksRead(text: "tasks:\n  - v: \(yaml)\n", path: "v.yaml"))?["all"]?.array?.first?["raw"]?["v"]
    }

    /// Sets a task's own field to a value already written as YAML (a scalar, a flow list or map), or removes it (`nil`).
    public static func setField(_ text: String, id: String, key: String, yaml value: String?) throws -> String {
        let v: JSONValue? = value == nil ? .null : coreValue(value!)
        if let v, let out = try core(text, .object([("op", .string("setField")), ("id", .string(id)), ("key", .string(key)), ("value", v)])) {
            return out
        }
        var (lines, trailing) = split(text)
        guard let b = findOpening(&lines, id: id) else { throw Failure.notFound(id) }
        let pad = String(repeating: " ", count: b.fieldIndent)
        let dashPrefix = String(lines[b.item].prefix(b.fieldIndent))
        if let k = b.keys.first(where: { $0.name == key }) {
            if let value {
                let line = (k.start == b.item ? dashPrefix : pad) + "\(key): \(value)"
                lines.replaceSubrange(k.start..<k.end, with: [line])
            } else if k.start == b.item {
                // removing the first key: the next key moves up onto the "- " line
                guard let next = b.keys.dropFirst().first else { throw Failure.badFile("can't remove the only field of a task") }
                var replacement = Array(lines[next.start..<b.end])
                replacement[0] = dashPrefix + replacement[0].dropFirst(b.fieldIndent)
                lines.replaceSubrange(b.item..<b.end, with: replacement)
            } else {
                lines.removeSubrange(k.start..<k.end)
            }
        } else if let value {
            lines = insertField(lines, b, key: key, valueLines: ["\(key): \(value)"])
        }
        return join(lines, trailing)
    }

    /// Inserts a field (one or more lines, written relative to the field indent) at its place in the field order.
    static func insertField(_ lines: [String], _ b: Block, key: String, valueLines: [String]) -> [String] {
        var lines = lines
        let pad = String(repeating: " ", count: b.fieldIndent)
        let dashPrefix = String(lines[b.item].prefix(b.fieldIndent))
        let padded = valueLines.map { pad + $0 }
        if let after = b.keys.first(where: { rank($0.name) > rank(key) }) {
            if after.start == b.item {
                var first = padded
                first[0] = dashPrefix + valueLines[0]
                lines[b.item] = pad + lines[b.item].dropFirst(b.fieldIndent)
                lines.insert(contentsOf: first, at: b.item)
            } else {
                lines.insert(contentsOf: padded, at: after.start)
            }
        } else {
            let at = b.keys.last?.end ?? b.end
            lines.insert(contentsOf: padded, at: at)
        }
        return lines
    }

    /// Adds a task at the end of the file's `tasks:` list, or of `parent`'s subtasks. `fields` are (key, YAML value) after id and title.
    public static func addTask(_ text: String, id: String, title: String, fields: [(String, String)] = [], parent: String? = nil) throws -> String {
        let values = fields.compactMap { f in coreValue(f.1).map { (f.0, $0) } }
        if values.count == fields.count {
            let spec: [(String, JSONValue)] = [("id", .string(id)), ("title", .string(title))] + values
            var op: [(String, JSONValue)] = [("op", .string("addTask")), ("spec", .object(spec))]
            if let parent { op.append(("parentId", .string(parent))) }
            if let out = try core(text, .object(op)) { return out }
        }
        var (lines, trailing) = split(text)
        let body = ["id: \(id)", "title: \(scalar(title))"] + fields.sorted { rank($0.0) < rank($1.0) }.map { "\($0.0): \($0.1)" }
        func item(_ dashIndent: Int) -> [String] {
            let pad = String(repeating: " ", count: dashIndent)
            return body.enumerated().map { $0.offset == 0 ? pad + "- " + $0.element : pad + "  " + $0.element }
        }
        let hadList = parent != nil || lines.contains { $0.hasPrefix("tasks:") }
        try insert(&lines, item: item, parent: parent, before: nil)
        return join(lines, trailing || !hadList)
    }

    /// Puts an item (its lines for a "- " at a given indent) into `parent`'s subtasks (nil: the file's `tasks:` list), before the
    /// sibling `before`, or at the end of the list when that is nil.
    static func insert(_ lines: inout [String], item: (Int) -> [String], parent: String?, before: String?) throws {
        if let before {
            guard let b = findOpening(&lines, id: before) else { throw Failure.notFound(before) }
            lines.insert(contentsOf: item(b.dashIndent), at: b.item)
            return
        }
        if let parent {
            guard let b = findOpening(&lines, id: parent) else { throw Failure.notFound(parent) }
            if let k = b.keys.first(where: { $0.name == "subtasks" }) {
                let inline = lines[k.start].dropFirst(b.fieldIndent).dropFirst("subtasks:".count).trimmingCharacters(in: .whitespaces)
                if inline == "[]" || (inline.isEmpty && k.end == k.start + 1) {
                    let keyPrefix = k.start == b.item ? String(lines[b.item].prefix(b.fieldIndent)) : String(repeating: " ", count: b.fieldIndent)
                    lines.replaceSubrange(k.start..<k.end, with: [keyPrefix + "subtasks:"] + item(b.fieldIndent + 2))
                } else {
                    let childIndent = (k.start + 1..<k.end).compactMap { dash(lines[$0]) }.first?.0 ?? b.fieldIndent + 2
                    lines.insert(contentsOf: item(childIndent), at: k.end)
                }
            } else {
                let child = item(b.fieldIndent + 2).map { String($0.dropFirst(b.fieldIndent)) }
                lines = insertField(lines, b, key: "subtasks", valueLines: ["subtasks:"] + child)
            }
            return
        }
        guard let t = lines.firstIndex(where: { $0.hasPrefix("tasks:") }) else {
            // no list yet: a fresh file
            let prefix = lines.isEmpty || lines.allSatisfy(isBlank) ? [] : lines + [""]
            lines = prefix + ["tasks:"] + item(2)
            return
        }
        let inline = lines[t].dropFirst("tasks:".count).trimmingCharacters(in: .whitespaces)
        var end = t + 1
        while end < lines.count, isBlank(lines[end]) || isComment(lines[end]) || indent(lines[end]) > 0 || lines[end].hasPrefix("- ") { end += 1 }
        while end > t + 1, isBlank(lines[end - 1]) { end -= 1 }
        if inline == "[]" || (inline.isEmpty && end == t + 1) {
            lines.replaceSubrange(t..<end, with: ["tasks:"] + item(2))
        } else {
            let dashIndent = (t + 1..<end).compactMap { dash(lines[$0]) }.first?.0 ?? 2
            lines.insert(contentsOf: item(dashIndent), at: end)
        }
    }

    /// Puts a task's lines (as `removeTask` gave them, its "- " at `from`) under `parent` (nil: the top-level list), before the
    /// sibling `before` (nil: at the end).
    public static func placeTask(_ text: String, lines item: [String], from: Int, parent: String?, before: String?) throws -> String {
        var (lines, trailing) = split(text)
        let fresh = parent == nil && before == nil && !lines.contains { $0.hasPrefix("tasks:") }
        try insert(&lines, item: { d in item.map { l in isBlank(l) ? l : String(repeating: " ", count: d) + String(l.dropFirst(min(from, indent(l)))) } },
                   parent: parent, before: before)
        return join(lines, trailing || fresh)
    }

    /// Takes a task, with everything under it, out of a text. Returns the text after, the task's lines as they were, and the indent
    /// of its "- ". A list it leaves empty is written `tasks: []`, and an emptied `subtasks:` goes.
    public static func removeTask(_ text: String, id: String) throws -> (text: String, lines: [String], dashIndent: Int) {
        var (lines, trailing) = split(text)
        guard let b = findOpening(&lines, id: id) else { throw Failure.notFound(id) }
        let cut = Array(lines[b.item..<b.end])
        lines.removeSubrange(b.item..<b.end)
        var next = b.item
        while next < lines.count, isBlank(lines[next]) || isComment(lines[next]) { next += 1 }
        let sibling = next < lines.count && dash(lines[next])?.0 == b.dashIndent
        var k = b.item - 1
        while k >= 0, isBlank(lines[k]) || isComment(lines[k]) { k -= 1 }
        if !sibling, k >= 0 {
            let key = lines[k]
            var rest = key.dropFirst(indent(key))
            let dashed = rest.hasPrefix("- ")
            if dashed { rest = rest.dropFirst(2).drop { $0 == " " } }
            let name = rest.trimmingCharacters(in: .whitespaces)
            if name == "tasks:" {
                lines[k] = key + " []"
                lines.removeSubrange((k + 1)..<b.item)
            } else if name == "subtasks:" {
                if dashed { lines[k] = key + " []" } else { lines.remove(at: k) }
            }
        }
        return (join(lines, trailing), cut, b.dashIndent)
    }

    /// Puts a task's lines (as `removeTask` gave them, its "- " at `from`) at the end of a text's top-level list.
    public static func appendTask(_ text: String, lines item: [String], from: Int) -> String {
        var (lines, trailing) = split(text)
        func at(_ dashIndent: Int) -> [String] {
            item.map { l in isBlank(l) ? l : String(repeating: " ", count: dashIndent) + String(l.dropFirst(min(from, indent(l)))) }
        }
        guard let t = lines.firstIndex(where: { $0.hasPrefix("tasks:") }) else {
            let prefix = lines.isEmpty || lines.allSatisfy(isBlank) ? [] : lines + [""]
            return join(prefix + ["tasks:"] + at(2), true)
        }
        let inline = lines[t].dropFirst("tasks:".count).trimmingCharacters(in: .whitespaces)
        var end = t + 1
        while end < lines.count, isBlank(lines[end]) || isComment(lines[end]) || indent(lines[end]) > 0 || lines[end].hasPrefix("- ") { end += 1 }
        while end > t + 1, isBlank(lines[end - 1]) { end -= 1 }
        if inline == "[]" || (inline.isEmpty && end == t + 1) {
            lines.replaceSubrange(t..<end, with: ["tasks:"] + at(2))
        } else {
            let dashIndent = (t + 1..<end).compactMap { dash(lines[$0]) }.first?.0 ?? 2
            lines.insert(contentsOf: at(dashIndent), at: end)
        }
        return join(lines, trailing)
    }

    /// Every id used in a text (to keep new ids unique within a file even before the index knows them).
    public static func ids(_ text: String) -> Set<String> {
        var out = Set<String>()
        for line in split(text).lines {
            var rest = line.dropFirst(indent(line))
            if rest.hasPrefix("- ") { rest = rest.dropFirst(2).drop { $0 == " " } }
            if keyName(rest) == "id" { out.insert(unquote(String(rest.dropFirst(3)))) }
        }
        return out
    }
}

/// Short task ids like the laptop's (`ids.js`): 4 characters, a letter first, no look-alikes.
public enum TaskIds {
    static let first = Array("abcdefghjkmnpqrstuvwxyz")
    static let rest = Array("abcdefghjkmnpqrstuvwxyz23456789")
    static let reserved: Set<String> = ["true", "false", "null", "yes", "no", "on", "off", "none"]

    public static func new(taken: Set<String>) -> String {
        var tries = 0
        while true {
            let len = 4 + tries / 50
            var id = String(first.randomElement()!)
            for _ in 1..<len { id.append(rest.randomElement()!) }
            if !taken.contains(id) && !reserved.contains(id) { return id }
            tries += 1
        }
    }
}
