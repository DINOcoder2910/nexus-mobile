import SwiftUI
import NexusCore

/// Research library on the iPad and iPhone (Dec 11 2026, the laptop's Library.tsx; Roadmap i5zfjxh8): the papers, articles, books and
/// pages kept for an IA, the EE or a paper (papers/library.json, the laptop's backend papers.rs through SharedBackend), found by
/// words or a tag, each with its reading status, notes and abstract, cited in APA or MLA (PaperCite) or BibTeX (`paperBib`) with one
/// press to copy. Adding (a DOI, arXiv, BibTeX, Save from the Browser) stays on the laptop for now.
struct LibraryView: View {
    @Environment(NexusStore.self) private var store
    @State private var papers: [LibraryPaper] = []
    @State private var tags: [String] = []
    @State private var tag = ""
    @State private var find = ""
    @State private var loaded = false

    var body: some View {
        List {
            if !tags.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            chip("All", on: tag.isEmpty) { tag = "" }
                            ForEach(tags, id: \.self) { t in chip(t, on: tag == t) { tag = tag == t ? "" : t } }
                        }
                    }
                }
            }
            Section {
                ForEach(shown) { p in
                    NavigationLink { PaperPage(paper: p, changed: { Task { await load() } }) } label: { row(p) }
                        .accessibilityIdentifier("lib-paper-\(p.id)")
                }
                if loaded && shown.isEmpty {
                    Text(papers.isEmpty ? "No papers yet. Add them on the laptop's Research library: a DOI, an arXiv link, BibTeX, or Save from the Browser."
                                        : "No paper has that.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("lib-none")
                }
            } footer: {
                if !papers.isEmpty { Text("\(papers.count) in papers/library.json, with library.bib beside it for Overleaf or Zotero.") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Research library")
        .searchable(text: $find, prompt: "Find a paper")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await copyBib(ids: shown.map(\.id), what: tag.isEmpty && find.isEmpty ? "the library" : "these papers") } } label: {
                    Label("Copy BibTeX", systemImage: "doc.on.doc")
                }
                .disabled(shown.isEmpty)
                .accessibilityIdentifier("lib-copy-bib")
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private var shown: [LibraryPaper] {
        let words: [String] = find.lowercased().split(separator: " ").map(String.init)
        var out: [LibraryPaper] = []
        for p in papers {
            if !tag.isEmpty && !p.tags.contains(tag) { continue }
            let text: String = [p.title, p.authors.joined(separator: " "), p.journal, p.year, p.tags.joined(separator: " "), p.forWhat, p.notes].joined(separator: " ").lowercased()
            if words.allSatisfy({ text.contains($0) }) { out.append(p) }
        }
        return out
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

    private func chip(_ t: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t).font(.nx(.caption, .semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                .background(on ? Kit.selected : Kit.hover, in: Capsule())
                .foregroundStyle(Kit.ink)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("lib-tag-\(t)")
    }

    private func load() async {
        let folder = store.folder
        guard let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value else {
            loaded = true
            return
        }
        papers = (v["papers"]?.array ?? []).map(LibraryPaper.init)
        tags = (v["tags"]?.array ?? []).compactMap { $0.string ?? $0["tag"]?.string }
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
