import SwiftUI
import NexusCore

/// The Ideas screen (the sidebar's Ideas row; on the iPhone in More): add an idea (type or dictate), Claude sorts the new ones into
/// topics, and on each idea Claude or Me. The laptop shows the same file on its Customize screen (nexus docs/guide.md "Ideas").
/// Its Atlas tab (AtlasView) is the daily run's map of Nexus, findings and ideas for improving it, each one an Add to Ideas away.
/// The user's asks and ideas are one table (DataTable, page "roadmap", the laptop's views and columns): by where they stand, by area, or
/// any view he saves. Over it Roadmap's line (RoadmapHead) with Status (RoadmapStatus: Roadmap read as a status reply) folded under it;
/// a wide iPad has Status in the column beside instead (RoadmapSide).
struct IdeasView: View {
    @Environment(NexusStore.self) private var store
    @State private var model = IdeasModel()
    @State private var draft = ""
    @State private var renaming: Idea?
    @State private var newTitle = ""
    /// the table under the add box (Common/DataTable; page "roadmap", as on the laptop): its views, Find, filter, order and groups
    @State private var table = TableState.of("roadmap")
    /// answers being written, kept while their rows scroll out of sight
    @State private var answers: [String: String] = [:]
    /// a row of the table look tapped: the row as the list has it, in a sheet
    @State private var card: RoadmapRow?
    @State private var adding = false
    /// Ideas, the Brain (BrainView: what you kept, people and topics) or its Atlas tab (AtlasView): the toolbar's switch
    @State private var tab = "ideas"
    /// The idea asked for from elsewhere (the one box, a nexus://idea link): scrolled to and lit for a moment.
    @State private var lit: String?
    /// Tidy up (TidyView): the review of Roadmap against the feature cards and decisions, as a sheet
    @State private var tidy = false

