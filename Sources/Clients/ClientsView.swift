import NexusCore
import SwiftUI

/// Clients on the iPad and iPhone, as the laptop's (nexus `desktop/src/clients`, docs/clients.md): everyone he builds an app for, what they
/// say, what they asked for and what Claude did about it, and the versions that went out. The iPad has the list beside the open page, the
/// iPhone pushes it. Nothing here goes to a client: sending, shipping and trying need the laptop, which holds the keys and the code.
struct ClientsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var lib = ClientsLibrary.shared
    @State private var open: ClientPage?

    private var beside: Bool { sizeClass != .compact }

    var body: some View {
        Group {
            if let all = lib.list, all.clients.isEmpty {
                ScrollView {
                    EmptyNote(title: "No clients yet", detail: "Set one up on your laptop, and it shows here.", icon: "briefcase")
                        .padding(.horizontal, 20).padding(.top, 40)
                }
                .background(Kit.page)
            } else if beside {
                HStack(spacing: 0) {
                    people.frame(width: 330)
                    Rectangle().fill(Kit.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
                    Group {
                        if let open { page(open, pushed: false) } else { Kit.page }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                people.navigationDestination(item: $open) { p in page(p, pushed: true) }
            }
        }
        .navigationTitle("Clients")
        .task(id: store.snapshot.loadedAt) { await lib.load(store.folder); settle() }
        .onChange(of: lib.ask) { _, _ in settle() }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    /// Opens what was asked for; beside the list on the iPad, something is always open: what waits for him, else the first person.
    private func settle() {
        if let a = lib.ask { lib.ask = nil; open = a; return }
        guard beside, open == nil else { return }
        if let c = lib.clients.first(where: { $0.requests.ready + $0.requests.stuck > 0 }) {
            open = .requests(client: c.id, open: nil)
        } else if let c = lib.clients.first(where: { !$0.people.isEmpty }), let p = c.people.first {
            open = .person(client: c.id, person: p.id)
        } else if let c = lib.clients.first {
            open = .overview(client: c.id)
        }
    }

    private func page(_ p: ClientPage, pushed: Bool) -> some View {
        ClientPageView(page: p, pushed: pushed, go: { open = $0 }).id(p)
    }

    // MARK: the list

    private var people: some View {
        List(plain: true) {
            if let problem = lib.problem {
                ProblemNote(what: "Your clients couldn't be read.", details: problem, action: { Task { await lib.load(store.folder) } }).bareRow()
            }
            if lib.list == nil && lib.problem == nil {
                LoadingNote(what: "Reading your clients", rows: 3).bareRow()
            }
            ForEach(lib.clients) { c in
                Button { open = .overview(client: c.id) } label: { head(c) }
                    .buttonStyle(.plain)
                    .modifier(PickedRow(on: beside && open == .overview(client: c.id)))
                    .accessibilityHint("Opens its overview")
                    .accessibilityIdentifier("client-name-\(c.id)")
                ForEach(c.people) { p in
                    let to = ClientPage.person(client: c.id, person: p.id)
                    Button { open = to } label: { person(p, of: c) }
                        .buttonStyle(.plain)
                        .modifier(PickedRow(on: beside && (open == to || isBuilds(of: c, by: p.id))))
                        .accessibilityIdentifier("client-person-\(p.id)")
                }
                Button { open = .requests(client: c.id, open: nil) } label: { requests(c) }
                    .buttonStyle(.plain)
                    .modifier(PickedRow(on: beside && isRequests(of: c)))
                    .accessibilityIdentifier("client-requests-\(c.id)")
                if let b = c.board {
                    Button { open = .board(client: c.id, news: b.draft != nil) } label: { board(b) }
                        .buttonStyle(.plain)
                        .modifier(PickedRow(on: beside && isBoard(of: c)))
                        .accessibilityIdentifier("client-board-\(c.id)")
                }
                Button { open = .access(client: c.id) } label: { access(c) }
                    .buttonStyle(.plain)
                    .modifier(PickedRow(on: beside && open == .access(client: c.id)))
                    .accessibilityIdentifier("client-access-\(c.id)")
                if c.hasBuilds {
                    Button { open = .builds(client: c.id, person: nil, open: nil) } label: { builds(c) }
                        .buttonStyle(.plain)
                        .modifier(PickedRow(on: beside && isBuilds(of: c, by: nil)))
                        .accessibilityIdentifier("client-builds-\(c.id)")
                }
                Button { open = .updates(client: c.id) } label: { updates(c) }
                    .buttonStyle(.plain)
                    .modifier(PickedRow(on: beside && open == .updates(client: c.id)))
                    .accessibilityIdentifier("client-updates-\(c.id)")
                if c.hasGoing {
                    Button { open = .going(client: c.id) } label: { line("gauge.with.needle", "How it's going", nil) { EmptyView() } }
                        .buttonStyle(.plain)
                        .modifier(PickedRow(on: beside && open == .going(client: c.id)))
                        .accessibilityIdentifier("client-going-\(c.id)")
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await lib.load(store.folder) }
    }

    private func isRequests(of c: Client) -> Bool {
        if case .requests(let id, _)? = open { return id == c.id }
        return false
    }

    private func isBoard(of c: Client) -> Bool {
        if case .board(let id, _)? = open { return id == c.id }
        return false
    }

    private func isBuilds(of c: Client, by person: String?) -> Bool {
        if case .builds(let id, let who, _)? = open { return id == c.id && who == person }
        return false
    }

    private func head(_ c: Client) -> some View {
        HStack(spacing: 12) {
            ClientTile(client: c)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(c.appName).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 4)
        }
        .padding(.top, 10).padding(.bottom, 6)
        .contentShape(Rectangle())
    }

    private func person(_ p: ClientPerson, of c: Client) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ClientFace(name: p.name, look: c.look)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(p.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    CoDeveloperMark(person: p)
                    Spacer(minLength: 4)
                    if let at = p.last?.date { Text(ClientWords.short(at)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ClientSaid(person: p).lineLimit(2)
                    Spacer(minLength: 4)
                    if p.toLook > 0 { ClientCount(n: p.toLook, words: p.toLookWords) }
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func requests(_ c: Client) -> some View {
        let n = c.requests.ready + c.requests.stuck
        return line("tray", "Requests", nil) {
            if n > 0 { ClientCount(n: n, words: "to look at") }
        }
    }

    private func board(_ b: ClientBoard) -> some View {
        line("list.bullet", "Board", b.draft == nil ? nil : "News ready to send") { EmptyView() }
    }

    private func access(_ c: Client) -> some View {
        let n = c.access.asks.count
        let failed = ClientPresses.shared.failed(c.id).count
        let sub: String? = failed == 0 ? nil : failed == 1 ? "One change didn't go through" : "\(failed) changes didn't go through"
        return line(c.access.byCode ? "lock" : "link", c.access.title, sub) {
            if n > 0 { ClientCount(n: n, words: "asking to come in") }
        }
    }

    private func builds(_ c: Client) -> some View {
        line("terminal", "Builds", nil) {
            if c.newBuilds > 0 { ClientCount(n: c.newBuilds, words: "new") }
        }
    }

    private func updates(_ c: Client) -> some View {
        var parts: [String] = []
        if let m = c.newestMac { parts.append("Mac \(m.version)") }
        if let w = c.newestWindows { parts.append("Windows \(w.version)") }
        return line("arrow.down.to.line", "Updates", parts.isEmpty ? "None yet" : parts.joined(separator: ", ")) { EmptyView() }
    }

    private func line<End: View>(_ icon: String, _ title: String, _ sub: String?, @ViewBuilder end: () -> End) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.nx(.body)).foregroundStyle(Kit.ink)
                if let sub { Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 4)
            end()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// One page of Clients, beside the list or pushed.
struct ClientPageView: View {
    let page: ClientPage
    let pushed: Bool
    let go: (ClientPage) -> Void

    var body: some View {
        switch page {
        case .overview(let c): ClientOverviewView(client: c, pushed: pushed, go: go)
        case .person(let c, let who): ClientPersonView(client: c, person: who, pushed: pushed, go: go)
        case .requests(let c, let one): ClientRequestsView(client: c, first: one, pushed: pushed, go: go)
        case .access(let c): ClientAccessView(client: c, pushed: pushed)
        case .updates(let c): ClientUpdatesView(client: c, pushed: pushed)
        case .board(let c, let news): ClientBoardView(client: c, news: news, pushed: pushed, go: go)
        case .map(let c): ClientMapView(client: c, pushed: pushed, go: go)
        case .builds(let c, let who, let one): ClientBuildsView(client: c, person: who, first: one, pushed: pushed, go: go)
        case .going(let c): ClientGoingView(client: c, pushed: pushed, go: go)
        }
    }
}

/// The row whose page is open beside the list.
private struct PickedRow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.listRowBackground(on ? Kit.selected : Kit.page).listRowSeparator(.hidden).accessibilityAddTraits(on ? .isSelected : [])
    }
}
