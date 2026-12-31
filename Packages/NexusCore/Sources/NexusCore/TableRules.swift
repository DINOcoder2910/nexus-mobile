import Foundation

// The thinking behind a table, with no screen in it (Dec 26 2026, the user's ask that every list is "full database quality with
// filters and sorting and views"): what a filter lets through, the order, the groups, the sums, and a saved view made safe to use.
// The laptop's half is nexus `clients/shared/table/2/logic.js`; both answer the cases of `dev/shared/table-view.json`
// (TableRulesTests), so a view made on one device shows the same rows on the other.

/// What a column holds. `text` words, `person` and `choice` one id, `date` YYYY-MM-DD, `number` a number, `many` ids, `yesno` true or false.
public enum TableKind: String, CaseIterable, Sendable { case text, person, date, number, choice, many, yesno }

/// What a row answers for a column. Empty words, an empty list and `none` are all "empty".
public enum TableValue: Equatable, Sendable {
    case none, text(String), number(Double), bool(Bool), many([String])

    public static func text(_ s: String?) -> TableValue { s.map { .text($0) } ?? .none }
    public var isBlank: Bool {
        switch self {
        case .none: return true
        case .text(let s): return s.isEmpty
        case .many(let l): return l.isEmpty
        case .number, .bool: return false
        }
    }
    var words: String? { if case .text(let s) = self { return s }; return nil }
}

public struct TableOption: Equatable, Identifiable, Sendable {
    public let id: String, name: String
    /// a state (green, orange, red, done) or a subject's colour as it is stored
    public let mark: String?
    public init(_ id: String, _ name: String, mark: String? = nil) { self.id = id; self.name = name; self.mark = mark }
}

public struct DataColumn<Row>: Identifiable {
    public let id: String, name: String
    public let kind: TableKind
    public let get: (Row) -> TableValue
    /// the choices in their own order; left out, they are read from the rows (`label` says their names)
    public var options: [TableOption]?
    /// (a number's are how it is said: "9:30am", "1h 20m")
    public var label: ((Row) -> [String]?)?
    /// what its cell says, where that isn't its value as it is: shorter than its choices' names (a question's units by their codes), or
    /// the words of one that doesn't fit the kind ("" = nothing of its own)
    public var show: ((Row) -> String)?
    /// how a number is said, in its cells and in the sums at the foot (an amount of money)
    public var say: ((Double) -> String)?
    /// the words for empty, as a group's heading ("No date")
    public var none: String?
    /// not shown until it is picked in Columns
    public var hide: Bool
    public var width: Double

    public init(_ id: String, _ name: String, _ kind: TableKind, options: [TableOption]? = nil, none: String? = nil, hide: Bool = false,
                width: Double? = nil, label: ((Row) -> [String]?)? = nil, show: ((Row) -> String)? = nil, get: @escaping (Row) -> TableValue) {
        self.id = id
        self.name = name
        self.kind = kind
        self.options = options
        self.none = none
        self.hide = hide
        self.width = width ?? (kind == .text ? 240 : kind == .number || kind == .yesno ? 90 : 140)
        self.label = label
        self.show = show
        self.get = get
    }
    public var noneWords: String { none ?? "No \(name.lowercased())" }
}

/// One condition: a column, what is asked of it, and with what.
public struct TableCondition: Equatable, Sendable {
    public enum Value: Equatable, Sendable { case text(String), number(Double), list([Value]) }
    public var col: String, op: String, v: Value?
    public init(col: String, op: String, v: Value? = nil) { self.col = col; self.op = op; self.v = v }
}

public indirect enum TableRule: Equatable, Sendable {
    case one(TableCondition), group(TableFilter)
}

public struct TableFilter: Equatable, Sendable {
    /// any of the rules, else all of them
    public var any: Bool
    public var rules: [TableRule]
    public init(any: Bool = false, rules: [TableRule] = []) { self.any = any; self.rules = rules }

    /// This filter with one more condition that everything must also meet.
    public func with(_ rule: TableRule) -> TableFilter {
        if rules.isEmpty || !any { return TableFilter(rules: rules + [rule]) }
        let nested = rules.contains { if case .group = $0 { return true }; return false }
        return nested ? TableFilter(any: true, rules: rules + [rule]) : TableFilter(rules: [.group(TableFilter(any: true, rules: rules)), rule])
    }
}

public struct TableSort: Equatable, Sendable {
    public var col: String, desc: Bool
    public init(_ col: String, desc: Bool = false) { self.col = col; self.desc = desc }
}

public struct TableGroup: Equatable, Sendable {
    public var col: String, desc: Bool
    /// a date's: day, week or month
    public var by: String?
    public init(_ col: String, desc: Bool = false, by: String? = nil) { self.col = col; self.desc = desc; self.by = by }
}

