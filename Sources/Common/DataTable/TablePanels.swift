import SwiftUI
import NexusCore

// What the tools open: the filter, the order, the groups and the columns. Each changes the view on screen at once; the iPad shows one in
// a popover, the iPhone the first three under each other in a sheet.

/// A small quiet "remove" at the end of a line.
private struct TakeAway: View {
    let words: String, id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).frame(width: 32, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(words).accessibilityIdentifier(id)
    }
}

/// A choice in a line: its words, a menu on a tap.
private struct Pick<Items: View>: View {
    let words: String, id: String
    var strong = false
    @ViewBuilder let items: () -> Items
    var body: some View {
        Menu { items() } label: {
            HStack(spacing: 4) {
                Text(words).font(.nx(.subheadline, strong ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.nx(.caption2)).foregroundStyle(Kit.faint)
            }
            .padding(.horizontal, 9).frame(minHeight: 32)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .accessibilityIdentifier(id)
    }
}

/// Add something out of the columns that aren't in it yet.
private struct AddColumn<Row>: View {
    let words: String, id: String
    let columns: [DataColumn<Row>]
    let add: (DataColumn<Row>) -> Void
    var body: some View {
        Menu {
            ForEach(columns) { c in Button { add(c) } label: { Label(c.name, systemImage: TableIcon.of(c.kind)) }.accessibilityIdentifier("\(id)-\(c.id)") }
        } label: { Label(words, systemImage: "plus").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).frame(minHeight: 32) }
            .accessibilityIdentifier(id)
    }
}

enum TableIcon {
    static func of(_ k: TableKind) -> String {
        switch k {
        case .text: return "textformat"
        case .person: return "person"
        case .date: return "calendar"
        case .number: return "number"
        case .choice: return "circle.fill"
        case .many: return "tag"
        case .yesno: return "checkmark.square"
        }
    }
}

// MARK: filter

struct TableFilterPanel<Row>: View {
    let columns: [DataColumn<Row>]
    let ctx: TableContext<Row>
    @Binding var filter: TableFilter

