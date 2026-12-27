import SwiftUI
import NexusCore

/// The English screen (the laptop's Study › English for a workstream with `study/english/works.yaml`), on the iPad and the iPhone:
/// - Quotes: the bank as the one table (DataTable, page "english-quotes"): in the books' order, by theme, the ones to learn, filtered by
///   work, theme, character or anything else (the Quotes deck itself is in Memorise, as on the laptop)
/// - Map: each theme and character across the Nights or chapters, by how many quotes there are; a square opens its quotes
/// - Skills: next steps, every skill's standing with how to get better and the evidence from your writing, the focus (up to three)
/// - Paper 1: the unseen texts beside their guides, a plan clock, annotating on a board, the plans Claude checked (EnglishPaper1Views)
/// - Types: the text type guides and every term
/// - Essays: the marked essays, each opened to read its marks and notes
/// Quotes are added here too, from your copy of the book or with Claude (EnglishQuoteFinder); Paper 1 and Paper 2 are written and
/// marked here too (EnglishWriteViews). Paper 1 texts are added on the laptop.
struct EnglishHome: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var tab = Tab.quotes
    var lib: EnglishLibrary { .shared }

    enum Tab: String, CaseIterable, Identifiable { case quotes = "Quotes", map = "Map", paper1 = "Paper 1", types = "Types", skills = "Skills", essays = "Essays"; var id: String { rawValue }
        /// the tab's key on Study's shelf
        var shelfKey: String {
            switch self { case .quotes: "english"; case .map: "english-map"; case .paper1: "english-p1"; case .types: "english-types"; case .skills: "english-skills"; case .essays: "english-p2" }
        }
    }

    /// `start`: the tab it opens on (Study's shelf goes straight to one)
    init(workstreamId: String, start: Tab = .quotes) {
        self.workstreamId = workstreamId
        _tab = State(initialValue: start)
    }

    var body: some View {
        let d = lib.data(workstreamId)
        VStack(spacing: 0) {
            Picker("English", selection: $tab) {
                ForEach(Tab.allCases) { t in Text(t.rawValue).tag(t) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .accessibilityIdentifier("english-tabs")
            switch tab {
            case .quotes: EnglishQuotes(workstreamId: workstreamId, d: d)
            case .map: EnglishMap(d: d) { f in EnglishQuotes.show(f, workstreamId, d); tab = .quotes }
            case .paper1: EnglishPaper1List(workstreamId: workstreamId, d: d)
            case .types: EnglishTypesList(workstreamId: workstreamId, d: d)
            case .skills: EnglishSkills(workstreamId: workstreamId, d: d)
            case .essays: EnglishEssays(workstreamId: workstreamId, d: d)
            }
        }
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
        .studyTool("English", id: workstreamId, here: tab.shelfKey)
        .task(id: store.snapshot.loadedAt) { await lib.refreshSoon(store) }
        .alert("English", isPresented: Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })) {
            Button("OK") { lib.problem = nil }
        } message: { Text(lib.problem ?? "") }
    }
}

/// a work's short name ("White Tiger")
private func shortTitle(_ d: EnglishLibrary.Data, _ id: String) -> String {
    let t = d.home.works.first { $0.id == id }?.title ?? id
    return t.hasPrefix("The ") ? String(t.dropFirst(4)) : t
}

// MARK: Quotes

