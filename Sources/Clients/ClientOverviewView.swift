import NexusCore
import SwiftUI

/// A client's overview, opened by its name in the list as on the laptop: its people with the ones who need him first and what each has,
/// then where its requests, board, invitations, updates and the map of its app stand, each opening its own page, then its own project's
/// parts as that project's page shows them (ClientProject; the same views), or a row that starts one. What is left to set up, making codes and sending stay on the laptop.
struct ClientOverviewView: View {
    let client: String
    let pushed: Bool
    /// opens a page in the overview's place (the iPad)
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    /// its project's Add a decision and Change
    @State private var actions = WorkstreamActions()
    @State private var lib = ClientsLibrary.shared
    /// where its map stands ("6 screens, 2 shared parts"), when the laptop has made one
    @State private var map: String?
    @State private var all = false
    /// on the iPhone a page comes over the overview, so Back is the overview again
    @State private var over: ClientPage?
    private static let first = 8

    var body: some View {
        List {
            if let c = lib.list?[client] {
                head(c).bareRow()
                people(c)
                Section {
                    line("tray", "Requests", "client-overview-requests", { show(.requests(client: c.id, open: nil)) }) {
                        Text(c.requestWords).foregroundStyle(c.requests.ready + c.requests.stuck > 0 ? Kit.ink : Kit.muted)
                    }
                    if let b = c.board {
                        line("list.bullet", "Board", "client-overview-board", { show(.board(client: c.id, news: b.draft != nil)) }) {
                            Text(b.words).foregroundStyle(b.draft == nil ? Kit.muted : Kit.ink)
                        }
                    }
                    line(c.access.byCode ? "lock" : "link", c.access.title, "client-overview-access", { show(.access(client: c.id)) }) {
                        Text(c.access.line).foregroundStyle(c.access.asks.isEmpty ? Kit.muted : Kit.ink)
                    }
                    line("arrow.down.to.line", "Updates", "client-overview-updates", { show(.updates(client: c.id)) }) { updates(c) }
                    if let map {
                        line("map", "Map", "client-overview-map", { show(.map(client: c.id)) }) { Text(map).foregroundStyle(Kit.muted) }
                    }
                    if let w = ClientProject.of(c, in: store.snapshot) {
                        line("hammer", "Open its project", "client-project-open", { openProject(w, .overview) }) {
                            Text(w.parked ? "\(w.name), parked" : w.name).foregroundStyle(Kit.muted)
                        }
                    }
                }
                if let w = ClientProject.of(c, in: store.snapshot) {
                    project(w)
                } else if store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil {
                    Section {
                        Button { store.startProject(for: c) } label: {
                            Label("Keep next steps, notes and files here", systemImage: "plus")
                                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Starts a project for this client")
                        .accessibilityIdentifier("client-project-start")
                    }
                }
            } else {
                LoadingNote(what: "Reading this client", rows: 3).bareRow()
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .task(id: lib.version) {
            let data = store.folder
            let c = client
            let got = await Task.detached(priority: .userInitiated) { Clients.map(of: c, in: data)?.words }.value
            if !Task.isCancelled { map = got }
        }
        .workstreamPrompts(actions, store: store)
        .modifier(ClientBar(pushed: pushed, title: lib.list?[client]?.name ?? ""))
        .navigationDestination(item: $over) { p in ClientPageView(page: p, pushed: true, go: { over = $0 }).id(p) }
    }

    // MARK: its project

    @ViewBuilder private func project(_ w: Workstream) -> some View {
        // (one section: the list rounds each section's corners, and cut the first and last letters of every part's heading)
        Section {
            part { SubjectNextUp(workstream: w, most: 6, adds: true) { openProject(w, .tasks) } }
            part { ProjectPart(workstream: w) }
            part { ProjectBriefCard(workstream: w) }
            part { DecisionsCard(workstream: w, actions: actions) }
            part { SubjectFilesCard(workstream: w) { pushPage?(.files(w.folder)) } }
        }
        .listSectionSpacing(0)
    }

    /// One part in a row of its own, its heading below the section's round corner. A list row with a plain Button in it is pressed as a whole: borderless keeps each button to itself.
    private func part<P: View>(@ViewBuilder _ p: () -> P) -> some View {
        p().buttonStyle(.borderless).padding(.top, 28).bareRow()
    }

    private func openProject(_ w: Workstream, _ tab: SubjectPage.Tab) {
        SubjectNav.shared.tabs[w.id] = tab
        pushPage?(.subject(w.id))
    }

    private func show(_ p: ClientPage) {
        if pushed { over = p } else { go(p) }
    }

    private func head(_ c: Client) -> some View {
        HStack(spacing: 12) {
            ClientTile(client: c)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.name).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                Text(c.appName).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("client-overview")
    }

    // MARK: its people

    @ViewBuilder private func people(_ c: Client) -> some View {
        let order = c.inOrder
        let shown = all ? order : Array(order.prefix(Self.first))
        let title: String = order.count > 1 ? "People, \(order.count)" : "People"
        Section(title) {
            if order.isEmpty {
                Text("Nobody here yet. Add people on your laptop.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(shown) { p in
                Button { show(.person(client: c.id, person: p.id)) } label: { person(p, of: c) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("client-overview-person-\(p.id)")
            }
            if order.count > shown.count {
                Button("Show all \(order.count)") { all = true }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("client-overview-all")
            }
        }
    }

    private func person(_ p: ClientPerson, of c: Client) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ClientFace(name: p.name, look: c.look)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(p.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    if let at = p.last?.date { Text(ClientWords.short(at)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                    Spacer(minLength: 4)
                    if p.unread > 0 { ClientCount(n: p.unread, words: "unread") }
                }
                ClientSaid(person: p).lineLimit(1)
                versions(p)
            }
        }
        .padding(.vertical, 4)
        .opacity(p.off ? 0.55 : 1)
        .contentShape(Rectangle())
    }

    /// "Mac 1.2.0 · behind, Windows 1.3.0": what each of their computers runs
    private func versions(_ p: ClientPerson) -> some View {
        var words = Text(p.computers.isEmpty ? "No computer yet" : "").foregroundStyle(Kit.muted)
        for (i, d) in p.computers.enumerated() {
            let name: String = [d.os?.word, d.version].compactMap { $0 }.joined(separator: " ")
            words = words + Text(i == 0 ? name : ", \(name)").foregroundStyle(Kit.muted)
            if d.behind { words = words + Text(" · behind").foregroundStyle(Theme.soon) }
        }
        return words.font(.nx(.footnote)).multilineTextAlignment(.leading)
    }

    // MARK: its requests and updates

    @ViewBuilder private func updates(_ c: Client) -> some View {
        if c.offers.isEmpty {
            Text(c.updates.isEmpty ? "Nothing sent yet" : "None on offer now").foregroundStyle(Kit.muted)
        }
        ForEach(c.offers) { o in
            let day: String = o.date.map { ", " + ClientWords.short($0) } ?? ""
            Text("\(o.os.word) \(o.version)").foregroundStyle(Kit.ink) + Text("\(day). \(o.words)").foregroundStyle(Kit.muted)
        }
    }

    private func line<Words: View>(_ icon: String, _ title: String, _ id: String, _ open: @escaping () -> Void, @ViewBuilder words: () -> Words) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    words().font(.nx(.subheadline)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The overview as a page of the stack's path (`Screen.client`): from a client's project, and from the iPhone's list.
struct ClientOverviewPage: View {
    let client: String
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared

    var body: some View {
        Group {
            if let all = lib.list, all[client] == nil {
                EmptyNote(title: "This client is not in the folder", detail: "It may have been taken out on the laptop.", icon: "questionmark.folder")
            } else {
                ClientOverviewView(client: client, pushed: true, go: { _ in })
            }
        }
        .task(id: store.snapshot.loadedAt) { await lib.load(store.folder) }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }
}
