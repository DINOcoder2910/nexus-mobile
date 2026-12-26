import SwiftUI
import NexusCore

/// What a table can do besides showing its rows: `TableSpec(…, more: TableMore(…))`. Its views then say how they are laid out (a list, a
/// table, columns by a choice), and each part left out isn't offered.
struct TableMore<Row> {
    /// another number when the columns read something else than before
    var turn = 0
    /// the column the columns look goes by where a view names none
    var usualBy: String?
    /// whether a row can be moved to another choice of this column; its choices without rows then stand there too
    var moves: (DataColumn<Row>) -> Bool = { _ in false }
    /// the rows get this choice ("" for none)
    var move: ([Row], DataColumn<Row>, _ to: String) -> Void = { _, _, _ in }
    /// a new row, starting with these values by column id
    var add: (([(String, JSONValue)]) -> Void)?
    var addWords = "New"
    /// a choice's colour by its mark, where it isn't the app's own
    var tint: ((String) -> Color)?
    /// how a cell looks, where words won't do (chips)
    var shows: ((Row, DataColumn<Row>) -> AnyView?)?
    /// a cell of this column opens an editor where it stands
    var edits: (DataColumn<Row>) -> Bool = { _ in false }
    var editor: ((Row, DataColumn<Row>, _ close: @escaping () -> Void) -> AnyView)?
    /// lies behind a row and carries what its hold menu opens
    var anchor: ((Row) -> AnyView)?
    /// more for a heading's menu, and what that opens
    var headItems: ((DataColumn<Row>) -> AnyView?)?
    var headAnchor: ((DataColumn<Row>) -> AnyView)?
    /// after the last heading (a +)
    var endHead: AnyView?
    /// dragged, a row is these ids, and these words to any other place
    var carries: ((Row) -> (ids: [String], words: String))?

    func color(_ mark: String, _ key: String) -> Color { tint?(mark) ?? TableMark.color(mark, key) }
}

/// Rows on their way under a finger: which ones, for the app's own places to drop them. What is dropped must be what was lifted here.
@MainActor
enum TableCarry {
    private static var ids: [String] = [], words = ""

    static func lift(_ it: (ids: [String], words: String)) -> NSItemProvider {
        (ids, words) = it
        return NSItemProvider(object: it.words as NSString)
    }
    static func land(_ dropped: [NSItemProvider], _ then: @escaping @MainActor ([String]) -> Void) -> Bool {
        let mine = ids, said = words
        guard !mine.isEmpty, let p = dropped.first, p.canLoadObject(ofClass: NSString.self) else { return false }
        _ = p.loadObject(ofClass: NSString.self) { got, _ in
            let same = (got as? NSString).map { $0 as String } == said
            Task { @MainActor in
                if same { then(mine) }
            }
        }
        return true
    }
}

extension View {
    /// Picked up by a long press, a row can be dropped where its table lets it.
    @ViewBuilder
    func carried<Row>(_ row: Row, _ more: TableMore<Row>?) -> some View {
        if let carries = more?.carries { onDrag { TableCarry.lift(carries(row)) } } else { self }
    }
}

/// The columns look: the rows under each choice of one column, side by side. A row dragged to another column gets that choice, as from
/// Move to in its hold menu. An iPhone shows one column with the next one looking in.
struct TableBoard<Row: Identifiable & Equatable, HoldMenu: View>: View where Row.ID == String {
    let spec: TableSpec<Row>
    let more: TableMore<Row>
    let got: TableMemo<Row>.Answer
    let look: TableLook
    let slim: Bool
    @ViewBuilder let menu: (Row) -> HoldMenu
    @State private var over: String?

    var body: some View {
        if let p = got.placed {
            GeometryReader { g in
                let n = CGFloat(max(1, p.places.count)), side: CGFloat = slim ? 16 : 0
                let wide = slim ? min(g.size.width * 0.84, 360) : min(340, max(250, (g.size.width - (n - 1) * 12) / n))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(p.places) { place in column(place, p).frame(width: wide, height: g.size.height) }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, side, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .accessibilityIdentifier("table-columns-look")
            }
        }
    }

