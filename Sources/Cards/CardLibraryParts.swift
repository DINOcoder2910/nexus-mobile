import SwiftUI
import NexusCore

// What the tag and property editors are made of (nexus desktop/src/brain/props.tsx): a tag's chip and colours, the list with a find
// box, the row of an editor, a name to change. Every editor here opens with `.cardPop` and changes things through a `CardChange`.

/// Makes changes: several commands are one change with one Undo; the words say what was done. `CardStore.changer` makes one.
typealias CardChange = @MainActor ([CardCommand], String) -> Void

extension CardStore {
    /// The library's own way to change cards. A screen that shows a card itself also shows the change on it (CardPageModel).
    func changer(_ store: NexusStore) -> CardChange { { [weak self] c, said in self?.change(c, said, store) } }
}

/// A tag, or a choice of a property, in its own colour. What a press does is its place's: put it in a Button or a Menu.
struct CardTagChip: View {
    let name: String
    var color = "grey"
    /// not picked: no colour of its own
    var off = false
    var body: some View {
        Text(name)
            .font(.nx(.subheadline, .medium))
            .foregroundStyle(off ? Kit.muted : CardTint.ink(color))
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(off ? Kit.rests : CardTint.dot(color).opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

extension CardProp.Kind {
    var word: String {
        switch self {
        case .text: "Words"
        case .number: "Number"
        case .date: "Date"
        case .choice: "One choice"
        case .many: "Several choices"
        case .yesno: "Yes or no"
        case .link: "Link"
        case .card: "Cards"
        }
    }
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .number: "number"
        case .date: "calendar"
        case .choice: "tag"
        case .many: "list.bullet"
        case .yesno: "checkmark.square"
        case .link: "link"
        case .card: "note.text"
        }
    }
    var hasChoices: Bool { self == .choice || self == .many }
}

extension View {
    /// An editor over what opened it: a popover on the iPad, a sheet on the iPhone.
    func cardPop<Inside: View>(_ shown: Binding<Bool>, @ViewBuilder _ inside: @escaping () -> Inside) -> some View {
        popover(isPresented: shown) {
            CardPopBox(inside: inside())
        }
    }
}

private struct CardPopBox<Inside: View>: View {
    let inside: Inside
    /// how tall what is inside is: a popover is that tall, so its last line isn't cut (past 600 points it scrolls)
    @State private var tall: CGFloat = 420
    var body: some View {
        ScrollView {
            inside.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minWidth: 300, idealWidth: 330, minHeight: 200, idealHeight: min(600, max(200, tall)))
            .background(Kit.paper)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }
}

/// One line of an editor.
struct CardEditRow: View {
    let title: String
    var icon: String?
    var dot: String?
    var sub: String?
    var on = false
    var goes = false
    var danger = false
    var id: String
    let press: () -> Void
    var body: some View {
        Button(role: danger ? .destructive : nil, action: press) {
            HStack(spacing: 10) {
                if let dot { Circle().fill(CardTint.dot(dot)).frame(width: 11, height: 11).frame(width: 22) }
                else if let icon { Image(systemName: icon).font(.system(size: 15)).foregroundStyle(danger ? Theme.late : Kit.muted).frame(width: 22) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.nx(.body)).foregroundStyle(danger ? Theme.late : Kit.ink).multilineTextAlignment(.leading)
                    if let sub { Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent) }
                if goes { Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.faint) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// A small heading inside an editor.
struct CardEditHead: View {
    let title: String
    var body: some View { Text(title).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).padding(.top, 10).accessibilityAddTraits(.isHeader) }
}

/// Back to the first page of an editor.
struct CardEditBack: View {
    let title: String
    let press: () -> Void
    var body: some View {
        Button(action: press) { Label(title, systemImage: "chevron.left").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityIdentifier("card-edit-back")
    }
}

/// A box in an editor. `save` hears what was typed on Return, and as the box goes away or is left.
struct CardEditBox: View {
    let value: String
    let hint: String
    var id: String
    var takesFocus = false
    /// empties itself for the next one (Add a choice); else nothing typed puts the old words back
    var adds = false
    /// nothing typed is an answer too (a value is emptied)
    var mayEmpty = false
    var keys: UIKeyboardType = .default
    let save: (String) -> Void
    @State private var typed = ""
    @State private var kept: String?
    @FocusState private var inBox: Bool

    var body: some View {
        TextField(hint, text: $typed)
            .textFieldStyle(KitFieldStyle())
            .focused($inBox)
            .keyboardType(keys)
            .textInputAutocapitalization(keys == .default ? .sentences : .never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit(keep)
            .onAppear { typed = value; kept = value; if takesFocus { inBox = true } }
            .onChange(of: value) { _, v in if !inBox || typed == kept { typed = v }; kept = v }
            .onChange(of: inBox) { _, on in if !on { keep() } }
            .onDisappear(perform: keep)
            .accessibilityIdentifier(id)
    }

    private func keep() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if adds { typed = ""; if !t.isEmpty { save(t) }; return }
        if t.isEmpty, !mayEmpty { typed = kept ?? value; return }
        guard t != (kept ?? value) else { return }
        kept = t
        save(t)
    }
}

/// The eight colours of a tag or a choice.
struct CardSwatches: View {
    let color: String
    let pick: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 0)], alignment: .leading, spacing: 0) {
            ForEach(CardEdits.colors, id: \.self) { c in
                Button { pick(c) } label: {
                    Circle().fill(CardTint.dot(c)).frame(width: 22, height: 22)
                        .padding(4)
                        .overlay { if c == color { Circle().strokeBorder(Kit.ink, lineWidth: 2) } }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CardTint.title(c))
                .accessibilityAddTraits(c == color ? .isSelected : [])
                .accessibilityIdentifier("tag-color-\(c)")
            }
        }
        .padding(.leading, -8)
    }
}

