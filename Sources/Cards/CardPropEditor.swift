import SwiftUI
import NexusCore

/// A property itself: its name, its kind, its choices with their colours, off its tag. `tags`: the card's (or the page's) tags that have
/// it; none for a value whose tag was taken off. `clear`: empties it on the card it was opened on. Inside `.cardPop`.
struct CardPropEditor: View {
    let prop: CardProp
    let tags: [CardTag]
    let change: CardChange
    var clear: (() -> Void)?
    let close: () -> Void
    private enum Part: Equatable { case main, kind, choice(String) }
    @State private var part: Part = .main

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch part {
            case .main: main
            case .kind:
                CardEditBack(title: prop.name) { part = .main }
                ForEach(CardProp.Kind.allCases, id: \.self) { k in
                    CardEditRow(title: k.word, icon: k.symbol, on: k == prop.kind, id: "prop-kind-\(k.rawValue)") {
                        part = .main
                        if k != prop.kind { save(CardProp(name: prop.name, kind: k, options: prop.options), "\(prop.name) holds \(k.word.lowercased()) now") }
                    }
                }
            case .choice(let name):
                CardEditBack(title: prop.name) { part = .main }
                if let o = prop.options.first(where: { $0.name == name }) { choice(o) }
            }
        }
    }

    @ViewBuilder private var main: some View {
        if tags.isEmpty {
            Text(prop.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text("No tag of this card has it any more; the value stayed.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } else {
            CardEditBox(value: prop.name, hint: "The property’s name", id: "prop-name") { to in
                change(CardEdits.rename(prop: prop.name, on: tags, to: to), "\(prop.name) is now \(to)")
                close()
            }
            CardEditRow(title: prop.kind.word, icon: prop.kind.symbol, goes: true, id: "prop-kind") { part = .kind }
            if prop.kind.hasChoices {
                CardEditHead(title: "Choices")
                ForEach(prop.options) { o in CardEditRow(title: o.name, dot: o.color, goes: true, id: "prop-option") { part = .choice(o.name) } }
                CardEditBox(value: "", hint: "Add a choice", id: "option-new", adds: true) { name in
                    let more = CardEdits.adding(name, to: prop)
                    if more != prop { save(more, "\(prop.name) can be “\(name)”") }
                }
            }
            Divider().padding(.vertical, 4)
        }
        if let clear { CardEditRow(title: "Empty it on this card", icon: "xmark", id: "prop-clear") { close(); clear() } }
        ForEach(tags) { t in
            CardEditRow(title: "Take it off “\(t.name)”", icon: "trash", id: "prop-off") {
                close()
                change(CardEdits.change(prop.name, on: [t], to: nil), "\(prop.name) is off “\(t.name)”; the cards keep what they had")
            }
        }
    }

    @ViewBuilder private func choice(_ o: CardProp.Option) -> some View {
        CardEditBox(value: o.name, hint: "The choice’s name", id: "option-name") { to in
            part = .main
            change(CardEdits.rename(option: o.name, of: prop.name, on: tags, to: to), "“\(o.name)” is now “\(to)”")
        }
        CardSwatches(color: o.color) { c in
            save(with(prop.options.map { $0.name == o.name ? .init(name: o.name, color: c) : $0 }), "“\(o.name)” is \(c)")
        }
        Divider().padding(.vertical, 4)
        CardEditRow(title: "Remove this choice", icon: "trash", danger: true, id: "option-remove") {
            part = .main
            save(with(prop.options.filter { $0.name != o.name }), "“\(o.name)” is no longer a choice")
        }
    }
    private func with(_ o: [CardProp.Option]) -> CardProp { CardProp(name: prop.name, kind: prop.kind, options: o) }
    private func save(_ p: CardProp, _ said: String) { change(CardEdits.change(prop.name, on: tags, to: p), said) }
}

/// A new property: its name, then what it holds; asks which tag it goes to when there are several. Inside `.cardPop`.
struct CardNewProp: View {
    let tags: [CardTag]
    let change: CardChange
    let close: () -> Void
    @State private var name = ""
    @State private var to = ""
    @FocusState private var naming: Bool

    private var tag: CardTag? { tags.first { $0.name == to } ?? tags.first }
    private var bare: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var wrong: String? {
        if let tag, tag.props.contains(where: { CardLibrary.same($0.name, bare) }) { return "“\(tag.name)” has one by that name." }
        return CardEdits.nameWrong(name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("The property’s name", text: $name)
                .textFieldStyle(KitFieldStyle()).focused($naming).autocorrectionDisabled().submitLabel(.done)
                .onSubmit { make(.text) }
                .onAppear { naming = true }
                .accessibilityIdentifier("prop-new-name")
            if let wrong { Text(wrong).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("prop-new-wrong") }
            if tags.count > 1 {
                CardEditHead(title: "On every card tagged")
                FlowRow {
                    ForEach(tags) { t in
                        Button { to = t.name } label: { CardTagChip(name: t.name, color: t.color, off: t.name != tag?.name).padding(.trailing, 6).frame(minHeight: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityAddTraits(t.name == tag?.name ? .isSelected : [])
                    }
                }
            }
            CardEditHead(title: "What it holds")
            ForEach(CardProp.Kind.allCases, id: \.self) { k in
                CardEditRow(title: k.word, icon: k.symbol, id: "prop-new-\(k.rawValue)") { make(k) }
            }
        }
    }
    private func make(_ kind: CardProp.Kind) {
        guard !bare.isEmpty, wrong == nil, let tag else { naming = true; return }
        close()
        change([CardEdits.save(tag, props: tag.props + [CardProp(name: bare, kind: kind)])], "“\(tag.name)” cards have \(bare) now")
    }
}