    private func column(_ place: TablePlace<Row>, _ p: TablePlaces<Row>) -> some View {
        let can = more.moves(p.col.col), tint = place.mark.map { more.color($0, place.id) } ?? Kit.faint
        let facts = got.shown.cols.filter { $0.col.kind != .text && $0.col.id != p.col.col.id && $0.col.id != spec.columns.first?.id }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(tint).frame(width: 9, height: 9)
                Text(place.name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Text("\(place.rows.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(.leading, 14).padding(.trailing, 8).frame(minHeight: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(place.name) · \(place.rows.count)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("table-column-head-\(place.id)")
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(place.rows) { r in card(r, place, p, facts, can) }
                    if let add = more.add {
                        Button { add(TableRules.startValues(look, got.ctx, place: (col: p.col.col.id, id: place.id))) } label: {
                            Label(more.addWords, systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.leading, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(more.addWords) in \(place.name)")
                        .accessibilityIdentifier("table-column-add-\(place.id)")
                    }
                }
                .padding(.horizontal, 8)
                // (what floats at the foot never lies over the last one)
                .padding(.bottom, 76)
            }
        }
        .background(tint.opacity(over == place.id ? 0.22 : 0.09), in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .contentShape(Rectangle())
        .onDrop(of: can ? [.plainText, .utf8PlainText, .text] : [], isTargeted: Binding(get: { over == place.id }, set: { on in
            withAnimation(Kit.snap) { if on { over = place.id } else if over == place.id { over = nil } }
        })) { dropped in
            TableCarry.land(dropped) { ids in
                let set = Set(ids), rows = p.places.filter { $0.id != place.id }.flatMap(\.rows).filter { set.contains($0.id) }
                if !rows.isEmpty { more.move(rows, p.col.col, place.id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table-column-\(place.id)")
    }

    private func card(_ r: Row, _ place: TablePlace<Row>, _ p: TablePlaces<Row>, _ facts: [TableReady<Row>], _ can: Bool) -> some View {
        let title = spec.columns.first.flatMap { got.ctx.by[$0.id] }.map { TableRules.text(r, $0, got.ctx) } ?? ""
        let said = facts.filter { !TableRules.text(r, $0, got.ctx).isEmpty }.prefix(4)
        return Button { spec.open?(r) } label: {
            HStack(alignment: .top, spacing: 8) {
                if let tick = spec.tick { tick(r).allowsHitTesting(false) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(3).multilineTextAlignment(.leading)
                    if !said.isEmpty {
                        FlowRow { ForEach(Array(said), id: \.col.id) { c in fact(r, c).padding(.trailing, 8).padding(.vertical, 2) } }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { more.anchor?(r) }
        .carried(r, more)
        .contextMenu {
            if can {
                Menu {
                    ForEach(p.places.filter { $0.id != place.id }) { to in
                        Button(to.name) { more.move([r], p.col.col, to.id) }.accessibilityIdentifier("table-move-\(to.id)")
                    }
                } label: { Label("Move to…", systemImage: "arrow.right.square") }
            }
            menu(r)
        }
        .accessibilityIdentifier("table-card-\(r.id)")
    }

    @ViewBuilder private func fact(_ r: Row, _ c: TableReady<Row>) -> some View {
        if let own = more.shows?(r, c.col) { own } else {
            let words = TableRules.text(r, c, got.ctx)
            // (a yes is the column's name, a number says what it counts)
            Text(c.col.kind == .yesno && words == "Yes" ? c.col.name : c.col.kind == .number ? "\(c.col.name) \(words)" : words)
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).padding(.vertical, 3)
        }
    }
}

/// A cell that is changed where it stands: a press opens its editor.
struct TableCellPress<Inside: View>: View {
    let name: String, words: String, id: String
    let editor: (_ close: @escaping () -> Void) -> AnyView
    @ViewBuilder let inside: () -> Inside
    @State private var open = false

    var body: some View {
        Button { open = true } label: { inside().frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name): \(words.isEmpty ? "Empty" : words)")
            .accessibilityIdentifier(id)
            .cardPop($open) { editor { open = false } }
    }
}
