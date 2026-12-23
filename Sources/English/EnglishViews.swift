import SwiftUI
import NexusCore

/// The English screen (the laptop's Study › English for a workstream with `study/english/works.yaml`), on the iPad and the iPhone:
/// - Quotes: the bank, found by words, work, theme and character (the Quotes deck itself is in Memorise, as on the laptop)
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
    @State private var filter = English.Filter()
    var lib: EnglishLibrary { .shared }

    enum Tab: String, CaseIterable, Identifiable { case quotes = "Quotes", map = "Map", paper1 = "Paper 1", types = "Types", skills = "Skills", essays = "Essays"; var id: String { rawValue } }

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
            case .quotes: EnglishQuotes(workstreamId: workstreamId, d: d, filter: $filter)
            case .map: EnglishMap(d: d) { f in filter = f; tab = .quotes }
            case .paper1: EnglishPaper1List(workstreamId: workstreamId, d: d)
            case .types: EnglishTypesList(workstreamId: workstreamId, d: d)
            case .skills: EnglishSkills(workstreamId: workstreamId, d: d)
            case .essays: EnglishEssays(workstreamId: workstreamId, d: d)
            }
        }
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
        .navigationTitle(lib.workstream(workstreamId).map { "English · \($0.name)" } ?? "English")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.snapshot.loadedAt) { lib.refreshIfChanged(store) }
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

struct EnglishQuotes: View {
    let workstreamId: String
    let d: EnglishLibrary.Data
    @Binding var filter: English.Filter
    @State private var adding = false

    var body: some View {
        let shown = English.filter(d.quotes, filter)
        let work = d.home.works.first { $0.id == filter.work }
        let themes = work.map(\.themes) ?? unique(d.home.works.flatMap(\.themes))
        let characters = work.map(\.characters) ?? unique(d.home.works.flatMap(\.characters))
        List {
            Section {
                TextField("Find a quote", text: $filter.words)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityIdentifier("english-find")
                HStack(spacing: 8) {
                    pick("Work", value: filter.work, all: d.home.works.map { ($0.id, $0.title) }) { filter.work = $0; filter.theme = ""; filter.character = "" }
                    pick("Theme", value: filter.theme, all: themes.map { ($0, $0) }) { filter.theme = $0 }
                    pick("Character", value: filter.character, all: characters.map { ($0, $0) }) { filter.character = $0 }
                    Spacer(minLength: 0)
                    if !filter.isEmpty { Button("Clear") { filter = .init() }.font(.nx(.callout)).buttonStyle(.borderless) }
                }
                Button { adding = true } label: { Label("Add quotes", systemImage: "plus.magnifyingglass") }
                    .accessibilityIdentifier("english-add-quotes")
            } footer: {
                Text(filter.isEmpty ? "\(d.quotes.count) quotes in your bank. Add quotes finds them in your copy of the book, by its words or with Claude; Learn it puts one in Memorise's Quotes deck."
                     : "\(shown.count) of \(d.quotes.count) quotes")
            }
            if let e = d.quotesError { Text(e).foregroundStyle(Theme.late).font(.nx(.callout)) }
            if d.quotes.isEmpty {
                EmptyNote(title: "No quotes yet", detail: "Add quotes finds them in your copy of the book, so every quote is word for word.", icon: "quote.opening")
            } else if shown.isEmpty {
                Text("None match.").foregroundStyle(.secondary)
            }
            ForEach(shown) { q in
                VStack(alignment: .leading, spacing: 6) {
                    Text(q.text).font(.nx(.body))
                    Text([shortTitle(d, q.work), q.place, q.page.isEmpty ? "" : "p. \(q.page)", q.speaker].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(.secondary)
                    if !(q.themes + q.characters).isEmpty {
                        EnglishChips(items: q.themes + q.characters)
                    }
                    if !q.note.isEmpty { Text(q.note).font(.nx(.callout)).foregroundStyle(.secondary) }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("english-quote")
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .sheet(isPresented: $adding) { EnglishQuoteFinder(workstreamId: workstreamId) }
    }

    private func pick(_ label: String, value: String, all: [(String, String)], set: @escaping (String) -> Void) -> some View {
        Menu {
            Button("Any \(label.lowercased())") { set("") }
            ForEach(all, id: \.0) { item in Button(item.1) { set(item.0) } }
        } label: {
            Chip(text: value.isEmpty ? label : (all.first { $0.0 == value }?.1 ?? value), icon: "line.3.horizontal.decrease", color: value.isEmpty ? .secondary : Theme.accent, strong: !value.isEmpty)
        }
        .accessibilityIdentifier("english-filter-\(label)")
    }

    private func unique(_ xs: [String]) -> [String] { var seen = Set<String>(); return xs.filter { seen.insert($0).inserted } }
}

/// tags in rows that wrap
struct EnglishChips: View {
    let items: [String]
    var body: some View {
        FlowLayoutEnglish(spacing: 4) { ForEach(items, id: \.self) { Chip(text: $0) } }
    }
}

/// A plain wrapping layout for chips.
struct FlowLayoutEnglish: Layout {
    var spacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > width { x = 0; y += row + spacing; row = 0 }
            x += z.width + spacing; row = max(row, z.height); widest = max(widest, x)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + z.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing; row = max(row, z.height)
        }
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
                Text("How to get better").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                ForEach(r.skill.how, id: \.self) { h in Text("• " + h).font(.nx(.callout)) }
                if !r.evidence.isEmpty {
                    Text("From your writing").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).textCase(.uppercase)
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
                .buttonStyle(.bordered)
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
