import Foundation

/// Claude's answers with Nexus parts (the laptop's desktop/src/claude/partslang.ts, Dec 15 2026): a reply may hold ```ui blocks in a
/// small piece of OpenUI Lang (`root = Stack([a, b])`, one statement a line, positional arguments, names used before they are
/// written), drawn as tables, charts, numbers, task rows and buttons (ClaudePartsView) while Claude is still writing. The shared
/// cases (nexus dev/shared/parts/cases.json, Fixtures/shared/parts) hold both apps to the same reading.
public enum ClaudeParts {
    public indirect enum Val: Equatable, Sendable {
        case str(String), num(Double), bool(Bool), null
        case list([Val])
        case part(Part)
    }
    public struct Part: Equatable, Sendable {
        public let name: String
        public let args: [Val]
        public init(name: String, args: [Val]) { self.name = name; self.args = args }
        /// an argument by its name in the library's order; `.null` when it isn't there
        public func arg(_ n: String) -> Val {
            guard let spec = ClaudeParts.library[name], let i = spec.firstIndex(where: { $0.replacingOccurrences(of: "?", with: "") == n }), i < args.count else { return .null }
            return args[i]
        }
    }
    public enum Segment: Equatable, Sendable {
        case text(String)
        case ui(src: String, done: Bool)
    }

    /// the parts Claude may use, each with its arguments in order (`?` optional): the laptop's LIBRARY
    public static let library: [String: [String]] = [
        "Stack": ["children"],
        "Row": ["children"],
        "Heading": ["text"],
        "Text": ["text"],
        "Table": ["columns", "rows"],
        "Chart": ["kind", "labels", "series"],
        "Series": ["name", "values"],
        "Stat": ["label", "value", "note?"],
        "Progress": ["label", "value", "max"],
        "Tasks": ["items"],
        "Task": ["title", "id?", "due?"],
        "Choices": ["options"],
        "Open": ["label", "target"],
    ]

    /// What the chat's Claude is told when Settings › Claude chat › Answers with Nexus parts is on (the laptop's chat.rs PARTS).
    public static let prompt = """
    ## Answering with Nexus's parts

    Your reply is shown in Nexus's Claude chat. Write in words as usual. When a table, a chart, a few numbers, a list of the user's tasks or a choice between a few answers would read better than sentences, put it in a fenced block with the language `ui`, written in this small language (one statement a line, a name may be used before the line that defines it, `root` is what is shown):

    ```ui
    root = Stack([h, t])
    h = Heading("This week")
    t = Table(["Subject", "Hours"], [["Chemistry", 4.5], ["Maths", 3]])
    ```

    The parts (arguments in this order, `?` may be left out; strings in double quotes, lists in [ ]):
    - Stack(children), Row(children): parts one under another, or side by side.
    - Heading(text), Text(text): words (Text takes **bold** and *italic*).
    - Table(columns, rows): column names, then rows as lists; numbers as numbers.
    - Chart(kind, labels, series): kind "bar" or "line", the labels along the bottom, a list of Series(name, values).
    - Stat(label, value, note?): one number that matters, e.g. Stat("Done this week", "12", "3 more than last week").
    - Progress(label, value, max): how far along something is.
    - Tasks(items): a list of Task(title, id?, due?) for the user's own tasks: the id is the task's `id:` from its file (pressing the row opens it), due as YYYY-MM-DD.
    - Choices(options): two to five short answers the user can press to send as their reply. Use it when you ask them to pick.
    - Open(label, target): a button that opens a place in Nexus (today, planner, calendar, time, mail).

    Use a block only where it helps; a plain answer stays words. Keep blocks small (a table of at most about 15 rows). Never use a block to change anything: changes still go through your edit tags, which the user accepts. Don't explain the block or show its code; the user sees only the parts.
    """

    // MARK: the reply

