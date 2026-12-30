import NexusCore
import SwiftUI

/// Beside an app's page, or under it on the iPhone (the laptop's AppSide): its last versions, how it runs over all its computers, the next
/// tasks of its project, and its other pages, each with where it stands. Its content alone: PagePanes or the page scrolls it.
struct ClientAppSide: View {
    let client: String
    let show: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var lib = ClientsLibrary.shared
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }

    var body: some View {
        if let c = lib.list?[client] {
            VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
                updates(c)
                runs(c)
                if let w = ClientProject.of(c, in: store.snapshot) {
                    next(w)
                } else if store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil {
                    start(c)
                }
                pages(c)
            }
        }
    }

    private func updates(_ c: Client) -> some View {
        ClientFold(name: "Updates", id: "client-overview-updates", open: { show(.updates(client: c.id)) }) {
            if c.lastVersions.isEmpty { Text("Nothing sent yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            ForEach(c.lastVersions) { v in
                if v.id != c.lastVersions.first?.id { Kit.line.frame(height: 1) }
                ClientVersionButton(client: c, versions: [v.version], id: "client-overview-version") {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(v.name).font(.nx(.subheadline, .semibold)).monospacedDigit().foregroundStyle(Kit.ink).frame(minWidth: 52, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            if !v.title.isEmpty { Text(v.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
                            Text([v.at.map { ClientWords.short($0) } ?? "", v.words].filter { !$0.isEmpty }.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private func runs(_ c: Client) -> some View {
        let facts = c.runs(now: Date())
        if !facts.isEmpty {
            part("How it runs", "runs") {
                DetailFacts(facts.map { DetailFact($0.name, $0.words) })
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("client-runs")
        }
    }

    // MARK: its project

    @ViewBuilder private func next(_ p: Workstream) -> some View {
        let tasks = Clients.next(p.id, from: store.planning.open)
        let asked = store.snapshot.tasks.values.filter { $0.isQuestion && !$0.done && !$0.someday && $0.workstream == p.id }.count
        if !tasks.isEmpty || asked > 0 {
            part("Next on the project", "next", count: tasks.isEmpty ? nil : "\(tasks.count)") {
                if !tasks.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(tasks) { t in
                            if t.id != tasks.first?.id { Kit.line.frame(height: 1).padding(.leading, 52) }
                            TaskRow(task: t, showWorkstream: false, showCrumb: false, compact: true, testId: "client-task")
                                .padding(.horizontal, 12).padding(.vertical, 8)
                        }
                    }
                    .kitSurface()
                }
                if asked > 0 {
                    line("questionmark.circle", asked == 1 ? "1 question waiting" : "\(asked) questions waiting", nil, "client-project-questions") {
                        WindowRouter.shared.live = .tab(p.id, .overview)
                    }
                }
            }
        }
    }

    /// No project yet: one quiet row starts it, with Undo on the bar.
    private func start(_ c: Client) -> some View {
        Button { store.startProject(for: c) } label: {
            Label("Keep next steps, notes and files here", systemImage: "plus")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Starts a project for this client")
        .accessibilityIdentifier("client-project-start")
    }

    // MARK: its other pages

    private func pages(_ c: Client) -> some View {
        ClientPart {
            line(c.access.byCode ? "lock" : "link", c.access.title, c.access.line, "client-overview-access", waits: !c.access.asks.isEmpty) { show(.access(client: c.id)) }
            if c.hasBuilds {
                line("terminal", "Builds", c.newBuilds > 0 ? "\(c.newBuilds) new" : "Nothing new", "client-overview-builds", waits: c.newBuilds > 0) {
                    show(.builds(client: c.id, person: nil, open: nil))
                }
            }
            if let b = c.board {
                line("list.bullet", "Board", b.words, "client-overview-board", waits: b.draft != nil) { show(.board(client: c.id, news: b.draft != nil)) }
            }
            if let map = lib.apps[client]?.map { line("map", "Map", map, "client-overview-map") { show(.map(client: c.id)) } }
        }
    }

    private func part<C: View>(_ name: String, _ id: String, count: String? = nil, @ViewBuilder _ content: @escaping () -> C) -> some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart(name, page: "client", id: id, count: count, startsOpen: true, gap: 10) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            } content: { content() }
        }
    }

    private func line(_ icon: String, _ title: String, _ words: String?, _ id: String, waits: Bool = false, _ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body)).foregroundStyle(Kit.ink)
                    if let words { Text(words).font(.nx(.footnote)).foregroundStyle(waits ? Kit.ink : Kit.muted).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .frame(minHeight: words == nil ? max(44, space.row) : space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
