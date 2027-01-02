import SwiftUI
import NexusCore

/// How a property's value on some cards is changed: the commands and the words for them, the same from a card's page, a table's cell
/// and a bar over several cards. `tags`: those whose property it is (a choice that isn't there yet is added to each).
struct CardValueSave {
    let prop: CardProp
    let ids: [String]
    let tags: [CardTag]
    let change: CardChange

    @MainActor func set(_ v: JSONValue) {
        let words = prop.kind == .card ? CardLibraryColumns.asList(v).map(CardValueWords.card).joined(separator: ", ") : CardLibraryColumns.asWords(v)
        let said = v == .null ? "\(prop.name) is empty" : "\(prop.name): \(words)"
        change([.set(ids, props: [(prop.name, v)])], ids.count == 1 ? said : said + " on \(ids.count) cards")
    }
    @MainActor func make(_ choice: String, then v: JSONValue) {
        change(CardEdits.change(prop.name, on: tags, to: CardEdits.adding(choice, to: prop)) + [.set(ids, props: [(prop.name, v)])], "\(prop.name): \(CardLibraryColumns.asWords(v))")
    }
}

enum CardValueWords {
    @MainActor static func card(_ id: String) -> String {
        switch CardStore.shared.titleOf(id) {
        case .now(let t): return t.isEmpty ? "Untitled" : t
        case .gone: return "A card that is gone"
        case .unread: return "Card"
        }
    }
}

/// One property's value, edited: what a press on it opens, on a card's page, from a table's cell or for several cards at once. The same
/// shape for every kind. Inside `.cardPop`; `value` is what the cards have now (nil for none, or when they differ).
struct CardValueEditor: View {
    let value: JSONValue?
    let save: CardValueSave
    let close: () -> Void
    /// shown before the library is read again
    @State private var now: JSONValue?

    private var prop: CardProp { save.prop }
    private var on: [String] { CardLibraryColumns.asList(now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(prop.name, systemImage: prop.kind.symbol).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).padding(.bottom, 4)
            // a value that doesn't fit its kind, as the words it is
            if !prop.kind.hasChoices, prop.kind != .card, let odd = CardLibraryColumns.fitted(prop.kind, now).words {
                Text("“\(odd)” isn’t \(prop.kind == .number ? "a number" : prop.kind == .date ? "a day" : "a yes or no").").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            switch prop.kind {
            case .text, .number, .link: typed
            case .date: day
            case .yesno:
                CardEditRow(title: "Yes", icon: "checkmark.square", on: now?.bool == true, id: "value-yes") { set(.bool(true)); close() }
                CardEditRow(title: "No", icon: "square", on: now?.bool == false, id: "value-no") { set(.bool(false)); close() }
            case .choice, .many: choices
            case .card: cards
            }
            if let now, now != .null, now != .string("") {
                Divider().padding(.vertical, 4)
                CardEditRow(title: "Empty it", icon: "xmark", id: "value-empty") { set(.null); close() }
            }
        }
        .onAppear { now = value }
        .onChange(of: value) { _, v in now = v }
    }

    private func set(_ v: JSONValue) {
        now = v == .null ? nil : v
        save.set(v)
    }

    private var typed: some View {
        CardEditBox(value: CardLibraryColumns.asWords(value), hint: prop.kind == .link ? "The address" : prop.kind == .number ? "A number" : "Words", id: "value-in",
                    takesFocus: true, mayEmpty: true, keys: prop.kind == .number ? .numbersAndPunctuation : prop.kind == .link ? .URL : .default) { t in
            set(prop.kind == .number ? CardEdits.number(t) : t.isEmpty ? .null : .string(t))
        }
        .onSubmit(close)
    }

