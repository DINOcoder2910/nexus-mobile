import SwiftUI
import NexusCore

/// All papers on the iPad and iPhone (Dec 7 2026, round 6), as the laptop's AllPapers.tsx (backend across.rs `allPapers` through
/// SharedBackend): every paper of every subject's question bank in one list, the ones being worked on first, then each subject's,
/// with its progress, markscheme and timed sitting; Find narrows it by title and a subject picker to one subject. A row opens the
/// paper in its subject's bank. Opened from Exams, which offers it only on a core that has `allPapers`.
struct AllPapersView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var listing: AllPapers.Listing?
    @State private var problem: String?
    @State private var only = ""
    @State private var find = ""

    var body: some View {
        List {
            if let l = listing {
                Section {
                    Text("\(AllPapers.lede(l)): the PDFs in Files and the papers printed onto a board, each once, with its markscheme. Your writing stays on its board.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("all-papers-lede")
                    if l.subjects.count > 1 {
                        Picker("Subject", selection: $only) {
                            Text("Every subject").tag("")
                            ForEach(l.subjects) { s in Text("\(s.name) (\(s.count))").tag(s.id) }
                        }
                        .accessibilityIdentifier("all-papers-only")
                    }
                }
                let working: [AllPapers.Paper] = shown(l.working)
                if working.isEmpty && l.subjects.allSatisfy({ shown(l.rest($0.id)).isEmpty }) {
                    Text(l.papers.isEmpty ? "No papers yet. Put past papers in a subject's Files (or print one onto a board on the laptop) and they show here."
                                          : "No paper matches.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("all-papers-none")
                }
                if !working.isEmpty {
                    Section {
                        ForEach(working) { p in row(p, subject: true) }
                    } header: { SectionTitle(title: "Working on") }
                }
                ForEach(l.subjects) { s in
                    let rest: [AllPapers.Paper] = shown(l.rest(s.id))
                    if !rest.isEmpty {
                        Section {
                            ForEach(rest) { p in row(p, subject: false) }
                        } header: {
                            HStack(spacing: 8) {
                                Circle().fill(store.color(workstream: s.id)).frame(width: 9, height: 9)
                                SectionTitle(title: s.name)
                            }
                        }
                    }
                }
            } else if let problem {
                ProblemNote(what: problem).bareRow()
            } else {
                LoadingNote(what: "Finding your papers")
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $find, prompt: "Find a paper")
        .navigationTitle("All papers")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: BankLibrary.shared.version) { await load() }
    }

    /// the papers the subject picker and Find leave
    private func shown(_ list: [AllPapers.Paper]) -> [AllPapers.Paper] {
        let f: String = find.trimmingCharacters(in: .whitespaces).lowercased()
        var out: [AllPapers.Paper] = []
        for p in list {
            if !only.isEmpty && p.ws != only { continue }
            if !f.isEmpty && !p.title.lowercased().contains(f) { continue }
            out.append(p)
        }
        return out
    }

    @ViewBuilder
    private func row(_ p: AllPapers.Paper, subject: Bool) -> some View {
        let label = HStack(spacing: 10) {
            if subject { Circle().fill(store.color(workstream: p.ws)).frame(width: 8, height: 8) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.title).font(.nx(.body))
                    if p.pinned { Image(systemName: "pin.fill").imageScale(.small).foregroundStyle(Kit.faint) }
                }
                Text(subject ? "\(p.wsName) · \(AllPapers.line(p))" : AllPapers.line(p)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
        }
        Group {
            if pushPage != nil, !Device.isPhone {
                NavigationLink(value: Screen.bank(p.ws, p.path)) { label }
            } else {
                NavigationLink { BankView(workstreamId: p.ws, paper: p.path) } label: { label }
            }
        }
        .accessibilityIdentifier("all-papers-row")
    }

    private func load() async {
        let folder = store.folder
        let got: JSONValue? = try? await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call("allPapers", [], folder: folder)
        }.value
        if let got {
            listing = AllPapers.read(got)
            problem = nil
        } else if listing == nil {
            problem = "All papers needs this app updated to the laptop's Nexus."
        }
    }
}