    var body: some View {
        Group {
            if tab == "atlas" { AtlasView(model: model).navigationTitle("Atlas") }
            else if tab == "brain" { BrainView().navigationTitle("Brain") }
            else {
                // a wide iPad: the list, and a column beside it with where the asks stand (RoadmapSide; Dec 10, "space for a sidebar")
                GeometryReader { g in
                    if g.size.width >= 840 {
                        HStack(spacing: 0) {
                            list(wide: true)
                            Divider()
                            RoadmapSide(asks: Self.found(model.items, table.q)).frame(width: 300)
                        }
                    } else { list(wide: false) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("Show", selection: $tab) { Text("Ideas").tag("ideas"); Text("Brain").tag("brain"); Text("Atlas").tag("atlas") }
                    .pickerStyle(.segmented).frame(width: 240)
                    .accessibilityIdentifier("ideas.tabs")
            }
        }
    }

    /// The ideas whose title, what was written, note or Claude's reply hold every word of `q` (case and accents aside), with the
    /// ideas they repeat and that repeat them, so a group stays whole. An empty `q` is every idea.
    static func found(_ items: [Idea], _ q: String) -> [Idea] {
        let words = q.split(whereSeparator: { $0.isWhitespace }).map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        if words.isEmpty { return items }
        var hit = Set<String>()
        for x in items {
            let hay = [x.title ?? "", x.text, x.note ?? "", x.reply ?? "", Roadmap.get(x, "waits") ?? "", Roadmap.get(x, "next") ?? "", Roadmap.get(x, "owner") ?? ""].joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if words.allSatisfy({ hay.contains($0) }) { hit.insert(x.id) }
        }
        var keep = hit
        for x in items {
            guard let s = x.sameAs else { continue }
            if hit.contains(x.id) { keep.insert(s) }
            if hit.contains(s) { keep.insert(x.id) }
        }
        return items.filter { keep.contains($0.id) }
    }

    /// `wide`: the column beside the list holds Status (RoadmapSide), so the list leaves it out and Roadmap stays on the first screen
    @ViewBuilder private func list(wide: Bool) -> some View {
        // the daily run's suggestions stand on their own (SuggestionsSection) until he takes one: not among the rows
        let rows = Roadmap.rows(model.items, today: Days.today())
        ScrollViewReader { proxy in
        DataTable(spec(rows), rows: rows, loaded: model.loaded) {
            Section {
                addBox
            } header: {
                Text(Ideas.countLine(model.items)).accessibilityIdentifier("ideas.count")
            } footer: {
                Text("Write down anything. Claude sorts it into a topic and tidies the wording; your own words are kept.")
            }
            Section {
                // the line above its buttons, not beside them: with Sort now, Tidy up and the mode chip in one row the line was
                // squeezed to a column 81 points wide on the iPhone, 438 points tall (train 12 run 4)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        if model.sorting { ProgressView().controlSize(.small) }
                        Text(model.statusLine).font(.nx(.callout)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        // (beside the two buttons the iPhone had room for "P…" and "…" of it)
                        ClaudeModeChip(small: true).fixedSize()
                    }
                    HStack(spacing: 10) {
                        Button { model.sort() } label: { Label("Sort now", systemImage: "sparkles").lineLimit(1).fixedSize() }
                            .softButton().controlSize(.small)
                            .disabled(model.sorting || !rows.contains { $0.at == "new" } || model.error != nil)
                        Button { tidy = true } label: { Label("Tidy up", systemImage: "checklist").lineLimit(1).fixedSize() }
                            .softButton().controlSize(.small)
                            .accessibilityIdentifier("ideas-tidy")
                    }
                }
                if let e = model.error { Text(e).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            let shown = Self.found(model.items, table.q)
            SuggestionsSection(model: model, items: shown)
            // Status under Roadmap's line (a wide iPad has it in the column beside instead, RoadmapSide)
            RoadmapHead(asks: shown, status: table.q.isEmpty && !wide ? RoadmapStatus(items: model.items, show: { store.ideaFocus = $0 }, ownSection: false) : nil)
        } lead: {
            addBox
        } menu: { r in
            menu(r)
        } row: { r in
            row(r)
        }
        .sheet(item: $card) { c in
            NavigationStack {
                List { Section { if let r = rows.first(where: { $0.id == c.id }) { row(r) } else { Text("It isn't in the list any more.").foregroundStyle(.secondary) } } }
                    .navigationTitle(Roadmap.stands.first { $0.id == c.at }?.name ?? "Idea").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { card = nil }.accessibilityIdentifier("ideas-card-done") } }
            }
            .presentationDetents([.medium, .large])
        }
        .navigationTitle("Ideas")
        .sheet(isPresented: $tidy) { NavigationStack { TidyView(list: "ideas") { model.load() } } }
        .task {
            if WindowRouter.shared.focusIdeas { WindowRouter.shared.focusIdeas = false; adding = true }
            model.attach(store)
            model.autoSort()
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                model.reloadIfChanged()
                n += 1; if n % 30 == 0 { model.autoSort() } // (each minute: ten quiet minutes after the last idea, the batch goes)
            }
        }
        .onChange(of: store.toast?.id) { _, _ in model.reloadIfChanged() }
        .onChange(of: model.loaded) { _, _ in takeFocus(proxy) }
        .onChange(of: store.ideaFocus) { _, _ in takeFocus(proxy) }
        .onAppear { takeFocus(proxy) }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $newTitle)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Rename") { if let r = renaming { model.rename(r, newTitle) }; renaming = nil }
        }
        }
    }

    /// Goes to the idea asked for once the list has it (an idea merged into another shows as that one).
    private func takeFocus(_ proxy: ScrollViewProxy) {
        guard let id = store.ideaFocus, model.loaded else { return }
        store.ideaFocus = nil
        var shown = id
        if let x = model.items.first(where: { $0.id == id }), let same = x.sameAs { shown = same }
        let rows = Roadmap.rows(model.items, today: Days.today())
        table.show(shown, spec(rows), rows, else: "done")
        lit = shown
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(Kit.snap) { proxy.scrollTo(shown, anchor: .center) }
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { if lit == shown { lit = nil } }
        }
    }

    private var addBox: some View {
        HStack(alignment: .bottom, spacing: 10) {
            WrittenField(text: $draft, placeholder: "An idea: an app, a project, something for your life…", id: "ideas.input", focus: $adding, onSubmit: add)
            Button("Add", action: add)
                .mainButton()
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.error != nil)
                .accessibilityIdentifier("ideas.add")
        }
    }

    /// The laptop's page "roadmap": the same views and column ids, so a view saved on one is on the other.
    private func spec(_ rows: [RoadmapRow]) -> TableSpec<RoadmapRow> {
        let asks = rows.contains { Roadmap.isAsk($0.x) }
        return TableSpec(page: "roadmap", one: asks ? "ask or idea" : "idea", many: asks ? "asks and ideas" : "ideas", columns: Roadmap.columns(rows, today: Days.today()),
                         views: Roadmap.views(asks: asks).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                         findPrompt: "Find an idea", find: { r, q in !Self.found([r.x] + r.repeats, q).isEmpty }, open: { card = $0 }, empty: "Nothing yet. Write down the first idea above.")
    }

    @ViewBuilder private func row(_ r: RoadmapRow) -> some View {
        if Roadmap.isAsk(r.x) {
            RoadmapAskRow(model: model, x: r.x, answer: Binding(get: { answers[r.id] ?? "" }, set: { answers[r.id] = $0.isEmpty ? nil : $0 }))
                .listRowBackground(lit == r.id ? Kit.accentWash : Kit.rests)
        } else { row(r.x, repeats: r.repeats) }
    }

    @ViewBuilder private func menu(_ r: RoadmapRow) -> some View {
        if Roadmap.isAsk(r.x) { RoadmapAskMenu(model: model, x: r.x) } else { ideaMenu(r.x) }
    }
    @ViewBuilder private func ideaMenu(_ x: Idea) -> some View {
        Button { newTitle = x.shownTitle; renaming = x } label: { Label("Rename…", systemImage: "pencil") }
        Button { model.tick(x) } label: { Label(x.done != nil ? "Not done" : "Done", systemImage: "checkmark.circle") }
        Button(role: .destructive) { model.remove(x) } label: { Label("Remove", systemImage: "trash") }
    }

    private func add() { if model.add(draft) { draft = "" } }

    @ViewBuilder
    private func row(_ x: Idea, repeats: [Idea]) -> some View {
        let done = x.done != nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                Button { model.tick(x) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.nx(.title3)).foregroundStyle(done ? Theme.accent : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(done ? "Not done" : "Done")
                VStack(alignment: .leading, spacing: 3) {
                    Text(written: x.shownTitle, links: false).strikethrough(done).foregroundStyle(done ? Color.secondary : Color.primary)
                    if let n = x.note { Text(written: n).font(.nx(.subheadline)).foregroundStyle(.secondary) }
                    if x.originalShown { Text(written: "You wrote: “\(x.text)”").font(.nx(.footnote)).italic().foregroundStyle(.secondary) }
                    let facts = factsOf(x)
                    if !facts.isEmpty { Text(facts).font(.nx(.caption)).foregroundStyle(x.who == "claude" ? Theme.claude : .secondary) }
                    ForEach(repeats) { r in
                        HStack(spacing: 6) {
                            Text(written: "Also: “\(r.text)”").font(.nx(.footnote)).italic().foregroundStyle(.secondary)
                            Button("Not the same") { model.unmerge(r) }.font(.nx(.footnote)).buttonStyle(.borderless)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !done && !Device.isPhone { whoButtons(x) }
            }
            // under the words on the iPhone: beside them "Claude" and "Unclear" were cut to "Cl…" and "Unc…"
            if !done && Device.isPhone { whoButtons(x).padding(.leading, 36) }
            if let reply = x.reply {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Claude").font(.nx(.caption, .semibold)).foregroundStyle(Theme.claude)
                    Text(written: reply).font(.nx(.subheadline)).textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 10))
                .padding(.leading, 36)
            }
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing) { Button("Remove", role: .destructive) { model.remove(x) } }
        .swipeActions(edge: .leading) { Button(done ? "Not done" : "Done") { model.tick(x) }.tint(Theme.accent) }
        .contextMenu { ideaMenu(x) }
        .listRowBackground(lit == x.id ? Kit.accentWash : Kit.rests)
        .id(x.id)
        .accessibilityIdentifier("idea." + x.id)
    }

    private func factsOf(_ x: Idea) -> String {
        var f: [String] = []
        if x.who == "claude" {
            if model.working.contains(x.id) { f.append("Claude is working on it…") }
            else if let s = x.sent { f.append(Ideas.goesToDoor(x) ? "Sent to the change door \(s)" : "Claude worked on it \(s)") }
            else { f.append(Ideas.goesToDoor(x) ? "For Claude: send it from the laptop" : "For Claude") }
        } else if x.who == "me" { f.append("Yours") } else if x.who == "unclear" { f.append("Owner unclear: pick Claude or Me") }
        if let k = x.kind, let l = Ideas.kindLabel[k] { f.append(l) }
        if let sc = x.screen { f.append("on \(sc)") } // app feedback: the screen it was sent from
        if let from = x.from, from != Device.name { f.append("from \(from)") }
        return f.joined(separator: " · ")
    }

    private func whoButtons(_ x: Idea) -> some View {
        HStack(spacing: 2) {
            pick("Claude", on: x.who == "claude", tint: Theme.claude) { model.claude(x) }
            pick("Me", on: x.who == "me", tint: .primary) { model.me(x) }
            pick("Unclear", on: x.who == "unclear", tint: .orange) { model.unclear(x) }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.12), in: Capsule())
        .disabled(model.working.contains(x.id) || model.error != nil)
    }

    private func pick(_ label: String, on: Bool, tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.nx(.footnote, .semibold))
                .padding(.horizontal, 10).frame(height: 26)
                .foregroundStyle(on ? tint : .secondary)
                .background(on ? Kit.page : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