    var body: some View {
        if filter.rules.isEmpty { Text("Everything shows. Add a condition to see only some.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        TableRuleList(columns: columns, ctx: ctx, filter: $filter, path: "", nested: false)
    }
}

/// The conditions of a filter, or of a group in it (one level deep, as the laptop's).
private struct TableRuleList<Row>: View {
    let columns: [DataColumn<Row>]
    let ctx: TableContext<Row>
    @Binding var filter: TableFilter
    let path: String
    let nested: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if filter.rules.count > 1 || nested {
                HStack(spacing: 6) {
                    Pick(words: filter.any ? "Any" : "All", id: "table-join\(path)", strong: true) {
                        Button("All of these") { filter.any = false }
                        Button("Any of these") { filter.any = true }
                    }
                    Text("of these").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
            ForEach(Array(filter.rules.enumerated()), id: \.offset) { i, r in
                switch r {
                case .one(let c):
                    if ctx.by[c.col] != nil { TableConditionLine(columns: columns, ctx: ctx, rule: condition(i, c), id: "\(path)-\(i)") { take(i) } }
                case .group(let g):
                    HStack(alignment: .top, spacing: 0) {
                        AnyView(TableRuleList(columns: columns, ctx: ctx, filter: inner(i, g), path: "\(path)-\(i)", nested: true))
                        Spacer(minLength: 0)
                        TakeAway(words: "Take this group away", id: "table-rule-off\(path)-\(i)") { take(i) }
                    }
                    .padding(10)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
            }
            HStack(spacing: 14) {
                AddColumn(words: "Add a condition", id: "table-add\(path)", columns: columns) { filter.rules.append(.one(fresh($0))) }
                if !nested && !filter.rules.isEmpty {
                    AddColumn(words: "Add a group", id: "table-add-group", columns: columns) { filter.rules.append(.group(TableFilter(any: true, rules: [.one(fresh($0))]))) }
                }
            }
        }
    }

    private func fresh(_ c: DataColumn<Row>) -> TableCondition { TableCondition(col: c.id, op: TableRules.firstOp(c.kind), v: c.kind == .date ? .text(ctx.today) : nil) }
    private func take(_ i: Int) { if filter.rules.indices.contains(i) { filter.rules.remove(at: i) } }
    // (a line drawn a moment longer than its condition lives reads what it had, not past the end)
    private func condition(_ i: Int, _ was: TableCondition) -> Binding<TableCondition> {
        Binding(get: { if filter.rules.indices.contains(i), case .one(let c) = filter.rules[i] { return c }; return was },
                set: { if filter.rules.indices.contains(i) { filter.rules[i] = .one($0) } })
    }
    private func inner(_ i: Int, _ was: TableFilter) -> Binding<TableFilter> {
        Binding(get: { if filter.rules.indices.contains(i), case .group(let g) = filter.rules[i] { return g }; return was },
                set: { new in
                    guard filter.rules.indices.contains(i) else { return }
                    if new.rules.isEmpty { filter.rules.remove(at: i) } else { filter.rules[i] = .group(new) }
                })
    }
}

/// One condition: the column, what is asked, and with what under it.
private struct TableConditionLine<Row>: View {
    let columns: [DataColumn<Row>]
    let ctx: TableContext<Row>
    @Binding var rule: TableCondition
    let id: String
    let remove: () -> Void

    var body: some View {
        if let c = ctx.by[rule.col] {
            let op = TableRules.op(c.col.kind, rule.op)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Pick(words: c.col.name, id: "table-rule-col\(id)", strong: true) {
                        ForEach(columns) { x in
                            Button(x.name) { if x.id != rule.col { rule = TableCondition(col: x.id, op: TableRules.firstOp(x.kind), v: x.kind == .date ? .text(ctx.today) : nil) } }
                        }
                    }
                    Pick(words: (op?.words ?? "") + (op?.need == .days ? "… days ago" : ""), id: "table-rule-op\(id)") {
                        ForEach(TableRules.ops(c.col.kind)) { o in
                            Button(o.need == .days ? "is more than … days ago" : o.words) { change(o, from: op) }
                        }
                    }
                    Spacer(minLength: 0)
                    TakeAway(words: "Take this condition away", id: "table-rule-off\(id)", action: remove)
                }
                if let op { value(op.need, c) }
            }
        }
    }

    /// what was said stays when the new question needs the same
    private func change(_ o: TableRules.Op, from was: TableRules.Op?) {
        var v = o.need == was?.need ? rule.v : nil
        if v == nil {
            switch o.need {
            case .date: v = .text(ctx.today)
            case .dates: v = .list([.text(ctx.today), .text(Days.add(ctx.today, 7))])
            case .days: v = .number(7)
            case .none, .text, .number, .numbers, .ids: break
            }
        }
        rule = TableCondition(col: rule.col, op: o.id, v: v)
    }

    @ViewBuilder private func value(_ need: TableRules.Need, _ c: TableReady<Row>) -> some View {
        switch need {
        case .none: EmptyView()
        case .text:
            TextField("Words", text: Binding(get: { rule.v.map(TableRules.plain) ?? "" }, set: { rule.v = .text($0) }))
                .textFieldStyle(KitFieldStyle()).autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityIdentifier("table-rule-v\(id)")
        case .number, .days:
            NumberBox(value: Binding(get: { if case .number(let n) = rule.v { return n }; return nil }, set: { rule.v = $0.map { .number($0) } }), whole: need == .days, id: "table-rule-v\(id)")
        case .numbers:
            HStack(spacing: 8) {
                NumberBox(value: end(0), whole: false, id: "table-rule-v\(id)")
                Text("and").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                NumberBox(value: end(1), whole: false, id: "table-rule-w\(id)")
            }
        case .date: day(Binding(get: { rule.v.map(TableRules.plain) ?? ctx.today }, set: { rule.v = .text($0) }), "table-rule-v\(id)")
        case .dates:
            HStack(spacing: 8) {
                day(edge(0), "table-rule-v\(id)")
                Text("and").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                day(edge(1), "table-rule-w\(id)")
            }
        case .ids: choices(c)
        }
    }

    private func choices(_ c: TableReady<Row>) -> some View {
        let on = TableRules.ids(rule.v), all = c.options ?? []
        return Pick(words: on.isEmpty ? "Choose…" : on.map { c.option($0)?.name ?? "Not here" }.joined(separator: ", "), id: "table-rule-v\(id)") {
            ForEach(all) { o in
                Toggle(o.name, isOn: Binding(get: { on.contains(o.id) }, set: { yes in
                    let next = yes ? on + [o.id] : on.filter { $0 != o.id }
                    rule.v = next.isEmpty ? nil : .list(next.map { .text($0) })
                }))
                .accessibilityIdentifier("table-option-\(o.id)")
            }
            if all.isEmpty { Text("Nothing to choose from yet") }
        }
        .menuActionDismissBehavior(.disabled)
    }

    private func day(_ iso: Binding<String>, _ id: String) -> some View {
        DatePicker("Day", selection: Binding(get: { Days.date(iso.wrappedValue) ?? Date() }, set: { iso.wrappedValue = Days.iso($0) }), displayedComponents: .date)
            .labelsHidden().accessibilityIdentifier(id)
    }
    private func pair(_ i: Int) -> TableCondition.Value? { if case .list(let l) = rule.v, i < l.count { return l[i] }; return nil }
    private func edge(_ i: Int) -> Binding<String> {
        Binding(get: { pair(i).map(TableRules.plain) ?? ctx.today }, set: { new in
            let other = pair(1 - i) ?? .text(ctx.today)
            rule.v = .list(i == 0 ? [.text(new), other] : [other, .text(new)])
        })
    }
    /// (a box left empty is words, not a number, so the condition stays half made and hides nothing)
    private func end(_ i: Int) -> Binding<Double?> {
        Binding(get: { if case .number(let n) = pair(i) { return n }; return nil }, set: { new in
            let v: TableCondition.Value = new.map { .number($0) } ?? .text(""), other = pair(1 - i) ?? .text("")
            rule.v = .list(i == 0 ? [v, other] : [other, v])
        })
    }
}

/// A number typed as he types it: a comma or a point, nothing while it isn't one yet.
private struct NumberBox: View {
    @Binding var value: Double?
    let whole: Bool
    let id: String
    @State private var words = ""