/// The quote bank (the laptop's English.tsx; its columns and views in NexusCore EnglishTable, so a view saved on one is on the other).
struct EnglishQuotes: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @State private var table: TableState
    @State private var adding = false
    @State private var card: English.Quote?

    init(workstreamId: String, d: EnglishLibrary.Data) {
        self.workstreamId = workstreamId
        self.d = d
        _table = State(initialValue: TableState.of("english-quotes", workstreamId))
    }

    var body: some View {
        let rows = English.inOrder(d.quotes, d.home.works)
        let spec = Self.spec(workstreamId, d, rows) { card = $0 }
        // (with no quotes the note says it all)
        DataTable(spec, rows: rows, loaded: !rows.isEmpty) {
            Section {
                if !rows.isEmpty { find(spec) }
                add
            } footer: {
                Text("\(d.quotes.count) quotes in your bank. Add quotes finds them in your copy of the book, by its words or with Claude; Learn it puts one in Memorise's Quotes deck.")
            }
            if let e = d.quotesError { Text(e).foregroundStyle(Theme.late).font(.nx(.callout)) }
            if d.quotes.isEmpty { none }
        } lead: {
            HStack(spacing: 14) { find(spec); add }
            if d.quotes.isEmpty { none }
        } menu: { q in
            Button { UIPasteboard.general.string = q.text } label: { Label("Copy the quote", systemImage: "doc.on.doc") }
        } row: { q in
            quote(q)
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("english-quote")
        }
        .scrollDismissesKeyboard(.immediately)
        .sheet(isPresented: $adding) { EnglishQuoteFinder(workstreamId: workstreamId) }
        // a row of the table look, whole
        .sheet(item: $card) { q in
            ScrollView { quote(q).frame(maxWidth: .infinity, alignment: .leading).padding(24) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .accessibilityIdentifier("english-quote-card")
        }
    }

    private static func spec(_ id: String, _ d: EnglishLibrary.Data, _ rows: [English.Quote], open: ((English.Quote) -> Void)? = nil) -> TableSpec<English.Quote> {
        TableSpec(page: "english-quotes", one: "quote", many: "quotes",
                  columns: English.columns(rows, d.home.works),
                  views: English.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                  of: id, findPrompt: "Find a quote", ownFind: true,
                  find: { q, words in !English.filter([q], .init(words: words)).isEmpty }, open: open)
    }

    /// A square of the map: only its quotes, in the books' order.
    static func show(_ f: English.Filter, _ id: String, _ d: EnglishLibrary.Data) {
        let table = TableState.of("english-quotes", id), spec = spec(id, d, English.inOrder(d.quotes, d.home.works))
        table.q = f.words
        table.go("all")
        table.reset(spec)
        var look = table.look(spec)
        look.filter = English.rules(f)
        table.set(look, spec)
    }

    /// Find, and one tap back to every quote (from what he looked for, or a square of the map).
    private func find(_ spec: TableSpec<English.Quote>) -> some View {
        HStack(spacing: 8) {
            TextField("Find a quote", text: Binding(get: { table.q }, set: { table.q = $0 }))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("english-find")
            if !table.q.isEmpty || table.isChanged(spec) {
                Button("Clear") { table.q = ""; table.reset(spec) }.font(.nx(.callout)).buttonStyle(.borderless)
            }
        }
    }
    private var add: some View {
        Button { adding = true } label: { Label("Add quotes", systemImage: "plus.magnifyingglass") }
            .accessibilityIdentifier("english-add-quotes")
    }
    private var none: some View {
        EmptyNote(title: "No quotes yet", detail: "Add quotes finds them in your copy of the book, so every quote is word for word.", icon: "quote.opening")
    }

    private func quote(_ q: English.Quote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(q.text).font(.nx(.body))
            Text([shortTitle(d, q.work), q.place, q.page.isEmpty ? "" : "p. \(q.page)", q.speaker].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.nx(.caption)).foregroundStyle(.secondary)
            if !(q.themes + q.characters).isEmpty {
                EnglishChips(items: q.themes + q.characters)
            }
            if !q.note.isEmpty { Text(q.note).font(.nx(.callout)).foregroundStyle(.secondary) }
        }
    }
}

/// tags in rows that wrap
struct EnglishChips: View {
    let items: [String]
    var body: some View {
        FlowRow(spacing: 4) { ForEach(items, id: \.self) { Chip(text: $0) } }
    }
}

// MARK: Map