    private var day: some View {
        DatePicker(prop.name, selection: Binding(get: { now?.string.flatMap { Days.date($0) } ?? Days.date(Days.today()) ?? Date() }, set: { set(.string(Days.iso($0))); close() }), displayedComponents: .date)
            .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent)
            .accessibilityIdentifier("value-day")
    }

    private var choices: some View {
        let many = prop.kind == .many
        // (one it has that is no choice of the property any more is listed too)
        let all = prop.options + on.filter { n in !prop.options.contains { $0.name == n } }.map { .init(name: $0, color: "grey") }
        return CardPickList(id: "choice", hint: save.tags.isEmpty ? "Find a choice" : "Find or make a choice",
                            rows: all.map { .init(id: $0.name, title: $0.name, dot: $0.color, on: on.contains($0.name)) },
                            none: "No choices yet. Type one to make it.",
                            make: save.tags.isEmpty ? nil : { n in
                                let v: JSONValue = many ? .array((on + [n]).map { .string($0) }) : .string(n)
                                now = v
                                save.make(n, then: v)
                                if !many { close() }
                            },
                            pick: { r in
                                if many { list(r.on ? on.filter { $0 != r.id } : on + [r.id]) } else { set(r.on ? .null : .string(r.id)); close() }
                            })
    }
    private func list(_ l: [String]) { set(l.isEmpty ? .null : .array(l.map { .string($0) })) }

    private var cards: some View {
        CardPickList(id: "pick-card", hint: "Find a card", rows: [], find: { q in
            let hits = CardStore.shared.find(q).prefix(12).map { c in
                CardPickList.Row(id: c.id, title: c.title.isEmpty ? "Untitled" : c.title, icon: "note.text", sub: c.tags.isEmpty ? nil : c.tags.joined(separator: ", "), on: on.contains(c.id))
            }
            if !q.trimmingCharacters(in: .whitespaces).isEmpty { return hits }
            return on.map { .init(id: $0, title: CardValueWords.card($0), icon: "note.text", on: true) } + hits.filter { !$0.on }
        }, none: "No card by that name.", makeWord: "New card", make: { name in
            Task { @MainActor in
                // (its own line of Undo would come and go under the value's)
                guard let store = CardStore.shared.data, let id = await CardStore.shared.change([CardCommand("cardNew", [("title", .string(name)), ("text", .string(""))])], nil, store).value?.first?["id"]?.string else { return }
                list(on + [id])
            }
        }, pick: { r in list(r.on ? on.filter { $0 != r.id } : on + [r.id]) })
    }
}

/// A property's value where it stands: words, a number and an address are typed in place, yes or no is ticked, the rest opens its
/// editor; a card and a link open with a press.
struct CardValueRow: View {
    let row: CardPropRow
    let ids: [String]
    let change: CardChange
    let go: (Screen) -> Void
    @State private var open = false
    @State private var typing = false
    @Environment(\.openURL) private var openURL

    private var prop: CardProp { row.prop }
    private var save: CardValueSave { CardValueSave(prop: prop, ids: ids, tags: row.tags, change: change) }

