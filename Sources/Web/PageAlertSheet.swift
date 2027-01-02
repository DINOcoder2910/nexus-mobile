import SwiftUI
import NexusCore

/// What the sheet is about: a page to be told of, or an alert being changed.
struct PageAlertAsk: Identifiable {
    var url: String
    var title: String
    var alert: PageAlerts.Alert?
    var id: String { alert?.id ?? url }
}

/// "Tell me when this changes…" (the laptop's, Dec 27 2026): the page is read once, and only the choices that fit it are offered, with
/// the price or stock now beside them. A page that can't be watched says why instead.
struct PageAlertSheet: View {
    let ask: PageAlertAsk
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var look: PageAlerts.Look?
    @State private var draft = PageAlerts.Draft(.any)
    @State private var problem: String?
    @State private var saving = false
    @State private var picking = false
    @State private var round = 0
    @FocusState private var typing: Bool

    private var title: String { ask.alert?.title ?? (look?.title.isEmpty == false ? look!.title : ask.title) }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.isEmpty ? WebLists.site(ask.url) : title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                        Text(WebLists.site(ask.url)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("page-alert-page")
                }
                if let look {
                    if let why = look.why {
                        ProblemNote(what: why, id: "page-alert-why", action: again).bareRow()
                    } else {
                        choices(look)
                        rest
                    }
                } else if let problem {
                    ProblemNote(what: problem, id: "page-alert-why", action: again).bareRow()
                } else {
                    LoadingNote(what: "Reading the page", now: true).bareRow()
                }
            }
            .navigationTitle(ask.alert == nil ? "Tell me when this changes" : "Change page alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("page-alert-cancel") }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if look != nil && look?.why == nil { foot } }
            .navigationDestination(isPresented: $picking) { PagePartPicker(blocks: look?.blocks ?? [], picked: $draft.part) }
        }
        .presentationDetents([.large])
        .task(id: round) { await read() }
    }

    private func again() { look = nil; problem = nil; round += 1 }

    private func read() async {
        do {
            let l = try await PageAlertsModel.shared.look(ask.url, store)
            guard !Task.isCancelled else { return }
            if look == nil { draft = ask.alert.map(PageAlerts.Draft.init) ?? PageAlerts.Draft(PageAlerts.first(l)) }
            look = l
        } catch {
            if !Task.isCancelled { problem = PageAlertsModel.words(error) }
        }
    }

    // MARK: what to wait for

    private func choices(_ l: PageAlerts.Look) -> some View {
        SwiftUI.Section {
            // (one being changed keeps its own choice, also when the page doesn't show it now)
            let fit = PageAlerts.choices(l)
            ForEach(PageAlerts.Choice.allCases.filter { fit.contains($0) || $0 == ask.alert.map(PageAlerts.Draft.init)?.choice }) { c in
                row(c, l)
                if c == draft.choice { more(c) }
            }
        } header: { Text("Tell me when") }
    }

    private func row(_ c: PageAlerts.Choice, _ l: PageAlerts.Look) -> some View {
        Button {
            problem = nil
            draft.choice = c
            if c == .part && draft.part == nil { picking = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: c == draft.choice ? "checkmark.circle.fill" : "circle").foregroundStyle(c == draft.choice ? Theme.accent : Kit.faint)
                Text(c.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                if let now = beside(c, l) { Text(now).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.trailing) }
            }
            .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(c == draft.choice ? .isSelected : [])
        .accessibilityIdentifier("page-alert-choice-" + c.rawValue)
    }

    private func beside(_ c: PageAlerts.Choice, _ l: PageAlerts.Look) -> String? {
        switch c {
        case .below, .drop: return l.price.map { "\($0) now" }
        case .stock: return l.stock.map { $0 ? "In stock now" : "Out of stock now" }
        default: return nil
        }
    }

    /// the one thing a choice still asks
    @ViewBuilder private func more(_ c: PageAlerts.Choice) -> some View {
        switch c {
        case .below:
            // (the iPad's number pad is a bubble over the choices, and the first press on Tell me only closes it)
            TextField("Price", text: $draft.price).keyboardType(Device.isPhone ? .decimalPad : .numbersAndPunctuation).focused($typing)
                .accessibilityLabel("Price to wait for").accessibilityIdentifier("page-alert-price")
        case .appear, .gone:
            TextField(c == .appear ? "Applications are open" : "Sold out", text: $draft.words).focused($typing).submitLabel(.done)
                .accessibilityLabel("Words to look for").accessibilityIdentifier("page-alert-words")
        case .part:
            Button { picking = true } label: {
                HStack(spacing: 8) {
                    Text(draft.part?.words ?? "Choose the part").font(.nx(.callout)).foregroundStyle(draft.part == nil ? Theme.accent : Kit.ink).lineLimit(3).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("page-alert-part")
        default: EmptyView()
        }
    }

    @ViewBuilder private var rest: some View {
        SwiftUI.Section {
            TextField("Only when… (you can leave this empty)", text: $draft.only, axis: .vertical).lineLimit(1...4).focused($typing)
                .accessibilityLabel("Only when").accessibilityIdentifier("page-alert-only")
        } footer: { Text("In your own words, such as “only when applications for 2027 open”. Claude checks it after a change.") }
        SwiftUI.Section {
            Picker("Look", selection: $draft.every) {
                ForEach(PageAlerts.everies, id: \.id) { Text($0.words).tag($0.id) }
            }
            .accessibilityIdentifier("page-alert-every")
        } footer: { Text("Your computer at home looks at the page, and each of your devices tells you once.") }
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let words = problem ?? (typing ? nil : draft.missing) {
                Text(words).font(.nx(.footnote)).foregroundStyle(problem == nil ? Kit.muted : Theme.late).accessibilityIdentifier("page-alert-note")
            }
            Button(action: save) {
                Text(saving ? "Reading the page" : ask.alert == nil ? "Tell me" : "Save").frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.kitPrimary)
            .disabled(saving || draft.missing != nil)
            .opacity(draft.missing == nil ? 1 : 0.5)
            .accessibilityIdentifier("page-alert-save")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Kit.page)
        .overlay(alignment: .top) { Kit.line.frame(height: 1) }
    }

    private func save() {
        saving = true
        problem = nil
        typing = false
        Task {
            defer { saving = false }
            do {
                let m = PageAlertsModel.shared
                let answer: PageAlertsModel.Answer
                if let a = ask.alert { answer = try await m.change(a, draft.fields(was: a), store, words: "Page alert changed") }
                else { answer = try await m.make(url: ask.url, title: look?.title ?? ask.title, draft, store) }
                switch answer {
                case .no(let why): problem = why
                case .done(let already):
                    if ask.alert == nil {
                        store.toast = .init(message: already ? "It is so already: you'll be told the next time it becomes so" : "You'll be told when it changes")
                    }
                    dismiss()
                }
            } catch { problem = PageAlertsModel.words(error) }
        }
    }
}

/// The page's own blocks, in its order: a tap picks the part to watch.
private struct PagePartPicker: View {
    let blocks: [PageAlerts.Block]
    @Binding var picked: PageAlerts.Block?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(blocks) { b in
            Button { picked = b; dismiss() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(b.words).font(.nx(b.head ? .headline : .callout, b.head ? .semibold : .regular)).foregroundStyle(Kit.ink)
                        .lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
                    if picked?.path == b.path { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("page-alert-block")
        }
        .navigationTitle("Which part?")
        .navigationBarTitleDisplayMode(.inline)
    }
}