struct EnglishMap: View {
    let d: EnglishLibrary.Data
    var open: (English.Filter) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("How many quotes you have for each theme and character in each part. A gap is where to look; tap a square for its quotes.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                ForEach(d.home.works) { w in
                    let m = English.map(w, d.quotes)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(w.title).font(.nx(.headline, .semibold))
                        if m.columns.isEmpty {
                            Text("No quotes from it yet.").font(.nx(.callout)).foregroundStyle(.secondary)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) { grid(w, m) }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("english-map-\(w.id)")
                }
            }
            .padding(16)
        }
    }

    private func grid(_ w: English.Work, _ m: (columns: [String], rows: [English.MapRow])) -> some View {
        let most = max(1, m.rows.flatMap(\.counts).max() ?? 1)
        return Grid(alignment: .leading, horizontalSpacing: 3, verticalSpacing: 3) {
            GridRow {
                Text("")
                ForEach(Array(m.columns.enumerated()), id: \.offset) { i, _ in
                    Text("\(i + 1)").font(.nx(.caption2)).foregroundStyle(.secondary).frame(width: 30)
                }
            }
            ForEach(Array(m.rows.enumerated()), id: \.offset) { _, r in
                GridRow {
                    Text(r.name).font(.nx(.caption, r.character ? .semibold : .regular)).lineLimit(1).frame(width: 128, alignment: .leading)
                    ForEach(Array(r.counts.enumerated()), id: \.offset) { i, n in
                        Button {
                            open(r.character ? .init(work: w.id, character: r.name) : .init(work: w.id, theme: r.name))
                        } label: {
                            Text(n > 0 ? "\(n)" : "")
                                .font(.nx(.caption2, .semibold))
                                .foregroundStyle(Double(n) / Double(most) > 0.5 ? Color.white : Kit.ink)
                                .frame(width: 30, height: 26)
                                .background(n > 0 ? Theme.accent.opacity(0.15 + 0.85 * Double(n) / Double(most)) : Color.secondary.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(n == 0)
                        .accessibilityLabel("\(r.name), \(m.columns[i]): \(n)")
                    }
                }
            }
        }
    }
}

// MARK: Skills

struct EnglishSkills: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @Environment(NexusStore.self) private var store
    @State private var open: Set<String> = []

    var body: some View {
        let v = d.skills
        let work = v.rows.filter { $0.standing == .work }.count, strong = v.rows.filter { $0.standing == .strength }.count
        List {
            Section {
                if v.next.isEmpty {
                    Text(v.pieces > 0 ? "Nothing stands out to work on: keep your focus skills and write to a harder question."
                         : "Mark a practice piece on the laptop (Paper 1 or Paper 2), or add your teacher's feedback on a class essay there, and your next steps show here.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                }
                ForEach(Array(v.next.enumerated()), id: \.offset) { i, sid in
                    if let r = v.rows.first(where: { $0.id == sid }) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("\(i + 1). \(r.skill.name)").font(.nx(.body, .semibold))
                                if r.focus { Chip(text: "focus", color: Theme.accent) }
                            }
                            ForEach(r.latest, id: \.self) { n in Text("• " + n).font(.nx(.callout)) }
                            Text(r.skill.how.first ?? "").font(.nx(.callout)).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("english-next")
                    }
                }
            } header: {
                SectionTitle(title: "Next steps")
            } footer: {
                Text(focusWords(v, strong: strong, work: work))
            }
            if let e = d.feedbackError { Text(e).foregroundStyle(Theme.late).font(.nx(.callout)) }
            ForEach(English.criteria, id: \.id) { c in
                Section {
                    ForEach(v.rows.filter { $0.skill.criterion == c.id }) { r in row(r) }
                } header: {
                    SectionTitle(title: "\(c.id). \(c.name)")
                }
            }
        }
    }

    /// what the next steps come from and the focus skills (typed step by step: in the view it took the compiler 5 s)
    private func focusWords(_ v: English.Skills, strong: Int, work: Int) -> String {
        var from = ""
        if v.pieces > 0 {
            let pieces = v.pieces == 1 ? "piece" : "pieces", strengths = strong == 1 ? "strength" : "strengths"
            from = "From \(v.pieces) marked \(pieces): \(strong) \(strengths), \(work) to work on. "
        }
        let head = "Your focus (\(v.focus.count) of \(English.focusMax)): "
        if v.focus.isEmpty { return from + head + "pick up to three below." }
        let names: [String] = v.focus.compactMap { English.skill($0)?.name }
        return from + head + names.joined(separator: ", ") + ". They show while you write on the laptop, and the marking looks at them closely."
    }

    private func color(_ s: English.Standing) -> Color {
        switch s { case .strength: return Theme.accent; case .work: return Theme.soon; default: return .secondary }
    }

    private func row(_ r: English.SkillRow) -> some View {
        DisclosureGroup(isExpanded: Binding(get: { open.contains(r.id) }, set: { if $0 { open.insert(r.id) } else { open.remove(r.id) } })) {
            VStack(alignment: .leading, spacing: 8) {
                Text(r.skill.what).font(.nx(.callout))
                Text("How to get better").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
                ForEach(r.skill.how, id: \.self) { h in Text("• " + h).font(.nx(.callout)) }
                if !r.evidence.isEmpty {
                    Text("From your writing").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
                    ForEach(Array(r.evidence.enumerated()), id: \.offset) { _, e in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Chip(text: e.strong ? "Strength" : "To work on", color: e.strong ? Theme.accent : Theme.soon)
                                Text((e.teacher ? "Your teacher" : "Marking") + (e.date.isEmpty ? "" : ", " + e.date)).font(.nx(.caption)).foregroundStyle(.secondary)
                            }
                            if !e.quote.isEmpty { Text("“\(e.quote)”").italic().font(.nx(.callout)).foregroundStyle(.secondary) }
                            if !e.note.isEmpty { Text(e.note).font(.nx(.callout)) }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((e.strong ? Theme.accent : Theme.soon).opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                Button {
                    EnglishLibrary.shared.toggleFocus(store, workstream: workstreamId, skill: r.id)
                } label: {
                    Label(r.focus ? "Focus: take it off" : "Make it a focus", systemImage: r.focus ? "star.fill" : "star")
                }
                .softButton()
                .tint(r.focus ? Theme.accent : nil)
                .accessibilityIdentifier("english-focus-\(r.id)")
            }
            .padding(.vertical, 4)
        } label: {
            HStack(spacing: 6) {
                if r.focus { Image(systemName: "star.fill").foregroundStyle(Theme.accent).imageScale(.small) }
                Text(r.skill.name).font(.nx(.body, .medium)).foregroundStyle(r.standing == .none ? .secondary : Kit.ink)
                if r.skill.papers.count == 1 { Chip(text: "Paper \(r.skill.papers[0]) only") }
                Spacer(minLength: 4)
                Chip(text: r.standing.label, color: color(r.standing), strong: r.standing != .none)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("english-skill-\(r.id)")
        }
    }
}

// MARK: Essays

struct EnglishEssays: View {
    let workstreamId: String
    let d: EnglishLibrary.Data

    var body: some View {
        List {
            EnglishQuestionsSection(workstreamId: workstreamId, d: d)
            if d.essays.isEmpty {
                EmptyNote(title: "No marked essays yet", detail: "Write Paper 2 on a question above, or Paper 1 on a text (Paper 1 › a text › Write), here or on the laptop; Claude marks it and it shows here to read again.", icon: "doc.text")
            }
            ForEach(d.essays) { e in
                NavigationLink {
                    EnglishEssayPage(essay: e)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.title).font(.nx(.body)).lineLimit(2)
                            Text(["Paper \(e.paper)", e.words.map { "\($0) words" } ?? "", e.minutes.map { "\($0) min" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let t = e.total, let m = e.max { Text("\(JSONValue.format(t))/\(JSONValue.format(m))").font(.nx(.body, .semibold)).monospacedDigit() }
                    }
                }
                .accessibilityIdentifier("english-essay")
            }
        }
    }
}

struct EnglishEssayPage: View {
    let essay: English.Essay
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(essay.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, para in
                    paragraph(para)
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(essay.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func paragraph(_ p: String) -> some View {
        let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("#") {
            Text(t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)).font(.nx(t.hasPrefix("##") ? .headline : .title3, .semibold))
        } else if let a = try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            Text(a).font(.nx(.body))
        } else {
            Text(t).font(.nx(.body))
        }
    }
}
