import SwiftUI
import NexusCore

/// Research library on the iPad and iPhone (Dec 11 2026, the laptop's Library.tsx; Roadmap i5zfjxh8): the papers, articles, books and
/// pages kept for an IA, the EE or a paper (papers/library.json, the laptop's backend papers.rs through SharedBackend), as the one
/// table (DataTable: its views, filter, order and groups, shared with the laptop), each with its reading status, notes and abstract, cited in APA or MLA (PaperCite) or BibTeX (`paperBib`) with one
/// press to copy. Adding (a DOI, arXiv, BibTeX, Save from the Browser) stays on the laptop for now.
struct LibraryView: View {
    @Environment(NexusStore.self) private var store
    @State private var papers: [LibraryPaper] = []
    @State private var tags: [String] = []
    @State private var fors: [String] = []
    @State private var table = TableState.of("library")
    @State private var opened: LibraryPaper?
    @State private var loaded = false

    var body: some View {
        DataTable(spec, rows: papers, loaded: loaded) { } menu: { p in
            Button { copy(PaperCite.apa(p), "APA") } label: { Label("Copy the APA reference", systemImage: "quote.opening") }
            Button { copy(PaperCite.mla(p), "MLA") } label: { Label("Copy the MLA reference", systemImage: "quote.opening") }
            Button { Task { await copyBib(ids: [p.id], what: "the entry") } } label: { Label("Copy BibTeX", systemImage: "doc.on.doc") }
        } row: { p in
            NavigationLink { PaperPage(paper: p, changed: { Task { await load() } }) } label: { row(p) }
                .accessibilityIdentifier("lib-paper-\(p.id)")
        }
        .navigationTitle("Research library")
        .navigationBarTitleDisplayMode(Device.isPhone ? .inline : .automatic)
        .phoneName("Research library")
        .navigationDestination(item: $opened) { p in PaperPage(paper: p, changed: { Task { await load() } }) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    let shown = table.shown(spec, papers)
                    Task { await copyBib(ids: shown.map(\.id), what: shown.count == papers.count ? "the library" : "these papers") }
                } label: { Label("Copy BibTeX", systemImage: "doc.on.doc") }
                .disabled(papers.isEmpty)
                .accessibilityIdentifier("lib-copy-bib")
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    /// The laptop's page "library" (its Library.tsx): the same views and column ids, so a view saved on one is on the other. Its
    /// "Has a PDF" isn't here: the iPad isn't told of it.
    private var spec: TableSpec<LibraryPaper> {
        typealias C = DataColumn<LibraryPaper>
        func some(_ s: String) -> TableValue { s.isEmpty ? .none : .text(s) }
        let reads = [TableOption("to read", "To read"), TableOption("reading", "Reading", mark: "orange"), TableOption("read", "Read", mark: "green")]
        let kinds = ["article": "Article", "book": "Book", "online": "Web page", "misc": "Other", "inproceedings": "Conference paper", "incollection": "Chapter",
                     "phdthesis": "Thesis", "mastersthesis": "Thesis", "techreport": "Report"]
        let unread = TableFilter(rules: [.one(TableCondition(col: "read", op: "any", v: .list([.text("to read"), .text("reading")])))])
        let columns: [C] = [
            C("title", "Title", .text, width: 340) { some($0.title) },
            C("authors", "Authors", .text, width: 170) { some($0.families.joined(separator: ", ")) },
            C("year", "Year", .number, width: 80) { Double($0.year).flatMap { $0 == 0 ? nil : .number($0) } ?? .none },
            C("for", "For", .choice, options: fors.map { TableOption($0, $0) }, none: "Not for anything yet", width: 140) { some($0.forWhat) },
            C("read", "Read", .choice, options: reads, width: 110) { some($0.read) },
            C("tags", "Tags", .many, options: tags.map { TableOption($0, $0) }, none: "No tags", width: 150) { .many($0.tags) },
            C("cite", "Cite", .text, hide: true, width: 150) { some([$0.families.first ?? "", $0.year].filter { !$0.isEmpty }.joined(separator: ", ")) },
            C("journal", "Journal, book or site", .text, hide: true, width: 180) { some($0.journal) },
            C("type", "Kind", .choice, hide: true, width: 130, label: { [kinds[$0.type] ?? $0.type] }) { some($0.type) },
            C("notes", "Notes", .text, hide: true, width: 280) { some($0.notes) },
            C("added", "Added", .date, hide: true, width: 120) { some($0.day) },
        ]
        let views: [TablePageView] = [TablePageView(id: "all", name: "All"), TablePageView(id: "unread", name: "To read", look: TableLook(filter: unread), empty: "Nothing left to read."),
            TablePageView(id: "for", name: "By piece of work", look: TableLook(group: [TableGroup("for")]))]
        return TableSpec(
            page: "library", one: "source", many: "sources",
            columns: columns, views: views,
            findPrompt: "Find a paper", find: { p, q in Self.found(p, q) }, open: { opened = $0 },
            empty: "No papers yet. Add them on the laptop's Research library: a DOI, an arXiv link, BibTeX, or Save from the Browser.")
    }

    private static func found(_ p: LibraryPaper, _ q: String) -> Bool {
        let text: String = [p.title, p.authors.joined(separator: " "), p.journal, p.year, p.tags.joined(separator: " "), p.forWhat, p.notes].joined(separator: " ").lowercased()
        return q.lowercased().split(separator: " ").allSatisfy { text.contains($0) }
    }

    private func copy(_ text: String, _ style: String) {
        UIPasteboard.general.string = text
        store.toast = .init(message: "Copied the \(style) reference")
    }

    private func row(_ p: LibraryPaper) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(p.title).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2)
            HStack(spacing: 6) {
                if !p.byline.isEmpty { Text(p.byline).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 4)
                Text(p.read).font(.nx(.caption, .semibold)).foregroundStyle(p.read == "read" ? Theme.accent : Kit.faint)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        let folder = store.folder
        guard let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value else {
            loaded = true
            return
        }
        papers = (v["papers"]?.array ?? []).map(LibraryPaper.init)
        tags = (v["tags"]?.array ?? []).compactMap { $0.string ?? $0["tag"]?.string }
        fors = v["fors"]?.array?.compactMap(\.string) ?? Set(papers.map(\.forWhat).filter { !$0.isEmpty }).sorted()
        loaded = true
    }

