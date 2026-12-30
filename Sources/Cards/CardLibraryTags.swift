import SwiftUI
import NexusCore

/// An editor asked for on the library's page, and what on the page it stands at.
struct CardAsk: Equatable {
    enum What: Equatable { case tags([String]), value(String, [String]), prop(String), newProp, tag(String), newTag }
    let what: What, at: String
    init(_ what: What, at: String) { self.what = what; self.at = at }
}

/// Opens what was asked for at this place.
struct CardAskPop: ViewModifier {
    let at: String
    @Binding var ask: CardAsk?
    let tag: CardTag?
    let change: CardChange
    let renamed: (_ from: String, _ to: String) -> Void
    let newTag: (String) -> Void

    func body(content: Content) -> some View {
        content.cardPop(Binding(get: { ask?.at == at }, set: { if !$0, ask?.at == at { ask = nil } })) {
            if let ask { CardAskView(what: ask.what, tag: tag, change: change, renamed: renamed, newTag: newTag, close: { self.ask = nil }) }
        }
    }
}

/// The editor itself, with what the cards have now. `tag`: whose properties they are.
struct CardAskView: View {
    let what: CardAsk.What
    let tag: CardTag?
    let change: CardChange
    let renamed: (_ from: String, _ to: String) -> Void
    var newTag: (String) -> Void = { _ in }
    let close: () -> Void

    var body: some View {
        let lib = CardStore.shared.library, tag = tag.flatMap { lib?.tag($0.name) } ?? tag
        switch what {
        case .tags(let ids):
            let l = these(ids, lib)
            CardTagPicker(ids: ids, on: l.first?.tags.filter { t in l.allSatisfy { $0.has(tag: t) } } ?? [], change: change)
        case .value(let name, let ids):
            if let p = tag?.props.first(where: { $0.name == name }) {
                let l = these(ids, lib), first = l.first?.value(name)
                CardValueEditor(value: l.allSatisfy { $0.value(name) == first } ? first : nil, save: CardValueSave(prop: p, ids: ids, tags: [tag].compactMap { $0 }, change: change), close: close)
            }
        case .prop(let name):
            if let tag, let p = tag.props.first(where: { $0.name == name }) { CardPropEditor(prop: p, tags: [tag], change: change, close: close) }
        case .newProp: CardNewProp(tags: [tag].compactMap { $0 }, change: change, close: close)
        case .tag(let name):
            if let t = lib?.tag(name) { CardTagEditor(tag: t, change: change, renamed: { renamed(t.name, $0) }, close: close) }
        case .newTag:
            VStack(alignment: .leading, spacing: 8) {
                CardEditBox(value: "", hint: "The tag’s name", id: "cards-new-tag-name", takesFocus: true, adds: true) { n in
                    close()
                    newTag(n)
                }
                Text("Then drag cards onto it, or tag them from their menu.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }
    private func these(_ ids: [String], _ lib: CardLibrary?) -> [LibraryCard] {
        let set = Set(ids)
        return lib?.cards.filter { set.contains($0.id) } ?? []
    }
}

/// The tags beside the cards on a wide iPad. Cards dropped on one get it; held, it opens its name and colour.
struct CardTagList: View {
    let tags: [CardTag]
    let all: Int, bare: Int
    let count: (String) -> Int
    let at: CardsPlace
    @Binding var ask: CardAsk?
    let choose: (CardsPlace) -> Void
    let drop: (_ tag: String, _ ids: [String]) -> Void
    let pop: (_ at: String, _ tag: CardTag?) -> CardAskPop
    @State private var over: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                line(.all, "All cards", nil, all)
                ForEach(tags) { t in
                    line(.tag(t.name), t.name, t.color, count(t.name))
                        .background(over == t.name ? CardTint.dot(t.color).opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .onDrop(of: [.plainText, .utf8PlainText, .text], isTargeted: Binding(get: { over == t.name }, set: { on in if on { over = t.name } else if over == t.name { over = nil } })) { dropped in
                            TableCarry.land(dropped) { drop(t.name, $0) }
                        }
                        .contextMenu { Button { ask = CardAsk(.tag(t.name), at: "tag-" + t.name) } label: { Label("Name and colour…", systemImage: "pencil") }.accessibilityIdentifier("cards-tag-change") }
                        .modifier(pop("tag-" + t.name, t))
                }
                if !tags.isEmpty, bare > 0 || at == .untagged { line(.untagged, "Not tagged", nil, bare) }
                Button { ask = CardAsk(.newTag, at: "new-tag") } label: {
                    Label("New tag", systemImage: "plus").font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("cards-new-tag").modifier(pop("new-tag", nil))
            }
            .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards-tags")
    }

    private func line(_ to: CardsPlace, _ words: String, _ color: String?, _ n: Int) -> some View {
        let on = CardTagStrip.same(at, to)
        return Button { choose(to) } label: {
            HStack(spacing: 9) {
                if let color { Circle().fill(CardTint.dot(color)).frame(width: 9, height: 9) }
                Text(words).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(n)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(words), \(n)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(CardTagStrip.id(to))
    }
}

/// The tags in one line over the cards, on an iPhone and in a narrow window.
struct CardTagStrip: View {
    let tags: [CardTag]
    let all: Int, bare: Int
    let count: (String) -> Int
    let at: CardsPlace
    @Binding var ask: CardAsk?
    let choose: (CardsPlace) -> Void
    let pop: (_ at: String, _ tag: CardTag?) -> CardAskPop

    static func id(_ p: CardsPlace) -> String {
        switch p {
        case .all: "cards-all"
        case .untagged: "cards-untagged"
        case .tag(let t): "cards-tag-\(t)"
        }
    }
    static func same(_ a: CardsPlace, _ b: CardsPlace) -> Bool {
        if let x = a.tag, let y = b.tag { return CardLibrary.same(x, y) }
        return a == b
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip(.all, "All cards", nil, all)
                    ForEach(tags) { t in
                        chip(.tag(t.name), t.name, t.color, count(t.name))
                            .contextMenu { Button { ask = CardAsk(.tag(t.name), at: "tag-" + t.name) } label: { Label("Name and colour…", systemImage: "pencil") } }
                            .modifier(pop("tag-" + t.name, t))
                    }
                    if !tags.isEmpty, bare > 0 || at == .untagged { chip(.untagged, "Not tagged", nil, bare) }
                    Button { ask = CardAsk(.newTag, at: "new-tag") } label: { Image(systemName: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("New tag").accessibilityIdentifier("cards-new-tag").modifier(pop("new-tag", nil))
                }
            }
            .onAppear { proxy.scrollTo(Self.id(at)) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards-tags")
    }

    private func chip(_ to: CardsPlace, _ words: String, _ color: String?, _ n: Int) -> some View {
        let on = Self.same(at, to)
        return Button { choose(to) } label: {
            HStack(spacing: 6) {
                if let color { Circle().fill(CardTint.dot(color)).frame(width: 8, height: 8) }
                Text(words).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1)
                Text("\(n)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .padding(.horizontal, 12).frame(minHeight: 34)
            .background(on ? Kit.selected : Kit.rests, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(Self.id(to))
        .accessibilityLabel("\(words), \(n)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(Self.id(to))
    }
}
