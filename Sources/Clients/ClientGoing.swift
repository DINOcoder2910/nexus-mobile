import NexusCore
import SwiftUI

/// Someone picked on How it's going: the hub's name for their Nexus, and theirs, to say while they are read.
struct ClientGoingPick: Hashable {
    var id: String
    var name: String
}

/// What the page (ClientGoingPage) and its side (ClientGoingColumn) share: everyone's reports, and who is picked. Clients' frame
/// (ClientsView) holds the one its columns share; a page pushed from another page has its own.
@MainActor
@Observable
final class ClientGoingState {
    var picked: ClientGoingPick?
    /// actions instead of screens, under What they use
    var actions = false
    private(set) var going: ClientGoing?
    private(set) var problem: String?
    /// asking once more can help
    private(set) var again = false
    private(set) var asking = false
    /// goes up with every answer, so an open card is read again too
    private(set) var version = 0
    @ObservationIgnored private var hub: JSONValue?
    /// which showing of the page asks: what an earlier one still waits for no longer counts
    @ObservationIgnored private var turn = 0

    /// Asks the hub now and again each minute, for as long as the page shows (`.task`).
    func watch(_ client: String) async {
        turn += 1
        asking = false
        if hub == nil { hub = ClientUse.keptEveryone() }
        work(client)
        while !Task.isCancelled {
            await ask(client)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func ask(_ client: String) async {
        guard !asking else { return }
        asking = true
        let mine = turn
        defer { if mine == turn { asking = false } }
        do {
            let got = try await ClientUse.everyone()
            guard !Task.isCancelled, mine == turn else { return }
            (hub, problem, again) = (got, nil, false)
            version += 1
            work(client)
        } catch {
            guard !Task.isCancelled, mine == turn else { return }
            (problem, again) = ClientUse.said(error)
        }
    }

    /// Worked out again from what the hub said: the client's people may have changed.
    func work(_ client: String) {
        guard let hub else { return }
        going = ClientGoing(hub: hub, client: ClientsLibrary.shared.list?[client], today: Days.today())
    }

    func pick(_ p: ClientGoing.Person) { picked = ClientGoingPick(id: p.id, name: p.name) }
}

/// "How it's going" of the Community (the laptop's community/Health.tsx): how it runs for everyone. In Clients' frame who needs a look and
/// everyone, or the one he picked, are its side (ClientGoingColumn): beside it, or behind People. On an iPhone, and pushed from another
/// page, the people are under the page and each is a page of their own.
struct ClientGoingView: View {
    let client: String
    let pushed: Bool
    /// what Clients' frame holds; nil: the page keeps its own
    var shared: ClientGoingState?
    /// opens a page in this one's place (the iPad)
    let go: (ClientPage) -> Void

    @State private var own = ClientGoingState()
    /// on the iPhone a chat comes over this page, so Back is this page again
    @State private var over: ClientPage?
    @Environment(\.pageSide) private var side

    private var state: ClientGoingState { shared ?? own }

    private var people: ClientGoingPage.People {
        switch side.place {
        case .beside: return .beside
        case .button: return .behind(side.toggle)
        case .under: return .under
        }
    }

    var body: some View {
        ClientGoingPage(client: client, state: state, pushed: pushed, people: people, open: show)
            .navigationDestination(item: Binding(get: { pushed ? state.picked : nil }, set: { if pushed { state.picked = $0 } })) { who in
                ClientGoingCard(client: client, who: who, state: state, open: show).id(who)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Kit.page)
                    .environment(\.detailPushed, true)
            }
            .navigationDestination(item: $over) { p in ClientPageView(page: p, pushed: true, go: { over = $0 }).id(p) }
    }

    private func show(_ p: ClientPage) {
        if pushed { over = p } else { go(p) }
    }
}