/// Type to find, press to pick; what was typed is offered as a new one when nothing has that name. Ids: `<id>-find`, `<id>-row`, `<id>-make`.
struct CardPickList: View {
    struct Row: Identifiable { let id: String, title: String; var dot: String?; var icon: String?; var sub: String?; var on = false }
    let id: String
    let hint: String
    let rows: [Row]
    /// its own finding (the cards'); else the rows' names are searched
    var find: ((String) -> [Row])?
    var none = "Nothing by that name."
    var makeWord = "Make"
    var make: ((String) -> Void)?
    /// a second button on a row
    var side: ((Row) -> Void)?
    let pick: (Row) -> Void
    @State private var typed = ""
    @FocusState private var finding: Bool

    private var found: [Row] {
        if let find { return find(typed) }
        let q = CardNames.fold(typed)
        guard !q.isEmpty else { return rows }
        var hits: [(at: Int, fits: Int, row: Row)] = []
        for (i, r) in rows.enumerated() {
            let f: Int = CardNames.fits(CardNames.fold(r.title), q)
            if f > 0 { hits.append((at: i, fits: f, row: r)) }
        }
        hits.sort { a, b in a.fits == b.fits ? a.at < b.at : a.fits > b.fits }
        return hits.map(\.row)
    }

    var body: some View {
        let found = found, name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let makes = make != nil && !name.isEmpty && !found.contains { CardNames.fold($0.title) == CardNames.fold(name) }
        VStack(alignment: .leading, spacing: 2) {
            TextField(hint, text: $typed)
                .textFieldStyle(KitFieldStyle())
                .focused($finding)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { if let f = found.first, !name.isEmpty { choose(f) } else if makes { made(name) } }
                .accessibilityIdentifier(id + "-find")
                .padding(.bottom, 6)
            ForEach(found) { r in
                HStack(spacing: 0) {
                    CardEditRow(title: r.title, icon: r.icon, dot: r.dot, sub: r.sub, on: r.on, id: id + "-row") { choose(r) }
                    if let side {
                        Button { side(r) } label: { Image(systemName: "ellipsis").foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Change \(r.title)").accessibilityIdentifier(id + "-side")
                    }
                }
            }
            if makes { CardEditRow(title: "\(makeWord) “\(name)”", icon: "plus", id: id + "-make") { made(name) } }
            if found.isEmpty, !makes { Text(none).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.vertical, 10) }
        }
        // (an iPhone's keyboard would cover half the sheet before he has seen the list)
        .onAppear { if !Device.isPhone { finding = true } }
    }
    private func choose(_ r: Row) { typed = ""; pick(r) }
    private func made(_ name: String) { typed = ""; make?(name) }
}
