import SwiftUI
import NexusCore

/// All papers on the iPad and iPhone (Dec 7 2026, round 6), as the laptop's AllPapers.tsx (backend across.rs `allPapers` through
/// SharedBackend): every paper of every subject's question bank as the one table (DataTable, page "all-papers", its columns and views
/// in NexusCore AllPapersTable), the ones being worked on first, then each subject's, with its progress, markscheme and timed sitting.
/// A row opens the paper in its subject's bank. Opened from Exams, which offers it only on a core that has `allPapers`.
struct AllPapersView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var listing: AllPapers.Listing?
    @State private var problem: String?
    @State private var table = TableState.of("all-papers")
    @State private var opened: AllPapers.Paper?
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        let spec = spec
        // under a heading of its subject a row needn't say it again
        let under: Bool = table.look(spec).group.contains { $0.col == "place" || $0.col == "ws" }
        DataTable(spec, rows: listing?.papers ?? [], loaded: listing != nil) {
            if listing != nil { Section { lede } } else { waiting.bareRow() }
        } lead: {
            if listing != nil { lede } else { waiting }
        } menu: { _ in
            EmptyView()
        } row: { p in
            row(p, subject: p.working || !under)
        }
        .navigationTitle("All papers")
        .phoneName("All papers")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { p in BankView(workstreamId: p.ws, paper: p.path) }
        .task(id: BankLibrary.shared.version) { await load() }
    }

    private var spec: TableSpec<AllPapers.Paper> {
        let l = listing ?? AllPapers.Listing(papers: [], subjects: [])
        return TableSpec(page: "all-papers", one: "paper", many: "papers",
                         columns: AllPapers.columns(l) { store.workstream($0)?.color ?? $0 },
                         views: AllPapers.views.map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                         findPrompt: "Find a paper", open: { open($0) },
                         empty: "No papers yet. Put past papers in a subject's Files (or print one onto a board on the laptop) and they show here.")
    }

    /// (on the iPhone one line, how many there are, which opens to the rest)
    @ViewBuilder private var lede: some View {
        if Device.isPhone && across == .compact {
            PhoneLine(page: "all-papers", id: "about") {
                Text(AllPapers.lede(listing ?? AllPapers.Listing(papers: [], subjects: []))).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            } content: {
                about.padding(.horizontal, 18).padding(.bottom, 12)
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        } else {
            about
        }
    }

    private var about: some View {
        Text("\(AllPapers.lede(listing ?? AllPapers.Listing(papers: [], subjects: []))): the PDFs in Files and the papers printed onto a board, each once, with its markscheme. Your writing stays on its board.")
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("all-papers-lede")
    }

    @ViewBuilder private var waiting: some View {
        if let problem { ProblemNote(what: problem) } else { LoadingNote(what: "Finding your papers") }
    }

    /// a row of the table look tapped
    private func open(_ p: AllPapers.Paper) {
        if let pushPage, !Device.isPhone { pushPage(.bank(p.ws, p.path)) } else { opened = p }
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