/// What a view shows.
public struct TableLook: Equatable, Sendable {
    public var filter = TableFilter()
    public var sort: [TableSort] = []
    public var group: [TableGroup] = []
    public var cols: [String] = []
    public var calc: [String: String] = [:]
    /// the column a board stands by (kept for the laptop: this app draws no board of a table yet)
    public var by: String?
    public var layout: String?
    /// the keys of closed headings: each device's own, never saved with a view
    public var shut: [String] = []
    public init(filter: TableFilter = .init(), sort: [TableSort] = [], group: [TableGroup] = [], cols: [String] = [], calc: [String: String] = [:],
                by: String? = nil, layout: String? = nil, shut: [String] = []) {
        self.filter = filter
        self.sort = sort
        self.group = group
        self.cols = cols
        self.calc = calc
        self.by = by
        self.layout = layout
        self.shut = shut
    }
}

/// A column made ready for these rows: every choice has its name and its place in the order.
public struct TableReady<Row> {
    public let col: DataColumn<Row>
    public let options: [TableOption]?
    let at: [String: (i: Int, option: TableOption)]?
    public func option(_ id: String) -> TableOption? { at?[id]?.option }
}

public struct TableContext<Row> {
    public let by: [String: TableReady<Row>]
    public let today: String
    /// how a day is said ("14 Mar")
    public let day: (String) -> String
}

/// Rows under a heading. A row with several choices is under each of them.
public struct TableSection<Row>: Identifiable {
    /// the kids' keys go on from it: "state=fine/paid=yes"
    public let key: String, name: String, mark: String?
    public let level: Int
    public let col: String
    public fileprivate(set) var rows: [Row]
    public fileprivate(set) var kids: [TableSection]?
    fileprivate let order: TableRules.Worth?
    public var id: String { key }
}

public enum TableLine<Row> { case heading(TableSection<Row>, shut: Bool), row(Row, level: Int) }

public struct TableShown<Row> {
    public let cols: [TableReady<Row>]
    public let rows: [Row]
    public let groups: [TableSection<Row>]?
    public let lines: [TableLine<Row>]
}

public enum TableHiding: Equatable { case search, rule(TableRule), all }

public enum TableRules {
    public enum Need: Sendable { case none, text, days, number, numbers, date, dates, ids }
    public struct Op: Identifiable, Sendable { public let id: String, words: String; public let need: Need }
    public static let layouts = ["table", "timeline", "board", "list"]
    public static let dateBy = [("day", "Day"), ("week", "Week"), ("month", "Month")]

    // MARK: days