    var body: some View {
        TextField("Number", text: $words)
            .keyboardType(whole ? .numberPad : .numbersAndPunctuation)
            .textFieldStyle(KitFieldStyle()).frame(maxWidth: 140)
            .onAppear { words = value.map(JSONValue.format) ?? "" }
            .onChange(of: words) { _, w in
                let n = Double(w.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite && (!whole || abs($0) < 100_000) ? $0 : nil }
                if n != value { value = n }
            }
            .accessibilityIdentifier(id)
    }
}

// MARK: order and groups

struct TableSortPanel<Row>: View {
    let columns: [DataColumn<Row>]
    @Binding var sort: [TableSort]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sort.isEmpty { Text("In the list's own order. Choose what goes first.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(Array(sort.enumerated()), id: \.element.col) { i, s in
                HStack(spacing: 6) {
                    Text(i == 0 ? "By" : "then").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(minWidth: 34, alignment: .leading)
                    Text(name(s.col)).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    Pick(words: TableWays.words(kind(s.col), desc: s.desc), id: "table-sort-dir-\(i)") {
                        Button(TableWays.words(kind(s.col), desc: false)) { change(s) { $0.desc = false } }
                        Button(TableWays.words(kind(s.col), desc: true)) { change(s) { $0.desc = true } }
                    }
                    Spacer(minLength: 0)
                    if i > 0 {
                        Button { if sort.indices.contains(i) { sort.swapAt(i, i - 1) } } label: { Image(systemName: "arrow.up").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).frame(width: 32, height: 32).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("\(name(s.col)) counts more").accessibilityIdentifier("table-sort-up-\(i)")
                    }
                    TakeAway(words: "Don't sort by \(name(s.col))", id: "table-sort-off-\(i)") { sort.removeAll { $0.col == s.col } }
                }
            }
            if sort.count < 5 {
                AddColumn(words: sort.isEmpty ? "Sort by" : "then by", id: "table-sort-add", columns: unsorted) { sort.append(TableSort($0.id, desc: $0.kind == .date)) }
            }
        }
    }
    private var unsorted: [DataColumn<Row>] { let on = Set(sort.map(\.col)); return columns.filter { !on.contains($0.id) } }
    private func name(_ id: String) -> String { columns.first { $0.id == id }?.name ?? "" }
    private func kind(_ id: String) -> TableKind { columns.first { $0.id == id }?.kind ?? .text }
    private func change(_ s: TableSort, _ f: (inout TableSort) -> Void) { if let i = sort.firstIndex(where: { $0.col == s.col }) { f(&sort[i]) } }
}

struct TableGroupPanel<Row>: View {
    let columns: [DataColumn<Row>]
    @Binding var group: [TableGroup]
    let closeAll: (Bool) -> Void

