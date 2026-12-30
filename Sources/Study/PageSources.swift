import SwiftUI
import NexusCore

/// An IA's or the EE's sources on its own page (nexus desktop/src/screens/PageSources.tsx, Atlas Dec 11 2026: "An IA's or the
/// EE's sources on its page"): the Research library's papers whose "for" names this page (Physics IA, EE), with how far he has read
/// each (tap for the next) and the library one tap away. Nothing shows on a page no paper is for.
struct PageSources: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let go: (Screen) -> Void
    @Environment(\.horizontalSizeClass) private var size
    @State private var mine: [LibraryPaper] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !mine.isEmpty {
                let read = "\(mine.filter { $0.read == "read" }.count) of \(mine.count) read"
                PagePart("Sources", page: "subject", id: "sources", count: read) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Sources").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    Text(read).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("page-sources-count")
                    Spacer()
                    Button("Research library") { go(.library) }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).buttonStyle(.borderless)
                        .accessibilityIdentifier("page-sources-library")
                }
                } content: {
                VStack(spacing: 0) {
                    ForEach(Array(mine.prefix(8).enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Kit.line.frame(height: 1).padding(.leading, 14) }
                        row(p)
                    }
                    if mine.count > 8 || (Device.isPhone && size == .compact) {
                        Button(mine.count > 8 ? "\(mine.count - 8) more in the library" : "Research library") { go(.library) }
                            .font(.nx(.callout)).foregroundStyle(Theme.accent).buttonStyle(.borderless).padding(12)
                    }
                }
                .kitSurface()
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(mine.isEmpty ? "page-sources-none" : "page-sources")
        .task(id: "\(name)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
    }

    private func row(_ p: LibraryPaper) -> some View {
        let by: String = [p.authors.first.map { String($0.split(separator: ",").first ?? "") }, p.year.isEmpty ? nil : p.year]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            (Text(p.title).foregroundColor(Kit.ink) + Text(by.isEmpty ? "" : " · \(by)").foregroundColor(Kit.faint))
                .font(.nx(.callout)).lineLimit(2)
            Spacer(minLength: 8)
            Button { next(p) } label: {
                Chip(text: Self.word(p.read), color: p.read == "read" ? Theme.accent : Kit.muted, strong: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("page-source-read")
            .accessibilityValue(p.read)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-source")
    }

    static func word(_ read: String) -> String { read == "to read" ? "To read" : read == "reading" ? "Reading" : "Read" }

    private func load() async {
        let folder = store.folder
        let v = try? await Task.detached(priority: .utility, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value
        let all: [LibraryPaper] = (v?["papers"]?.array ?? []).map(LibraryPaper.init)
        mine = all.filter { PaperCite.sourceFor(page: name, forWhat: $0.forWhat) }
    }

    /// to read → reading → read → to read, as the laptop's press
    private func next(_ p: LibraryPaper) {
        let reads = PaperCite.reads
        let to = reads[((reads.firstIndex(of: p.read) ?? 0) + 1) % reads.count]
        let folder = store.folder
        let id = p.id
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated, operation: {
                    try SharedBackend.shared.call("paperSet", [("id", .string(id)), ("read", .string(to))], folder: folder)
                }).value
                await load()
            } catch {
                store.toast = .init(message: "Could not save that: \(error.localizedDescription)")
            }
        }
    }
}