    var body: some View {
        let fit = CardLibraryColumns.fitted(prop.kind, row.value), words = CardLibraryColumns.asWords(row.value)
        Group {
            switch prop.kind {
            case .yesno where fit.words == nil:
                Toggle(isOn: Binding(get: { row.value?.bool == true }, set: { save.set($0 ? .bool(true) : .null) })) { EmptyView() }
                    .labelsHidden().tint(Theme.accent).accessibilityLabel(prop.name).accessibilityIdentifier("prop-yes")
            case .choice, .many:
                opener {
                    if words.isEmpty { empty } else {
                        FlowRow { ForEach(CardLibraryColumns.asList(row.value), id: \.self) { n in
                            CardTagChip(name: n, color: prop.options.first { $0.name == n }?.color ?? "grey").padding(.trailing, 6).padding(.vertical, 3)
                        } }
                    }
                }
            case .card: cards
            case .link where !words.isEmpty && !typing: link(words)
            case .text, .number, .link: typed(words)
            case .date where fit.words == nil:
                opener { if words.isEmpty { empty } else { Text(TableDay.words(today: Days.today())(words)).font(.nx(.body)).foregroundStyle(Kit.ink) } }
            case .date, .yesno: opener { Text(words).font(.nx(.body)).foregroundStyle(Kit.ink) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .cardPop($open) { CardValueEditor(value: row.value, save: save, close: { open = false }) }
    }

    private var empty: some View { Text("Empty").font(.nx(.body)).foregroundStyle(Kit.faint) }

    private func opener<Inside: View>(@ViewBuilder _ inside: () -> Inside) -> some View {
        Button { open = true } label: { inside().frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(prop.name): \(CardLibraryColumns.asWords(row.value).isEmpty ? "Empty" : CardLibraryColumns.asWords(row.value))")
            .accessibilityIdentifier("prop-open-\(prop.name)")
    }

    private func typed(_ words: String) -> some View {
        CardInlineBox(value: words, name: prop.name, number: prop.kind == .number, address: prop.kind == .link, takesFocus: typing) { t in
            save.set(prop.kind == .number ? CardEdits.number(t) : t.isEmpty ? .null : .string(t))
        } left: { typing = false }
    }

    private func link(_ words: String) -> some View {
        HStack(spacing: 0) {
            Button {
                let whole = words.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) == nil ? "https://" + words : words
                if let u = URL(string: whole) { openURL(u) }
            } label: {
                Text(words.replacingOccurrences(of: #"^https?://(www\.)?|/$"#, with: "", options: .regularExpression)).underline().lineLimit(1).truncationMode(.middle)
                    .font(.nx(.body)).foregroundStyle(Kit.ink).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("prop-link")
            Button { typing = true } label: { Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Change \(prop.name)").accessibilityIdentifier("prop-link-edit")
        }
    }

    private var cards: some View {
        let on = CardLibraryColumns.asList(row.value)
        return FlowRow {
            ForEach(on, id: \.self) { id in
                Button { go(.card(id)) } label: {
                    Text(CardValueWords.card(id)).underline().font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(1).padding(.trailing, 12).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("prop-card")
            }
            Button { open = true } label: {
                Group { if on.isEmpty { empty } else { Image(systemName: "plus").font(.system(size: 14)).foregroundStyle(Kit.muted) } }
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("\(prop.name): pick cards").accessibilityIdentifier("prop-open-\(prop.name)")
        }
    }
}

/// Typed where it stands, without a box round it; saved on Return, when it is left and when the page goes.
private struct CardInlineBox: View {
    let value: String
    let name: String
    let number: Bool
    let address: Bool
    let takesFocus: Bool
    let save: (String) -> Void
    let left: () -> Void
    @State private var typed = ""
    @State private var kept: String?
    @FocusState private var inBox: Bool

    var body: some View {
        TextField("Empty", text: $typed)
            .font(.nx(.body)).foregroundStyle(Kit.ink)
            .focused($inBox)
            .keyboardType(number ? .numbersAndPunctuation : address ? .URL : .default)
            .textInputAutocapitalization(address ? .never : .sentences)
            .autocorrectionDisabled(address || number)
            .submitLabel(.done)
            .frame(maxWidth: .infinity, minHeight: 44)
            .onAppear { typed = value; kept = value; if takesFocus { inBox = true } }
            .onChange(of: value) { _, v in if !inBox || typed == kept { typed = v }; kept = v }
            .onChange(of: inBox) { _, on in if !on { keep(); left() } }
            .onDisappear(perform: keep)
            .accessibilityLabel(name)
            .accessibilityIdentifier("prop-in-\(name)")
    }
    private func keep() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (kept ?? value).trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        kept = t
        save(t)
    }
}

/// A card's properties: each name (a press: the property itself) with its value, then + Property.
struct CardPropRows: View {
    let ids: [String]
    let rows: [CardPropRow]
    let tags: [CardTag]
    let change: CardChange
    let go: (Screen) -> Void
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { r in CardPropLine(row: r, ids: ids, change: change, go: go) }
            if !tags.isEmpty {
                Button { adding = true } label: { Label("Property", systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityIdentifier("prop-add")
                    .cardPop($adding) { CardNewProp(tags: tags, change: change, close: { adding = false }) }
            }
        }
    }
}

private struct CardPropLine: View {
    let row: CardPropRow
    let ids: [String]
    let change: CardChange
    let go: (Screen) -> Void
    @State private var editing = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { editing = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: row.prop.kind.symbol).font(.system(size: 13)).frame(width: 20)
                    Text(row.prop.name).font(.nx(.subheadline)).lineLimit(1)
                }
                .foregroundStyle(Kit.muted)
                .frame(width: Device.isPhone ? 122 : 168, alignment: .leading)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("The property \(row.prop.name)")
            .accessibilityIdentifier("prop-name-\(row.prop.name)")
            .cardPop($editing) {
                CardPropEditor(prop: row.prop, tags: row.tags, change: change,
                               clear: row.value == nil ? nil : { CardValueSave(prop: row.prop, ids: ids, tags: row.tags, change: change).set(.null) },
                               close: { editing = false })
            }
            CardValueRow(row: row, ids: ids, change: change, go: go)
        }
    }
}
