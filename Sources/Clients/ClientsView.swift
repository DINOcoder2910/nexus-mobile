import NexusCore
import SwiftUI

/// Clients on the iPad and iPhone, as the laptop's (nexus `desktop/src/clients`, docs/clients.md; redrawn Dec 28 2026): the list of every app
/// with its people and pages, what he picked there in the middle, and what says more about it at the side (PagePanes: a wide iPad has all
/// three, the iPhone pushes the page). What he sends or ships from a paired device the laptop carries out (ClientPresses): it holds the keys and the code.
struct ClientsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.space) private var space
    @Environment(\.pushPage) private var pushPage
    @State private var lib = ClientsLibrary.shared
    @State private var presses = ClientPresses.shared
    @State private var open: ClientPage?
    @State private var panes = PagePanesState()
    /// How it's going, for its page and its side
    @State private var going = ClientGoingState()
    /// the apps whose people all show
    @State private var everyone: Set<String> = []
    @State private var sheet: Sheet?
    @State private var find = ClientFindState()

    /// making an invitation or code at a client, or pairing this device
    private struct Sheet: Identifiable {
        var client: String
        var item: ClientAccessItem
        var id: String { "\(client) \(item)" }
    }

    /// looked for again when a sync brings something
    private struct Looking: Hashable { var words: String, version: Int }

    private var slim: Bool { Device.isPhone || sizeClass == .compact }

    var body: some View {
        Group {
            if let all = lib.list, all.clients.isEmpty {
                ScrollView {
                    EmptyNote(title: "No clients yet", detail: "Set one up on your laptop, and it shows here.", icon: "briefcase")
                        .padding(.horizontal, 20).padding(.top, 40)
                }
                .background(Kit.page)
            } else {
                PagePanes(picked: $open, state: $panes, back: "All clients", hasSide: ClientPageSide.has, sideTop: going.picked.map { AnyHashable($0) }) {
                    list
                } page: { p in
                    ClientPageView(page: p, pushed: slim, going: going, go: { open = $0 })
                } side: { p in
                    ClientPageSide(page: p, going: going, over: panes.sideOpen, go: { open = $0 })
                }
            }
        }
        .navigationTitle("Clients")
        .phoneName("Clients")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .sheet(item: $sheet) { ClientAccessSheet(client: $0.client, item: $0.item) }
        .task(id: store.snapshot.loadedAt) { await lib.load(store.folder); settle() }
        .task(id: Looking(words: find.words, version: lib.version)) { await find.look(in: store.folder) }
        .onChange(of: lib.ask) { _, _ in settle() }
        .onChange(of: open) { _, _ in going.picked = nil }
        .onChange(of: panes.listStands) { _, _ in settle() }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    /// Opens what was asked for; beside the list on the iPad, something is always open: what waits for him, else the first person.
    private func settle() {
        if let a = lib.ask { lib.ask = nil; open = a; return }
        guard panes.listStands, open == nil else { return }
        if let c = lib.clients.first(where: { $0.waitingOn > 0 }) {
            open = .requests(client: c.id, open: nil)
        } else if let c = lib.clients.first(where: { !$0.people.isEmpty }), let p = c.people.first {
            open = .person(client: c.id, person: p.id)
        } else if let c = lib.clients.first {
            open = .overview(client: c.id)
        }
    }

    // MARK: the bar

    /// the app he is on; the only one, while nothing is open
    private var current: Client? {
        if let open { return lib.list?[open.client] }
        return lib.clients.count == 1 ? lib.clients.first : nil
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        // (making a way in is an ask the laptop carries out: only once this device is paired with it)
        if presses.paired, let c = current, !c.access.versions.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { invite(c, "client-bar-invite") }
        }
        if let c = current ?? lib.clients.first {
            ToolbarItem(placement: .topBarTrailing) { more(c) }
        }
    }

    /// Invite someone; where people sign in with a code, whose code it is comes first
    @ViewBuilder private func invite(_ c: Client, _ id: String, _ words: String? = nil) -> some View {
        if c.access.byCode {
            Menu {
                ForEach(c.people) { p in Button(p.name) { sheet = Sheet(client: c.id, item: .invite(p.id)) } }
            } label: { Label(words ?? "Make a code", systemImage: "plus") }
                .disabled(c.people.isEmpty)
                .accessibilityIdentifier(id)
        } else {
            Button { sheet = Sheet(client: c.id, item: .invite(nil)) } label: { Label(words ?? "Invite someone", systemImage: "plus") }
                .accessibilityIdentifier(id)
        }
    }

    private func more(_ c: Client) -> some View {
        Menu {
            if presses.paired, current == nil {
                ForEach(lib.clients.filter { !$0.access.versions.isEmpty }) { one in
                    invite(one, "client-more-invite-\(one.id)", one.access.byCode ? "Make a code at \(one.name)" : "Invite someone at \(one.name)")
                }
            }
            Button { sheet = Sheet(client: c.id, item: .pair) } label: {
                Label(presses.paired ? "This \(Device.name) is paired" : "Pair this \(Device.name)", systemImage: presses.paired ? PressKey.icon : "qrcode.viewfinder")
            }
            .accessibilityIdentifier("client-more-pair")
            Button { Task { await lib.load(store.folder) } } label: { Label("Read again", systemImage: "arrow.clockwise") }
                .accessibilityIdentifier("client-more-again")
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("client-more")
    }

    // MARK: the list

    private var list: some View {
        VStack(spacing: 0) {
            if !lib.clients.isEmpty { ClientFindBox(find: find) }
            rows
        }
        .background(Kit.page)
    }

    private var rows: some View {
        let words = find.words
        let seen = Clients.narrowed(lib.clients, to: words)
        return List(plain: true) {
            if let problem = lib.problem {
                ProblemNote(what: "Your clients couldn't be read.", details: problem, action: { Task { await lib.load(store.folder) } }).bareRow()
            }
            if lib.list == nil && lib.problem == nil {
                LoadingNote(what: "Reading your clients", rows: 3).bareRow()
            }
            ForEach(seen) { one in
                let c = one.client
                row(.overview(client: c.id), on: open == .overview(client: c.id), "client-name-\(c.id)") { head(c, first: c.id == seen.first?.id) }
                    .accessibilityHint("Opens its page")
                if words.isEmpty {
                    people(of: c)
                    pages(of: c)
                } else {
                    ForEach(one.people) { p in personRow(p, of: c) }
                }
            }
            if !words.isEmpty { messages(words, nobody: seen.isEmpty) }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await lib.load(store.folder) }
    }

    /// the messages found in every chat, under the apps and people; the open page stays as it is until he presses one
    @ViewBuilder private func messages(_ words: String, nobody: Bool) -> some View {
        if let hits = find.hits, !hits.isEmpty {
            Text("Messages").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                .padding(.top, nobody ? 0 : space.partGap)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("clients-hits")
                .modifier(PickedRow(on: false))
            ForEach(hits) { h in
                Button {
                    find.picks += 1 // (the keyboard stayed and left the chat a line of room, the message out of sight)
                    lib.jump = ClientChatJump(client: h.client, person: h.person, message: h.message)
                    open = .person(client: h.client, person: h.person)
                } label: { ClientHitRow(hit: h, name: lib.list?[h.client]?.people.first { $0.id == h.person }?.name ?? h.person, words: words) }
                    .buttonStyle(.plain)
                    .modifier(PickedRow(on: false))
                    .accessibilityHint("Opens the chat at this message")
                    .accessibilityIdentifier("clients-hit")
            }
        } else if nobody, words.count < 2 || find.hits != nil {
            Text("Nobody and no message with “\(ClientDraft.line(find.text))”.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.vertical, 12)
                .accessibilityIdentifier("clients-find-none")
                .modifier(PickedRow(on: false))
        }
    }

    private func personRow(_ p: ClientPerson, of c: Client) -> some View {
        row(.person(client: c.id, person: p.id), on: picked(in: c) == p.id, "client-person-\(p.id)") { person(p, of: c) }
    }

    @ViewBuilder private func people(of c: Client) -> some View {
        let all = everyone.contains(c.id)
        let shown = c.listed(everyone: all, picked: picked(in: c))
        ForEach(shown.people) { p in personRow(p, of: c) }
        if let n = shown.more {
            Button { withAnimation(Kit.snap) { if all { everyone.remove(c.id) } else { everyone.insert(c.id) } } } label: {
                line("person.2", all ? "Show fewer" : "Everyone") { if !all { Text("\(n)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) } }
            }
            .buttonStyle(.plain)
            .modifier(PickedRow(on: false))
            .accessibilityIdentifier("client-everyone-\(c.id)")
        }
    }

    /// its pages, in the laptop's order; another one goes after Board
    @ViewBuilder private func pages(of c: Client) -> some View {
        row(.requests(client: c.id, open: nil), on: isRequests(of: c), "client-requests-\(c.id)") {
            line("tray", "Requests") { if c.waitingOn > 0 { ClientCount(n: c.waitingOn, words: "to look at") } }
        }
        row(.updates(client: c.id), on: open == .updates(client: c.id), "client-updates-\(c.id)") { line("arrow.down.to.line", "Updates") { EmptyView() } }
        row(.access(client: c.id), on: open == .access(client: c.id), "client-access-\(c.id)") { access(c) }
        if c.hasBuilds {
            row(.builds(client: c.id, person: nil, open: nil), on: isBuilds(of: c, by: nil), "client-builds-\(c.id)") {
                line("terminal", "Builds") { if c.newBuilds > 0 { ClientCount(n: c.newBuilds, words: "new") } }
            }
        }
        if let b = c.board {
            row(.board(client: c.id, news: b.draft != nil), on: isBoard(of: c), "client-board-\(c.id)") {
                line("list.bullet", "Board", b.draft == nil ? nil : "News ready to send") { EmptyView() }
            }
        }
        if c.hasGoing {
            row(.going(client: c.id), on: open == .going(client: c.id), "client-going-\(c.id)") { line("gauge.with.needle", "How it's going") { EmptyView() } }
        }
    }

    /// On the iPhone an app's page is one of the stack's own path: its project opens on top of it, and a page added to the path over one
    /// pushed by an item is not safe (docs/ci-lessons.md, Dec 1 and 2).
    private func show(_ to: ClientPage) {
        if slim, case .overview(let c) = to, let pushPage { pushPage(.client(c)) } else { open = to }
    }

    private func row<L: View>(_ to: ClientPage, on: Bool, _ id: String, @ViewBuilder label: () -> L) -> some View {
        Button { show(to) } label: { label() }
            .buttonStyle(.plain)
            .modifier(PickedRow(on: !slim && on))
            .accessibilityIdentifier(id)
    }

    /// whose page is open here
    private func picked(in c: Client) -> String? {
        switch open {
        case .person(let id, let who)? where id == c.id: return who
        case .builds(let id, let who, _)? where id == c.id: return who
        default: return nil
        }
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

    private func head(_ c: Client, first: Bool) -> some View {
        HStack(spacing: 12) {
            ClientTile(client: c)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(c.fact).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 4)
        }
        .frame(minHeight: space.row2)
        // (air over an app sets it apart from the one before; the first has the box over it)
        .padding(.top, first ? 0 : space.partGap)
        .contentShape(Rectangle())
    }

    private func person(_ p: ClientPerson, of c: Client) -> some View {
        HStack(spacing: 12) {
            ClientFace(name: p.name, look: c.look)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(p.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    CoDeveloperMark(person: p)
                    Spacer(minLength: 4)
                    if let at = p.last?.date { Text(ClientWords.short(at)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ClientSaid(person: p).lineLimit(1)
                    Spacer(minLength: 4)
                    if p.toLook > 0 { ClientCount(n: p.toLook, words: p.toLookWords) }
                }
            }
        }
        .frame(minHeight: space.row2)
        .opacity(p.off ? 0.55 : 1)
        .contentShape(Rectangle())
    }

    private func access(_ c: Client) -> some View {
        let n = c.access.asks.count
        let failed = presses.failed(c.id).count
        let sub: String? = failed == 0 ? nil : failed == 1 ? "One change didn't go through" : "\(failed) changes didn't go through"
        return line(c.access.byCode ? "lock" : "link", c.access.title, sub) {
            if n > 0 { ClientCount(n: n, words: "asking to come in") }
        }
    }

    private func line<End: View>(_ icon: String, _ title: String, _ sub: String? = nil, @ViewBuilder end: () -> End) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.nx(.body)).foregroundStyle(Kit.ink)
                if let sub { Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 4)
            end()
        }
        .frame(minHeight: max(44, space.row))
        .contentShape(Rectangle())
    }
}

/// What stands beside an open page of Clients: its content alone (PagePanes scrolls it), for the pages that have one.
struct ClientPageSide: View {
    let page: ClientPage
    let going: ClientGoingState
    /// it lies over the page
    let over: Bool
    let go: (ClientPage) -> Void

    static func has(_ p: ClientPage) -> Bool {
        switch p {
        case .overview, .person, .going: return true
        default: return false
        }
    }

    var body: some View {
        switch page {
        case .overview(let c): ClientAppSide(client: c, show: go)
        case .going(let c): ClientGoingColumn(client: c, state: going, over: over, open: go)
        case .person(let c, let who): ClientPersonSide(client: c, person: who, show: go)
        default: EmptyView()
        }
    }
}

/// One page of Clients, beside the list or pushed.
struct ClientPageView: View {
    let page: ClientPage
    let pushed: Bool
    /// what the frame's page and side of How it's going share; nil on a page pushed from another
    var going: ClientGoingState?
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
        case .going(let c): ClientGoingView(client: c, pushed: pushed, shared: going, go: go)
        }
    }
}

/// The row whose page is open beside the list.
private struct PickedRow: ViewModifier {
    let on: Bool
    @Environment(\.space) private var space
    func body(content: Content) -> some View {
        // (the row has its height; the list's own air on top of it made the iPhone's rows half as tall again)
        content.listRowInsets(EdgeInsets(top: 0, leading: space.colPad, bottom: 0, trailing: space.colPad)).listRowBackground(on ? Kit.selected : Kit.page).listRowSeparator(.hidden).accessibilityAddTraits(on ? .isSelected : [])
    }
}
