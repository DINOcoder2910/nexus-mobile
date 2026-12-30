import NexusCore
import SwiftUI

/// An app's page, opened by its name in the list as on the laptop (Overview.tsx, redrawn Dec 28 2026): a version that is ready, what its
/// people asked for, and its people with the ones who need him first. Beside it (ClientAppSide), or under it on the iPhone: its updates,
/// how it runs, the next tasks of its project and its other pages. What is left to set up stays on the laptop.
struct ClientOverviewView: View {
    let client: String
    let pushed: Bool
    /// opens a page in its place (the iPad)
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.pageSide) private var side
    @State private var lib = ClientsLibrary.shared
    @State private var all = false
    /// a page over this one, where this one was pushed itself (the iPhone): Back is this page again
    @State private var over: ClientPage?
    private static let first = 8
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's own way: its name in the bar, and its parts as folds
    private var phone: Bool { Device.isPhone && across == .compact && pushed }

    var body: some View {
        ScrollView {
            if let c = lib.list?[client] {
                let facts = lib.apps[client]
                VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
                    head(c, ClientProject.of(c, in: store.snapshot), facts?.goal)
                    if let ready = c.ready { ClientReadyCard(client: c, ready: ready) }
                    requests(c, facts?.asks ?? [])
                    people(c)
                    if side.place == .under { ClientAppSide(client: client, show: show) }
                }
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, phone ? phoneEdge : space.colPad)
                .padding(.top, pushed ? 8 : space.colPad)
                .padding(.bottom, 80)
            } else {
                LoadingNote(what: "Reading this client", rows: 3).padding(space.colPad)
            }
        }
        .background(Kit.page)
        .task(id: lib.version) { await lib.loadApp(client, store) }
        .modifier(ClientBar(pushed: pushed, title: lib.list?[client]?.name ?? "", wordsId: "client-overview"))
        .navigationDestination(item: $over) { p in ClientPageView(page: p, pushed: true, go: { over = $0 }).id(p) }
    }

    private func show(_ p: ClientPage) {
        if pushed { over = p } else { go(p) }
    }

    // MARK: its name

    @ViewBuilder private func head(_ c: Client, _ project: Workstream?, _ goal: String?) -> some View {
        if phone {
            HStack(spacing: 14) {
                Text(goal ?? c.appName).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if let project {
                    PhoneNoteButton(title: "Project", id: "client-project-page", said: "Its project page") { WindowRouter.shared.live = .tab(project.id, .overview) }
                }
            }
            .frame(minHeight: 44)
        } else {
            wideHead(c, project, goal)
        }
    }

    private func wideHead(_ c: Client, _ project: Workstream?, _ goal: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                name(c, goal).frame(minWidth: 240, alignment: .leading)
                Spacer(minLength: 8)
                HStack(spacing: 8) { buttons(project) }.fixedSize()
            }
            VStack(alignment: .leading, spacing: 12) {
                name(c, goal)
                if project != nil || side.place == .button { HStack(spacing: 8) { buttons(project) } }
            }
        }
    }

    private func name(_ c: Client, _ goal: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.name).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            Text(goal ?? c.appName).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("client-overview")
    }

    @ViewBuilder private func buttons(_ project: Workstream?) -> some View {
        if let project {
            Button { WindowRouter.shared.live = .tab(project.id, .overview) } label: { Label("Its project page", systemImage: "folder").frame(minHeight: 30) }
                .softButton()
                .accessibilityIdentifier("client-project-page")
        }
        PageSideButton(name: "Updates and more", icon: "sidebar.right")
    }

    // MARK: what they asked for

    private func requests(_ c: Client, _ asks: [ClientRequest]) -> some View {
        ClientFold(name: "Requests", words: c.requestWords, id: "client-overview-requests", open: { show(.requests(client: c.id, open: nil)) }) {
            ForEach(asks) { r in
                if r.id != asks.first?.id { Kit.line.frame(height: 1) }
                Button { show(.requests(client: c.id, open: r.id)) } label: { ask(r) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("client-overview-ask-\(r.id)")
            }
        }
    }

    private func ask(_ r: ClientRequest) -> some View {
        let day: String = Clients.date(r.at).map { Clients.seenWords($0, now: Date()) } ?? ""
        let who: String = r.people.map(\.name).joined(separator: ", ")
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                Text([who, day].filter { !$0.isEmpty }.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(r.state.word).font(.nx(.subheadline)).foregroundStyle(r.state == .stuck ? Theme.soon : Kit.muted)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: space.row2)
        .contentShape(Rectangle())
    }

    // MARK: its people

    private func people(_ c: Client) -> some View {
        let order = c.inOrder
        let shown = all ? order : Array(order.prefix(Self.first))
        return ClientFold(name: "People", words: order.count > 1 ? "\(order.count)" : nil, id: "client-people") {
            if order.isEmpty {
                Text(c.access.byCode ? "Nobody here yet. Add people on your laptop." : "Nobody here yet. People show here once they sign in.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(shown) { p in
                if p.id != shown.first?.id { Kit.line.frame(height: 1) }
                Button { show(.person(client: c.id, person: p.id)) } label: { person(p, of: c) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("client-overview-person-\(p.id)")
            }
            if order.count > shown.count {
                Button { all = true } label: {
                    Text("Show all \(order.count)").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("client-overview-all")
            }
        }
    }

    private func person(_ p: ClientPerson, of c: Client) -> some View {
        let on = p.on(now: Date()), stands = c.standing(of: p)
        return HStack(spacing: 12) {
            ClientFace(name: p.name, look: c.look)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(p.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    CoDeveloperMark(person: p)
                    if !p.off, let waits = p.draftWords { Text(waits).font(.nx(.footnote)).foregroundStyle(p.claudeDraft ? Theme.claude : Kit.muted) }
                    if p.toLook > 0 { ClientCount(n: p.toLook, words: p.toLookWords) }
                }
                if !on.isEmpty { Text(on).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(stands.words).font(.nx(.subheadline)).foregroundStyle(stands.warn ? Theme.soon : Kit.muted).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
        }
        .frame(minHeight: space.row2)
        .opacity(p.off ? 0.55 : 1)
        .contentShape(Rectangle())
    }
}

/// A part of an app's page: its rows close together, the parts apart.
struct ClientPart<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading) }
}

/// A part with its name: on the iPhone it folds, with All (its page, where it has one) beside the name; elsewhere the name is the way to
/// its page, or only a name.
struct ClientFold<Content: View>: View {
    let name: String
    var words: String?
    let id: String
    var open: (() -> Void)?
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        if Device.isPhone && across == .compact {
            VStack(alignment: .leading, spacing: 0) {
                // (the first thing it says is what waits for him: the whole of it doesn't fit beside the name)
                PhoneFold(name, page: "client", id: name.lowercased().replacingOccurrences(of: " ", with: "-"), count: words?.components(separatedBy: ", ").first,
                          said: [name, words].compactMap { $0 }.joined(separator: ", ")) {
                    if let open { PhoneNoteButton(title: "All", id: id, said: "All \(name.lowercased())", press: open) }
                } content: {
                    VStack(alignment: .leading, spacing: 0) { content() }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
                }
            }
        } else {
            ClientPart {
                if let open {
                    ClientPartHead(name: name, words: words, id: id, open: open)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                        if let words { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                    }
                    .frame(minHeight: 32)
                }
                content()
            }
        }
    }
}

/// A part's name with where it stands, the whole of it a way to its page.
struct ClientPartHead: View {
    let name: String
    var words: String?
    let id: String
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                if let words { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading) }
                Spacer(minLength: 8)
                Text("All").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The page on the stack's own path (`Screen.client`, the iPhone), so that its project can open on top of it.
struct ClientOverviewPage: View {
    let client: String
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared

    var body: some View {
        Group {
            if let all = lib.list, all[client] == nil {
                EmptyNote(title: "This client isn't in the folder", detail: "It may have been taken out on the laptop.", icon: "questionmark.folder")
            } else {
                ClientOverviewView(client: client, pushed: true, go: { _ in })
            }
        }
        .task(id: store.snapshot.loadedAt) { await lib.load(store.folder) }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }
}