    /// a reply cut into its words and its ```ui blocks; a block still being written (no closing fence yet) is `done: false`
    public static func split(_ text: String) -> [Segment] {
        var out: [Segment] = []
        var words = ""
        var lines = text.components(separatedBy: "\n")[...]
        var first = true
        func addWords(_ s: String) { words += s }
        func flush() { if !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(words)) }; words = "" }
        while let line = lines.first {
            lines = lines.dropFirst()
            let lead = first ? "" : "\n"
            first = false
            let t = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            if line.hasPrefix("```ui") && t == "```ui" {
                addWords(lead)
                flush()
                var body: [String] = []
                var done = false
                while let l = lines.first {
                    lines = lines.dropFirst()
                    if l.hasPrefix("```") && l.trimmingCharacters(in: CharacterSet(charactersIn: " \t")) == "```" { done = true; break }
                    body.append(l)
                }
                out.append(.ui(src: body.joined(separator: "\n"), done: done))
                continue
            }
            addWords(lead + line)
        }
        flush()
        return out
    }

    /// a ```ui block as its root part, from what has been written so far (a name not written yet, a part Nexus doesn't have and a
    /// statement still being written are left out); nil when nothing can be drawn
    public static func parse(_ src: String) -> Part? {
        let st = statements(src)
        guard let first = st.first else { return nil }
        var byName: [String: Expr] = [:]
        for s in st { byName[s.name] = s.e }
        let rootE = byName["root"] ?? first.e
        func ev(_ e: Expr, _ depth: Int, _ seen: Set<String>) -> Val? {
            if depth > 40 { return nil }
            switch e {
            case .lit(let v): return v
            case .ref(let n):
                guard let to = byName[n], !seen.contains(n) else { return nil }
                var s = seen; s.insert(n)
                return ev(to, depth + 1, s)
            case .list(let xs): return .list(xs.compactMap { ev($0, depth + 1, seen) })
            case .call(let name, let args):
                guard let spec = library[name] else { return nil }
                let vals: [Val] = spec.indices.map { i in i < args.count ? (ev(args[i], depth + 1, seen) ?? .null) : .null }
                return .part(Part(name: name, args: vals))
            }
        }
        switch ev(rootE, 0, [byName["root"] != nil ? "root" : first.name]) {
        case .part(let p)?: return p
        case .list(let xs)?: return Part(name: "Stack", args: [.list(xs)])
        default: return nil
        }
    }

    /// a reply as plain words (reading aloud, copying): each block's words without its code
    public static func plainWords(_ text: String) -> String {
        split(text).compactMap { s -> String? in
            switch s {
            case .text(let t): let w = t.trimmingCharacters(in: .whitespacesAndNewlines); return w.isEmpty ? nil : w
            case .ui(let src, _): let w = blockWords(src); return w.isEmpty ? nil : w
            }
        }.joined(separator: "\n\n")
    }
    /// one block as plain words (Answers with Nexus parts off)
    public static func blockWords(_ src: String) -> String {
        guard let p = parse(src) else { return "" }
        return words(.part(p)).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    public static func str(_ v: Val) -> String {
        switch v {
        case .str(let s): return s
        case .num(let d): return d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return ""
        }
    }
    public static func list(_ v: Val) -> [Val] {
        switch v { case .list(let xs): return xs; case .null: return []; default: return [v] }
    }
    public static func num(_ v: Val) -> Double? {
        switch v { case .num(let d): return d; case .str(let s): return Double(s.trimmingCharacters(in: .whitespaces)); default: return nil }
    }

    static func words(_ v: Val) -> [String] {
        guard case .part(let p) = v else { if case .list(let xs) = v { return xs.flatMap(words) }; return [] }
        switch p.name {
        case "Heading", "Text": return [str(p.arg("text"))]
        case "Table":
            return [list(p.arg("columns")).map(str).joined(separator: " | ")] + list(p.arg("rows")).map { list($0).map(str).joined(separator: " | ") }
        case "Stat":
            let note = str(p.arg("note"))
            return ["\(str(p.arg("label"))): \(str(p.arg("value")))\(note.isEmpty ? "" : " (\(note))")"]
        case "Progress": return ["\(str(p.arg("label"))): \(str(p.arg("value"))) of \(str(p.arg("max")))"]
        case "Task": return ["- \(str(p.arg("title")))"]
        case "Choices": return [list(p.arg("options")).map(str).joined(separator: " / ")]
        case "Open": return []
        case "Chart":
            let names = list(p.arg("series")).compactMap { x -> String? in if case .part(let s) = x { return str(s.arg("name")) }; return nil }
            return ["\(str(p.arg("kind"))) chart: \(names.joined(separator: ", "))"]
        default: return p.args.flatMap(words)
        }
    }

    // MARK: the language

    enum Tok: Equatable { case name(String), str(String), num(String), sym(Character) }
    indirect enum Expr { case lit(Val), ref(String), list([Expr]), call(String, [Expr]) }

    static func lex(_ src: String) -> [Tok]? {
        let c = Array(src)
        var toks: [Tok] = []
        var i = 0
        func isNameStart(_ x: Character) -> Bool { x == "_" || x == "$" || (x.isASCII && x.isLetter) }
        func isNameChar(_ x: Character) -> Bool { isNameStart(x) || (x.isASCII && x.isNumber) }
        func isDigit(_ x: Character) -> Bool { x.isASCII && x.isNumber }
        // a digit, or "-" / "." with a digit after it (kept out of one long condition: the Mac's type checker)
        func startsNumber(_ c: [Character], _ i: Int) -> Bool {
            let x: Character = c[i]
            if isDigit(x) { return true }
            guard i + 1 < c.count else { return false }
            let next: Character = c[i + 1]
            if x == "-" { return isDigit(next) || next == "." }
            if x == "." { return isDigit(next) }
            return false
        }
        while i < c.count {
            let x = c[i]
            if x.isWhitespace { i += 1; continue }
            if x == "#" || (x == "/" && i + 1 < c.count && c[i + 1] == "/") { while i < c.count && c[i] != "\n" { i += 1 }; continue }
            if isNameStart(x) { var j = i + 1; while j < c.count && isNameChar(c[j]) { j += 1 }; toks.append(.name(String(c[i..<j]))); i = j; continue }
            if startsNumber(c, i) {
                var j = i + 1
                while j < c.count && (isDigit(c[j]) || c[j] == ".") { j += 1 }
                if j < c.count && (c[j] == "e" || c[j] == "E") {
                    var k = j + 1
                    if k < c.count && (c[k] == "+" || c[k] == "-") { k += 1 }
                    if k < c.count && isDigit(c[k]) { j = k; while j < c.count && isDigit(c[j]) { j += 1 } }
                }
                let s = String(c[i..<j])
                guard Double(s) != nil else { return nil }
                toks.append(.num(s)); i = j; continue
            }
            if x == "\"" || x == "'" {
                var j = i + 1, s = ""
                while j < c.count && c[j] != x {
                    if c[j] == "\\" && j + 1 < c.count { let e: Character = c[j + 1]; var put: Character = e; if e == "n" { put = "\n" } else if e == "t" { put = "\t" }; s.append(put); j += 2 } else { s.append(c[j]); j += 1 }
                }
                if j >= c.count { return nil } // a string still being written
                toks.append(.str(s)); i = j + 1; continue
            }
            if "=()[],".contains(x) { toks.append(.sym(x)); i += 1; continue }
            return nil
        }
        return toks
    }

    static func items(_ toks: [Tok], _ p: inout Int, _ close: Character) -> [Expr]? {
        var out: [Expr] = []
        while p < toks.count && toks[p] != .sym(close) {
            guard let e = expr(toks, &p) else { return nil }
            out.append(e)
            if p < toks.count && toks[p] == .sym(",") { p += 1 } else if !(p < toks.count && toks[p] == .sym(close)) { return nil }
        }
        guard p < toks.count else { return nil }
        p += 1
        return out
    }

    static func expr(_ toks: [Tok], _ p: inout Int) -> Expr? {
        guard p < toks.count else { return nil }
        let t = toks[p]
        p += 1
        switch t {
        case .str(let s): return .lit(.str(s))
        case .num(let s): return Double(s).map { .lit(.num($0)) }
        case .sym("["): return items(toks, &p, "]").map { .list($0) }
        case .name(let n):
            if n == "true" || n == "false" { return .lit(.bool(n == "true")) }
            if n == "null" { return .lit(.null) }
            if p < toks.count && toks[p] == .sym("(") { p += 1; return items(toks, &p, ")").map { .call(n, $0) } }
            return .ref(n)
        default: return nil
        }
    }

    static func statements(_ src: String) -> [(name: String, e: Expr)] {
        var chunks: [String] = []
        var cur: String? = nil
        var depth = 0
        var inStr: Character? = nil
        for line in src.components(separatedBy: "\n") {
            cur = cur.map { "\($0)\n\(line)" } ?? line
            let cs = Array(line)
            var i = 0
            while i < cs.count {
                let x = cs[i]
                if let q = inStr { if x == "\\" { i += 1 } else if x == q { inStr = nil } }
                else if x == "\"" || x == "'" { inStr = x }
                else if x == "(" || x == "[" { depth += 1 }
                else if x == ")" || x == "]" { depth -= 1 }
                i += 1
            }
            if depth <= 0 && inStr == nil { chunks.append(cur ?? ""); cur = nil; depth = 0 }
        }
        if let c = cur { chunks.append(c) }
        var out: [(name: String, e: Expr)] = []
        for ch in chunks where !ch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let toks = lex(ch), toks.count >= 3, case .name(let n) = toks[0], toks[1] == .sym("=") else { continue }
            var p = 2
            if let e = expr(toks, &p), p == toks.count { out.append((name: n, e: e)) }
        }
        return out
    }
}
