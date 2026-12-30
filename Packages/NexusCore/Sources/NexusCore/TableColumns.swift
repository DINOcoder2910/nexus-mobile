import Foundation

// The columns look of a table and what a new row starts with (nexus clients/shared/table/2: board.js, logic.js startValues).

/// One column of the columns look: a choice, or the rows without one (id "").
public struct TablePlace<Row>: Identifiable {
    public let id: String, name: String, mark: String?
    public fileprivate(set) var rows: [Row]
}

/// The rows under each choice of one column.
public struct TablePlaces<Row> {
    public let col: TableReady<Row>
    public let places: [TablePlace<Row>]
}

extension TableRules {
    /// The column the columns look goes by: the view's own, else the page's, else the first that is one choice.
    public static func placedBy<Row>(_ look: TableLook, _ columns: [DataColumn<Row>], usual: String? = nil) -> DataColumn<Row>? {
        let can = columns.filter { $0.kind == .choice }
        return can.first { $0.id == look.by } ?? can.first { $0.id == usual } ?? can.first
    }

    /// `all`: a choice no row has is a column too (a row can be moved or made there). The rows with none come last, when there are any.
    public static func placed<Row>(_ rows: [Row], by id: String, all: Bool, _ ctx: TableContext<Row>) -> TablePlaces<Row>? {
        guard let c = ctx.by[id] else { return nil }
        let options = c.options ?? []
        var under: [String: [Row]] = [:], none: [Row] = []
        for r in rows {
            if case .text(let v) = c.col.get(r), c.option(v) != nil { under[v, default: []].append(r) } else { none.append(r) }
        }
        var out: [TablePlace<Row>] = []
        for o in options {
            let l = under[o.id] ?? []
            if all || !l.isEmpty { out.append(TablePlace(id: o.id, name: o.name, mark: o.mark, rows: l)) }
        }
        if !none.isEmpty { out.append(TablePlace(id: "", name: c.col.noneWords, mark: nil, rows: none)) }
        return TablePlaces(col: c, places: out)
    }

    /// What a new row starts with so that it shows where it was made: the values the filter leaves no doubt about, those of the headings
    /// over it (`under`, the outermost first) and of its column (`place`). By column id; null for "none".
    public static func startValues<Row>(_ look: TableLook, _ ctx: TableContext<Row>, under: [TableSection<Row>] = [], place: (col: String, id: String)? = nil) -> [(String, JSONValue)] {
        var out: [(String, JSONValue)] = []
        func put(_ c: DataColumn<Row>, _ v: JSONValue) {
            let i = out.firstIndex { $0.0 == c.id }
            var now = v
            if c.kind == .many {
                var l: [JSONValue] = v == .null ? [] : i.flatMap { out[$0].1.array } ?? []
                if v != .null, !l.contains(v) { l.append(v) }
                now = .array(l)
            }
            if let i { out[i].1 = now } else { out.append((c.id, now)) }
        }
        let rules = look.filter.rules
        var sure: [TableCondition] = []
        if !look.filter.any || rules.count < 2 {
            for r in rules {
                switch r {
                case .one(let c): sure.append(c)
                case .group(let g) where !g.any || g.rules.count == 1: for case .one(let c) in g.rules { sure.append(c) }
                case .group: break
                }
            }
        }
        for r in sure {
            guard let c = ctx.by[r.col]?.col, whole(r, c.kind) else { continue }
            switch r.op {
            case "any":
                let l = ids(r.v)
                if l.count == 1 { put(c, .string(l[0])) }
            case "checked": put(c, .bool(true))
            case "today": put(c, .string(ctx.today))
            case "is", "eq": if let v = r.v { put(c, json(v)) }
            default: break
            }
        }
        for (i, g) in under.enumerated().reversed() {
            guard let c = ctx.by[g.col]?.col else { continue }
            let above = i > 0 ? under[i - 1].key.count + 1 : 0
            let is_ = String(g.key.dropFirst(above + g.col.count + 1))
            if is_.isEmpty { put(c, .null); continue }
            switch c.kind {
            case .date:
                switch look.group.first(where: { $0.col == g.col })?.by {
                case "day": put(c, .string(is_))
                case "week": put(c, .string(is_ == monday(ctx.today) ? ctx.today : is_))
                default: put(c, .string(is_ == ctx.today.prefix(7) ? ctx.today : is_ + "-01"))
                }
            case .yesno: put(c, .bool(is_ == "yes"))
            case .number: put(c, Double(is_).map { .number($0) } ?? .null)
            case .text: put(c, .string(g.name))
            default: put(c, .string(is_))
            }
        }
        if let place, let c = ctx.by[place.col]?.col { put(c, place.id.isEmpty ? .null : .string(place.id)) }
        return out
    }
    private static func json(_ v: TableCondition.Value) -> JSONValue {
        switch v {
        case .text(let s): return .string(s)
        case .number(let n): return .number(n)
        case .list(let l): return .array(l.map(json))
        }
    }
}