    private func copyBib(ids: [String], what: String) async {
        let folder = store.folder
        let args: [(String, JSONValue)] = [("ids", .array(ids.map { .string($0) }))]
        let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("paperBib", args, folder: folder) }).value
        if let bib = v?["bib"]?.string, !bib.isEmpty {
            UIPasteboard.general.string = bib
            store.toast = .init(message: "Copied \(what) as BibTeX")
        }
    }
}

/// One paper: what it is, its reading status (with Undo), what it's for, notes and abstract, and its reference to copy.
struct PaperPage: View {
    @Environment(NexusStore.self) private var store
    @State var paper: LibraryPaper
    var changed: () -> Void

    var body: some View {
        List {
            Section {
                Text(paper.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                if !paper.authors.isEmpty { Text(paper.authors.map { PaperCite.given($0) }.joined(separator: ", ")).font(.nx(.callout)).foregroundStyle(.secondary) }
                if !paper.byline.isEmpty { Text(paper.byline).font(.nx(.caption)).foregroundStyle(.secondary) }
                if let url = URL(string: paper.link), !paper.link.isEmpty {
                    Link(destination: url) { Label(paper.doi.isEmpty ? "Open the page" : "Open by its DOI", systemImage: "arrow.up.right.square") }
                        .accessibilityIdentifier("lib-open")
                }
            }
            Section("Reading") {
                Picker("Reading", selection: Binding(get: { paper.read }, set: { setRead($0) })) {
                    ForEach(PaperCite.reads, id: \.self) { r in Text(String(r.prefix(1)).uppercased() + String(r.dropFirst())).tag(r) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("lib-read")
                if !paper.forWhat.isEmpty { LabeledContent("For", value: paper.forWhat) }
                if !paper.tags.isEmpty { LabeledContent("Tags", value: paper.tags.joined(separator: ", ")) }
            }
            Section("Cite") {
                cite("APA", PaperCite.apa(paper), id: "lib-cite-apa")
                cite("MLA", PaperCite.mla(paper), id: "lib-cite-mla")
                Button { Task { await copyBib() } } label: { Label("Copy BibTeX", systemImage: "doc.on.doc") }
                    .accessibilityIdentifier("lib-cite-bib")
            }
            if !paper.notes.isEmpty { Section("Notes") { Text(written: paper.notes).font(.nx(.callout)) } }
            if !paper.abstract.isEmpty { Section("Abstract") { Text(paper.abstract).font(.nx(.callout)).foregroundStyle(.secondary) } }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Paper")
        .phoneName("Paper", taken: 60)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cite(_ style: String, _ text: String, id: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            store.toast = .init(message: "Copied the \(style) reference")
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(style).font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                Text(text).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
            }
        }
        .accessibilityIdentifier(id)
    }

    private func setRead(_ read: String) {
        let was = paper.read
        guard read != was else { return }
        paper.read = read
        let folder = store.folder
        let id = paper.id
        Task {
            _ = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("paperSet", [("id", .string(id)), ("read", .string(read))], folder: folder) }).value
            changed()
            store.toast = .init(message: "Marked \(read)", action: .init(label: "Undo", testId: "lib-undo", run: {
                paper.read = was
                Task {
                    _ = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("paperSet", [("id", .string(id)), ("read", .string(was))], folder: folder) }).value
                    changed()
                }
            }))
        }
    }

    private func copyBib() async {
        let folder = store.folder
        let args: [(String, JSONValue)] = [("ids", .array([.string(paper.id)]))]
        let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("paperBib", args, folder: folder) }).value
        if let bib = v?["bib"]?.string, !bib.isEmpty {
            UIPasteboard.general.string = bib
            store.toast = .init(message: "Copied the BibTeX entry")
        }
    }
}

/// The way into the Research library from Study.
struct LibraryRow: View {
    @Environment(\.pushPage) private var pushPage
    var body: some View {
        link {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Research library").font(.nx(.body))
                    Text("Papers and sources for an IA, the EE or a paper, cited in APA, MLA or BibTeX").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "bookmark") }
        }
        .accessibilityIdentifier("study-library")
    }

    @ViewBuilder
    private func link<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.library, label: label)
        } else {
            NavigationLink(destination: { LibraryView() }, label: label)
        }
    }
}