    public static func isDay(_ v: String) -> Bool {
        let b = Array(v.utf8)
        guard b.count == 10, b[4] == 45, b[7] == 45, b.enumerated().allSatisfy({ $0.offset == 4 || $0.offset == 7 || (48...57).contains($0.element) }),
              let n = number(v) else { return false }
        return iso(n) == v
    }
    /// days since 1970, by the calendar alone (Howard Hinnant's rule), so a thousand rows need no Calendar
    static func number(_ iso: String) -> Int? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        let y = p[1] <= 2 ? p[0] - 1 : p[0], era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (p[1] + (p[1] > 2 ? -3 : 9)) + 2) / 5 + p[2] - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    static func iso(_ n: Int) -> String {
        let z = n + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9, y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        func pad(_ n: Int, _ w: Int) -> String { let s = String(n); return String(repeating: "0", count: max(0, w - s.count)) + s }
        return "\(pad(y, 4))-\(pad(m, 2))-\(pad(doy - (153 * mp + 2) / 5 + 1, 2))"
    }
    static func add(_ day: String, _ n: Int) -> String { number(day).map { iso($0 + n) } ?? day }
    static func monday(_ day: String) -> String { number(day).map { iso($0 - (($0 + 3) % 7 + 7) % 7) } ?? day }
    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    // MARK: filters

    static let empties = [Op(id: "empty", words: "is empty", need: .none), Op(id: "filled", words: "is not empty", need: .none)]
    static let ops: [TableKind: [Op]] = {
        let pick = [Op(id: "any", words: "is any of", need: .ids), Op(id: "none", words: "is none of", need: .ids)] + empties
        return [
            .text: [Op(id: "has", words: "contains", need: .text), Op(id: "not", words: "doesn't contain", need: .text), Op(id: "is", words: "is", need: .text),
                    Op(id: "starts", words: "starts with", need: .text)] + empties,
            .date: [Op(id: "is", words: "is", need: .date), Op(id: "before", words: "is before", need: .date), Op(id: "after", words: "is after", need: .date),
                    Op(id: "between", words: "is between", need: .dates), Op(id: "today", words: "is today", need: .none), Op(id: "week", words: "is this week", need: .none),
                    Op(id: "next7", words: "is in the next 7 days", need: .none), Op(id: "past", words: "is in the past", need: .none), Op(id: "ago", words: "is more than", need: .days)] + empties,
            .number: [Op(id: "gt", words: ">", need: .number), Op(id: "lt", words: "<", need: .number), Op(id: "eq", words: "=", need: .number), Op(id: "ne", words: "≠", need: .number),
                      Op(id: "between", words: "is between", need: .numbers)] + empties,
            .person: pick, .choice: pick,
            .many: [Op(id: "any", words: "has any of", need: .ids), Op(id: "none", words: "has none of", need: .ids)] + empties,
            .yesno: [Op(id: "checked", words: "is ticked", need: .none), Op(id: "unchecked", words: "is not ticked", need: .none)],
        ]
    }()
    public static func ops(_ kind: TableKind) -> [Op] { ops[kind] ?? [] }
    public static func op(_ kind: TableKind, _ id: String) -> Op? { ops[kind]?.first { $0.id == id } }
    public static func firstOp(_ kind: TableKind) -> String {
        switch kind {
        case .text: return "has"
        case .date: return "before"
        case .number: return "gt"
        case .person, .choice, .many: return "any"
        case .yesno: return "checked"
        }
    }

    /// Whether a condition says enough to be used. A half-made one hides nothing.
    public static func whole(_ c: TableCondition, _ kind: TableKind) -> Bool {
        guard let need = op(kind, c.op)?.need else { return false }
        switch need {
        case .none: return true
        case .text: return c.v.map { !plain($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        case .days, .number: if case .number = c.v { return true }; return false
        case .date: if case .text(let s) = c.v { return isDay(s) }; return false
        case .numbers: return numbers(c.v).count == 2 && list(c.v).count == 2
        case .dates: return days(c.v).count == 2 && list(c.v).count == 2
        case .ids: return !list(c.v).isEmpty
        }
    }
    static func list(_ v: TableCondition.Value?) -> [TableCondition.Value] { if case .list(let l) = v { return l }; return [] }
    static func numbers(_ v: TableCondition.Value?) -> [Double] { list(v).compactMap { if case .number(let n) = $0 { return n }; return nil } }
    static func days(_ v: TableCondition.Value?) -> [String] { list(v).compactMap { if case .text(let s) = $0, isDay(s) { return s }; return nil } }
    /// the ids a condition names
    public static func ids(_ v: TableCondition.Value?) -> [String] { list(v).compactMap { if case .text(let s) = $0 { return s }; return nil } }
    public static func plain(_ v: TableCondition.Value) -> String {
        switch v {
        case .text(let s): return s
        case .number(let n): return JSONValue.format(n)
        case .list(let l): return l.map(plain).joined(separator: ",")
        }
    }

    static func passesOne(_ v: TableValue, _ c: TableCondition, _ kind: TableKind, _ today: String) -> Bool {
        let none = v.isBlank
        if c.op == "empty" { return none }
        if c.op == "filled" { return !none }
        switch kind {
        case .yesno: return c.op == "checked" ? v == .bool(true) : v != .bool(true)
        case .text:
            let t = (v.words ?? "").lowercased(), q = c.v.map(plain)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            switch c.op {
            case "has": return t.contains(q)
            case "not": return !t.contains(q)
            case "is": return trimmed == q
            default: return trimmed.hasPrefix(q)
            }
        case .person, .choice:
            let hit = !none && ids(c.v).contains(v.words ?? "")
            return c.op == "any" ? hit : !hit
        case .many:
            var hit = false
            if case .many(let l) = v { let w = ids(c.v); hit = l.contains(where: w.contains) }
            return c.op == "any" ? hit : !hit
        case .number:
            guard case .number(let n) = v else { return c.op == "ne" } // an empty number answers no other question
            if c.op == "between" { let w = numbers(c.v); return n >= (w.min() ?? 0) && n <= (w.max() ?? 0) }
            guard case .number(let w) = c.v else { return true }
            switch c.op {
            case "eq": return n == w
            case "ne": return n != w
            case "gt": return n > w
            default: return n < w
            }
        case .date:
            guard let d = v.words, !none else { return false }
            var w = ""
            if case .text(let s) = c.v { w = s }
            switch c.op {
            case "is": return d == w
            case "before": return d < w
            case "after": return d > w
            case "between": let l = days(c.v).sorted(); return l.count == 2 && d >= l[0] && d <= l[1]
            case "today": return d == today
            case "week": let m = monday(today); return d >= m && d <= add(m, 6)
            case "next7": return d >= today && d < add(today, 7)
            case "past": return d < today
            case "ago": if case .number(let n) = c.v { return d < add(today, -Int(n)) }; return true
            default: return true
            }
        }
    }

    /// Whether a row passes a filter; conditions that aren't finished, or whose column is gone, don't count.
    public static func passes<Row>(_ row: Row, _ filter: TableFilter, _ ctx: TableContext<Row>) -> Bool {
        func counts(_ c: TableCondition) -> Bool { ctx.by[c.col].map { whole(c, $0.col.kind) } ?? false }
        var some = false
        for r in filter.rules {
            let ok: Bool
            switch r {
            case .one(let c):
                guard counts(c), let col = ctx.by[c.col]?.col else { continue }
                ok = passesOne(col.get(row), c, col.kind, ctx.today)
            case .group(let g):
                guard g.rules.contains(where: { if case .one(let c) = $0 { return counts(c) }; return false }) else { continue }
                ok = passes(row, g, ctx)
            }
            some = true
            if filter.any && ok { return true }
            if !filter.any && !ok { return false }
        }
        return !some || !filter.any
    }

    // MARK: names and words

    static let english = Locale(identifier: "en_GB")
    static func natural(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .numeric], range: nil, locale: english)
    }

    public static func ready<Row>(_ columns: [DataColumn<Row>], _ rows: [Row], today: String, day: @escaping (String) -> String) -> TableContext<Row> {
        var by: [String: TableReady<Row>] = [:]
        for c in columns {
            var options = c.options
            if options == nil, c.kind == .person || c.kind == .choice || c.kind == .many {
                var seen = Set<String>(), found: [TableOption] = []
                for r in rows {
                    let ids: [String]
                    switch c.get(r) {
                    case .text(let s) where !s.isEmpty: ids = [s]
                    case .many(let l): ids = l
                    default: continue
                    }
                    if ids.allSatisfy(seen.contains) { continue }
                    let names = c.label?(r) ?? []
                    for (i, id) in ids.enumerated() where seen.insert(id).inserted { found.append(TableOption(id, i < names.count ? names[i] : id)) }
                }
                options = found.enumerated().sorted { a, b in
                    let o = natural(a.element.name, b.element.name)
                    return o == .orderedSame ? a.offset < b.offset : o == .orderedAscending
                }.map(\.element)
            }
            let at = options.map { l in Dictionary(l.enumerated().map { ($0.element.id, (i: $0.offset, option: $0.element)) }, uniquingKeysWith: { $1 }) }
            by[c.id] = TableReady(col: c, options: options, at: at)
        }
        return TableContext(by: by, today: today, day: day)
    }

    /// What a cell says, as words: for the search and a plain cell.
    public static func text<Row>(_ row: Row, _ c: TableReady<Row>, _ ctx: TableContext<Row>) -> String {
        let v = c.col.get(row)
        // (asked first: a value that doesn't fit the column's kind is blank to its filters and still has words)
        if let said = c.col.show?(row), !said.isEmpty { return said }
        return plainText(v, row, c, ctx)
    }
    private static func plainText<Row>(_ v: TableValue, _ row: Row, _ c: TableReady<Row>, _ ctx: TableContext<Row>) -> String {
        if v.isBlank { return "" }
        switch v {
        case .bool(let b): return b ? "Yes" : ""
        case .many(let l): return l.compactMap { c.option($0)?.name }.filter { !$0.isEmpty }.joined(separator: ", ")
        case .number(let n): return c.col.label?(row)?.first ?? c.col.say?(n) ?? JSONValue.format(n)
        case .text(let s): return c.col.kind == .date ? ctx.day(s) : c.at != nil ? c.option(s)?.name ?? "" : s
        case .none: return ""
        }
    }

    /// The columns a search reads: every one with words in it, hidden or not, and what else is shown (a day, a number, a tick).
    static func readable<Row>(_ view: TableLook, _ ctx: TableContext<Row>) -> [TableReady<Row>] {
        ctx.by.values.filter { c in
            switch c.col.kind {
            case .date, .number, .yesno: return view.cols.contains(c.col.id)
            default: return true
            }
        }
    }
    /// Every word he typed is somewhere in these columns.
    public static func found<Row>(_ row: Row, _ q: String, _ cols: [TableReady<Row>], _ ctx: TableContext<Row>) -> Bool {
        let words = q.lowercased().split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return true }
        let all = cols.flatMap { c in c.col.show == nil ? [text(row, c, ctx)] : [text(row, c, ctx), plainText(c.col.get(row), row, c, ctx)] }.joined(separator: "\n").lowercased()
        return words.allSatisfy { all.contains($0) }
    }

    /// A condition as a chip says it: ("Department", "Supply chain").
    public static func words<Row>(_ rule: TableRule, _ ctx: TableContext<Row>) -> (String, String) {
        guard case .one(let r) = rule else {
            guard case .group(let g) = rule else { return ("", "") }
            return (g.any ? "Any of" : "All of", "\(g.rules.count) \(g.rules.count == 1 ? "condition" : "conditions")")
        }
        guard let c = ctx.by[r.col], let o = op(c.col.kind, r.op) else { return ("", "") }
        let name = c.col.name
        if o.need == .none { return (name, o.words) }
        guard whole(r, c.col.kind), let v = r.v else { return (name, "…") }
        let lead = r.op == "is" || r.op == "has" ? "" : o.words + " "
        switch o.need {
        case .ids:
            let all = list(v).count, names = ids(v).compactMap { c.option($0)?.name }.filter { !$0.isEmpty }, others = all - names.count
            let said = (Array(names.prefix(2)) + (names.count > 2 ? ["\(names.count - 2) more"] : []) + (others > 0 ? ["\(others) not here"] : [])).joined(separator: ", ")
            return (name, r.op == "none" ? "not \(said)" : said)
        case .days: return (name, "more than \(plain(v)) \(v == .number(1) ? "day" : "days") ago")
        case .dates: let l = days(v).sorted(); return (name, "\(ctx.day(l[0])) to \(ctx.day(l[1]))")
        case .numbers: let l = numbers(v).sorted(); return (name, "\(JSONValue.format(l[0])) to \(JSONValue.format(l[1]))")
        case .date: return (name, lead + ctx.day(plain(v)))
        case .text: return (name, "\(lead)\"\(plain(v))\"")
        case .number, .none: return (name, lead + plain(v))
        }
    }

    // MARK: order

    enum Worth { case number(Double), words(String) }
    private static func worth<Row>(_ row: Row, _ c: TableReady<Row>) -> Worth? {
        let v = c.col.get(row)
        if v.isBlank { return nil }
        switch v {
        case .bool(let b): return .number(b ? 0 : 1)
        case .many(let l): let s = l.map { c.option($0)?.name ?? "" }.joined(separator: ", "); return s.isEmpty ? nil : .words(s)
        case .number(let n): return .number(n)
        case .text(let s): return c.at != nil ? .number(c.at?[s].map { Double($0.i) } ?? 1e9) : .words(s)
        case .none: return nil
        }
    }
    private static func compare(_ a: Worth, _ b: Worth) -> ComparisonResult {
        switch (a, b) {
        case let (.number(x), .number(y)): return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
        case let (.words(x), .words(y)): return natural(x, y)
        case let (.number(x), .words(y)): return natural(JSONValue.format(x), y)
        case let (.words(x), .number(y)): return natural(x, JSONValue.format(y))
        }
    }
    /// nil (empty) comes last whichever way it runs
    private static func before(_ a: Worth?, _ b: Worth?, desc: Bool) -> Bool? {
        guard let a, let b else { return a == nil && b == nil ? nil : b == nil }
        switch compare(a, b) {
        case .orderedSame: return nil
        case .orderedAscending: return !desc
        case .orderedDescending: return desc
        }
    }

    /// Several columns, the first counting most. Empty ones come last; equal rows keep the order they came in.
    public static func sorted<Row>(_ rows: [Row], _ sort: [TableSort], _ ctx: TableContext<Row>) -> [Row] {
        let by = sort.compactMap { s in ctx.by[s.col].map { ($0, s.desc) } }
        if by.isEmpty { return rows }
        let keyed = rows.map { r in (row: r, keys: by.map { worth(r, $0.0) }) }
        return keyed.enumerated().sorted { a, b in
            for i in by.indices { if let first = before(a.element.keys[i], b.element.keys[i], desc: by[i].1) { return first } }
            return a.offset < b.offset
        }.map(\.element.row)
    }

    // MARK: groups

    private struct Place { let value: String, name: String; let order: Worth?; var mark: String? = nil }
    private static func places<Row>(_ row: Row, _ g: TableGroup, _ c: TableReady<Row>, _ ctx: TableContext<Row>) -> [Place] {
        let v = c.col.get(row)
        if v.isBlank { return [Place(value: "", name: c.col.noneWords, order: nil)] }
        func choice(_ id: String) -> Place {
            guard let x = c.at?[id] else { return Place(value: id, name: "Not here", order: .number(1e9)) }
            return Place(value: id, name: x.option.name, order: .number(Double(x.i)), mark: x.option.mark)
        }
        switch v {
        case .bool(let b): return [Place(value: b ? "yes" : "no", name: b ? "Yes" : "No", order: .number(b ? 0 : 1))]
        case .many(let l): return l.map(choice)
        case .number(let n): return [Place(value: JSONValue.format(n), name: JSONValue.format(n), order: .number(n))]
        case .text(let s):
            if c.col.kind == .date {
                if g.by == "day" { return [Place(value: s, name: s == ctx.today ? "Today" : ctx.day(s), order: .words(s))] }
                if g.by == "week" { let m = monday(s); return [Place(value: m, name: m == monday(ctx.today) ? "This week" : "Week of \(ctx.day(m))", order: .words(m))] }
                let month = String(s.prefix(7)), n = Int(month.suffix(2)) ?? 0
                return [Place(value: month, name: (1...12).contains(n) ? "\(months[n - 1]) \(month.prefix(4))" : month, order: .words(month))]
            }
            if c.at != nil { return [choice(s)] }
            return [Place(value: s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), name: s, order: .words(s))]
        case .none: return []
        }
    }

    /// Rows under headings, one or two levels; nil when nothing groups them.
    public static func grouped<Row>(_ rows: [Row], _ group: [TableGroup], _ ctx: TableContext<Row>, level: Int = 0, above: String = "") -> [TableSection<Row>]? {
        guard let g = group.first, let c = ctx.by[g.col] else { return nil }
        var at: [String: Int] = [:], out: [TableSection<Row>] = []
        for r in rows {
            for p in places(r, g, c, ctx) {
                if let i = at[p.value] { out[i].rows.append(r); continue }
                at[p.value] = out.count
                out.append(TableSection(key: "\(above)\(g.col)=\(p.value)", name: p.name, mark: p.mark, level: level, col: g.col, rows: [r], kids: nil, order: p.order))
            }
        }
        var list = out.enumerated().sorted { a, b in before(a.element.order, b.element.order, desc: g.desc) ?? (a.offset < b.offset) }.map(\.element)
        if group.count > 1 { for i in list.indices { list[i].kids = grouped(list[i].rows, Array(group.dropFirst()), ctx, level: level + 1, above: list[i].key + "/") } }
        return list
    }

    /// Headings and rows as one list, what is under a closed heading left out.
    public static func lines<Row>(_ rows: [Row], _ groups: [TableSection<Row>]?, shut: [String]) -> [TableLine<Row>] {
        guard let groups else { return rows.map { .row($0, level: 0) } }
        let closed = Set(shut)
        var out: [TableLine<Row>] = []
        func walk(_ l: [TableSection<Row>]) {
            for g in l {
                let is_ = closed.contains(g.key)
                out.append(.heading(g, shut: is_))
                if is_ { continue }
                if let kids = g.kids { walk(kids) } else { for r in g.rows { out.append(.row(r, level: g.level + 1)) } }
            }
        }
        walk(groups)
        return out
    }

    // MARK: sums

    private static let counts = [("count", "Count"), ("filled", "Filled"), ("empty", "Empty"), ("unique", "Different ones")]
    /// What can be worked out for a column: its id and words.
    public static func calcs<Row>(_ col: DataColumn<Row>, options: [TableOption]? = nil) -> [(String, String)] {
        switch col.kind {
        case .number: return counts + [("sum", "Sum"), ("average", "Average"), ("median", "Middle one"), ("min", "Smallest"), ("max", "Largest")]
        case .date: return counts + [("earliest", "Earliest"), ("latest", "Latest")]
        case .yesno: return [("count", "Count"), ("share:yes", "Share ticked")]
        case .choice: return counts + (options ?? col.options ?? []).prefix(12).map { ("share:\($0.id)", "Share \($0.name)") }
        case .text, .person, .many: return counts
        }
    }
    /// JavaScript's Math.round: a half goes up
    private static func round(_ n: Double, _ by: Double) -> Double { (n * by + 0.5).rounded(.down) / by }

    /// A worked out number whose column has no words of its own: thousands apart, two decimals at most, no zeros after them.
    public static func plainNumber(_ n: Double) -> String {
        let r = (n * 100).rounded(.toNearestOrAwayFromZero) / 100
        guard r.isFinite, abs(r) < 1e15 else { return JSONValue.format(r) }
        let cents = Int64((abs(r) * 100).rounded())
        var whole = String(cents / 100), out = ""
        while whole.count > 3 {
            out = "," + whole.suffix(3) + out
            whole.removeLast(3)
        }
        let rest = Int(cents % 100)
        let end = rest == 0 ? "" : rest % 10 == 0 ? ".\(rest / 10)" : rest < 10 ? ".0\(rest)" : ".\(rest)"
        return (r < 0 ? "-" : "") + whole + out + end
    }

    /// The answer as ("Average", "4.5"), or nil.
    public static func calculate<Row>(_ rows: [Row], _ c: TableReady<Row>, _ name: String?, _ ctx: TableContext<Row>) -> (words: String, value: String)? {
        guard let name, !name.isEmpty else { return nil }
        let col = c.col, vals = rows.map(col.get)
        if name.hasPrefix("share:") {
            let id = String(name.dropFirst(6)), n = vals.filter { col.kind == .yesno ? $0 == .bool(true) : $0 == .text(id) }.count
            return (col.kind == .yesno ? "ticked" : c.option(id)?.name ?? "", rows.isEmpty ? "" : "\(JSONValue.format(round(Double(n) / Double(rows.count) * 100, 1)))%")
        }
        guard let label = calcs(col).first(where: { $0.0 == name })?.1 else { return nil }
        let has = vals.filter { !$0.isBlank }
        let nums: [Double] = has.compactMap { if case .number(let n) = $0 { return n }; return nil }.sorted()
        let total = nums.reduce(0, +), mid = nums.count / 2
        func said(_ n: Double?) -> String { n.map { col.say?($0) ?? plainNumber($0) } ?? "" }
        let dates = name == "earliest" || name == "latest" ? has.compactMap(\.words).sorted() : []
        let v: String
        switch name {
        case "count": v = plainNumber(Double(rows.count))
        case "filled": v = plainNumber(Double(has.count))
        case "empty": v = plainNumber(Double(vals.count - has.count))
        case "unique":
            var seen = Set<String>()
            for x in has {
                switch x {
                case .text(let s): seen.insert(s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                case .many(let l): for s in l { seen.insert(s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
                case .number(let n): seen.insert(JSONValue.format(n))
                case .bool(let b): seen.insert(b ? "true" : "false")
                case .none: break
                }
            }
            v = String(seen.count)
        case "sum": v = said(total)
        case "average": v = nums.isEmpty ? "" : said(total / Double(nums.count))
        case "median": v = nums.isEmpty ? "" : said(nums.count % 2 == 1 ? nums[mid] : (nums[mid - 1] + nums[mid]) / 2)
        case "min": v = said(nums.first)
        case "max": v = said(nums.last)
        case "earliest": v = dates.first.map(ctx.day) ?? ""
        case "latest": v = dates.last.map(ctx.day) ?? ""
        default: return nil
        }
        return (label, v)
    }

    // MARK: everything at once

    public static func look<Row>(_ rows: [Row], _ view: TableLook, _ ctx: TableContext<Row>, q: String = "") -> TableShown<Row> {
        let cols = view.cols.compactMap { ctx.by[$0] }, reads = readable(view, ctx)
        let kept = sorted(rows.filter { passes($0, view.filter, ctx) && found($0, q, reads, ctx) }, view.sort, ctx)
        let groups = grouped(kept, view.group.filter { ctx.by[$0.col] != nil }, ctx)
        return TableShown(cols: cols, rows: kept, groups: groups, lines: lines(kept, groups, shut: view.shut))
    }

    /// When nothing is left: the one condition, or the search, without which something would show; `all` when it takes several together.
    public static func hiding<Row>(_ rows: [Row], _ view: TableLook, _ ctx: TableContext<Row>, q: String = "") -> TableHiding? {
        if rows.isEmpty { return nil }
        let reads = readable(view, ctx)
        func left(_ f: TableFilter, _ w: String) -> Bool { rows.contains { passes($0, f, ctx) && found($0, w, reads, ctx) } }
        if !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && left(view.filter, "") { return .search }
        if !view.filter.any {
            for i in view.filter.rules.indices.reversed() {
                var f = view.filter
                let r = f.rules.remove(at: i)
                if left(f, q) { return .rule(r) }
            }
        }
        return .all
    }

    // MARK: a saved view, made safe

    static func idOK(_ s: String) -> Bool {
        (1...40).contains(s.utf8.count) && s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45 }
    }

    /// Only what is known and well made comes through, so a view saved by another version, or by hand, can never break a screen.
    public static func clean<Row>(_ view: JSONValue?, _ columns: [DataColumn<Row>]) -> TableLook {
        var out = clean(view, kinds: Dictionary(columns.map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 }))
        if out.cols.isEmpty { out.cols = columns.filter { !$0.hide }.map(\.id) }
        let by = Dictionary(columns.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        out.calc = out.calc.filter { id, n in
            guard let c = by[id] else { return false }
            return n.hasPrefix("share:") && (c.kind == .choice || c.kind == .yesno) || calcs(c).contains { $0.0 == n }
        }
        return out
    }

    /// Without `kinds` (the columns aren't known) only the shape and the sizes are looked at.
    public static func clean(_ view: JSONValue?, kinds: [String: TableKind]? = nil) -> TableLook {
        func known(_ v: JSONValue?) -> String? { v?.string.flatMap { idOK($0) && (kinds == nil || kinds?[$0] != nil) ? $0 : nil } }
        func value(_ v: JSONValue?) -> TableCondition.Value? {
            switch v {
            case .string(let s): return .text(String(s.prefix(200)))
            case .number(let n) where n.isFinite: return .number(n)
            case .array(let a):
                return .list(a.compactMap { x -> TableCondition.Value? in
                    if case .string(let s) = x { return .text(String(s.prefix(200))) }
                    if case .number(let n) = x, n.isFinite { return .number(n) }
                    return nil
                }.prefix(200).map { $0 })
            default: return nil
            }
        }
        func condition(_ r: JSONValue) -> TableCondition? {
            guard let col = known(r["col"]), let id = r["op"]?.string else { return nil }
            let bare = TableCondition(col: col, op: id)
            guard let kind = kinds?[col] else { return TableKind.allCases.contains { op($0, id) != nil } ? TableCondition(col: col, op: id, v: value(r["v"])) : nil }
            guard let o = op(kind, id) else { return nil }
            guard o.need != .none, let v = value(r["v"]) else { return bare }
            let full = TableCondition(col: col, op: id, v: v)
            return whole(full, kind) ? full : bare
        }
        func filter(_ f: JSONValue?, deep: Bool) -> TableFilter {
            TableFilter(any: f?["join"]?.string == "any", rules: (f?["rules"]?.array ?? []).prefix(30).compactMap { r in
                guard r["rules"]?.array != nil else { return condition(r).map { .one($0) } }
                if deep { return nil }
                let g = filter(r, deep: true)
                return g.rules.isEmpty ? nil : .group(g)
            })
        }
        func desc(_ v: JSONValue) -> Bool { v["dir"]?.string == "desc" }
        var out = TableLook(), seen = Set<String>()
        out.filter = filter(view?["filter"], deep: false)
        for s in (view?["sort"]?.array ?? []).prefix(5) { if let c = known(s["col"]), seen.insert(c).inserted { out.sort.append(TableSort(c, desc: desc(s))) } }
        seen = []
        for g in (view?["group"]?.array ?? []).prefix(2) {
            guard let c = known(g["col"]), seen.insert(c).inserted else { continue }
            var by = g["by"]?.string.flatMap { b in dateBy.contains { $0.0 == b } ? b : nil }
            if let kinds { by = kinds[c] == .date ? by ?? "week" : nil }
            out.group.append(TableGroup(c, desc: desc(g), by: by))
        }
        seen = []
        for c in (view?["cols"]?.array ?? []).prefix(60) { if let c = known(c), seen.insert(c).inserted { out.cols.append(c) } }
        for (id, n) in (view?["calc"]?.object ?? []).prefix(60) {
            if known(.string(id)) != nil, let n = n.string, n.utf16.count < 80 { out.calc[id] = n }
        }
        if let l = view?["layout"]?.string, layouts.contains(l) { out.layout = l }
        if let b = known(view?["by"]), kinds == nil || kinds?[b] == .choice || kinds?[b] == .person { out.by = b }
        out.shut = (view?["shut"]?.array ?? []).prefix(300).compactMap(\.string).filter { $0.utf16.count < 400 }
        return out
    }

    /// Whether two views show the same thing. How it is laid out and which headings are closed are each device's own and don't count.
    public static func same(_ a: TableLook, _ b: TableLook) -> Bool {
        func plain(_ v: TableLook) -> TableLook {
            var v = v
            v.layout = nil
            v.shut = []
            if v.by == "" { v.by = nil }
            if v.filter.rules.count < 2 { v.filter.any = false }
            return v
        }
        return plain(a) == plain(b)
    }
}

// MARK: as JSON

extension TableCondition.Value {
    public var json: JSONValue {
        switch self {
        case .text(let s): return .string(s)
        case .number(let n): return .number(n)
        case .list(let l): return .array(l.map(\.json))
        }
    }
}
extension TableRule {
    public var json: JSONValue {
        switch self {
        case .one(let c): return .object([("col", .string(c.col)), ("op", .string(c.op))] + (c.v.map { [("v", $0.json)] } ?? []))
        case .group(let g): return g.json
        }
    }
}
extension TableFilter {
    public var json: JSONValue { .object([("join", .string(any ? "any" : "all")), ("rules", .array(rules.map(\.json)))]) }
}
extension TableLook {
    /// the view's fields as the file has them; `shut` only when asked (this device's own memory)
    public func json(shut withShut: Bool = false) -> JSONValue {
        func dir(_ d: Bool) -> JSONValue { .string(d ? "desc" : "asc") }
        var o: [(String, JSONValue)] = []
        if let layout { o.append(("layout", .string(layout))) }
        if let by { o.append(("by", .string(by))) }
        o.append(("filter", filter.json))
        o.append(("sort", .array(sort.map { .object([("col", .string($0.col)), ("dir", dir($0.desc))]) })))
        o.append(("group", .array(group.map { g in .object([("col", .string(g.col)), ("dir", dir(g.desc))] + (g.by.map { [("by", .string($0))] } ?? [])) })))
        o.append(("cols", .array(cols.map { .string($0) })))
        o.append(("calc", .object(calc.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })))
        if withShut && !shut.isEmpty { o.append(("shut", .array(shut.map { .string($0) }))) }
        return .object(o)
    }
}