    private var ungrouped: [DataColumn<Row>] { let on = Set(group.map(\.col)); return columns.dropFirst().filter { !on.contains($0.id) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if group.isEmpty { Text("One long list. Choose what to put under headings.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(Array(group.enumerated()), id: \.element.col) { i, g in
                HStack(spacing: 6) {
                    Text(i == 0 ? "By" : "then").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(minWidth: 34, alignment: .leading)
                    Text(name(g.col)).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    if kind(g.col) == .date {
                        Pick(words: TableRules.dateBy.first { $0.0 == g.by }?.1 ?? "Week", id: "table-group-by-\(i)") {
                            ForEach(TableRules.dateBy, id: \.0) { d in Button(d.1) { change(g) { $0.by = d.0 } } }
                        }
                    }
                    Pick(words: TableWays.words(kind(g.col), desc: g.desc), id: "table-group-dir-\(i)") {
                        Button(TableWays.words(kind(g.col), desc: false)) { change(g) { $0.desc = false } }
                        Button(TableWays.words(kind(g.col), desc: true)) { change(g) { $0.desc = true } }
                    }
                    Spacer(minLength: 0)
                    TakeAway(words: "Don't group by \(name(g.col))", id: "table-group-off-\(i)") { group.removeAll { $0.col == g.col } }
                }
            }
            // (the first column is the row's own name: a heading for each row says nothing)
            if group.count < 2 {
                AddColumn(words: group.isEmpty ? "Group by" : "then by", id: "table-group-add", columns: ungrouped) { c in
                    group.append(TableGroup(c.id, by: c.kind == .date ? "week" : nil))
                }
            }
            if !group.isEmpty {
                HStack(spacing: 6) {
                    Button("Close all") { closeAll(true) }.accessibilityIdentifier("table-close-all")
                    Button("Open all") { closeAll(false) }.accessibilityIdentifier("table-open-all")
                }
                .buttonStyle(KitButtonStyle(small: true))
            }
        }
    }
    private func name(_ id: String) -> String { columns.first { $0.id == id }?.name ?? "" }
    private func kind(_ id: String) -> TableKind { columns.first { $0.id == id }?.kind ?? .text }
    private func change(_ g: TableGroup, _ f: (inout TableGroup) -> Void) { if let i = group.firstIndex(where: { $0.col == g.col }) { f(&group[i]) } }
}

/// An order in the column's own words.
enum TableWays {
    static func words(_ k: TableKind, desc: Bool) -> String {
        switch k {
        case .text, .person, .many: return desc ? "Z to A" : "A to Z"
        case .date: return desc ? "Latest first" : "Earliest first"
        case .number: return desc ? "Largest first" : "Smallest first"
        case .choice: return desc ? "Last first" : "In their order"
        case .yesno: return desc ? "Ticked last" : "Ticked first"
        }
    }
}

// MARK: columns

/// Which columns the table shows, in which order: a tap shows or hides one, its arrows move it.
struct TableColumnsPanel<Row>: View {
    let columns: [DataColumn<Row>]
    @Binding var cols: [String]

    var body: some View {
        let off = columns.filter { !cols.contains($0.id) }
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(cols.enumerated()), id: \.element) { i, id in
                if let c = columns.first(where: { $0.id == id }) {
                    line(c, on: true)
                        .overlay(alignment: .trailing) {
                            HStack(spacing: 0) {
                                step("arrow.up", "\(c.name) further left", i > 0) { move(i, -1) }
                                step("arrow.down", "\(c.name) further right", i < cols.count - 1) { move(i, 1) }
                            }
                        }
                }
            }
            if !off.isEmpty {
                Text("Not shown").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).padding(.top, 8)
                ForEach(off) { line($0, on: false) }
            }
        }
    }
    private func line(_ c: DataColumn<Row>, on: Bool) -> some View {
        Button { if !on { cols.append(c.id) } else if cols.count > 1 { cols.removeAll { $0 == c.id } } } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Kit.faint)
                Text(c.name).foregroundStyle(Kit.ink)
                Spacer(minLength: 0)
            }
            .font(.nx(.subheadline)).frame(minHeight: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("table-col-\(c.id)")
    }
    private func step(_ icon: String, _ words: String, _ can: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: icon).font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).frame(width: 32, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!can).opacity(can ? 1 : 0.3).accessibilityLabel(words)
    }
    private func move(_ i: Int, _ by: Int) { if cols.indices.contains(i), cols.indices.contains(i + by) { cols.swapAt(i, i + by) } }
}
