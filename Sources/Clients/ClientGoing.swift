import NexusCore
import SwiftUI

/// Someone picked on How it's going: the hub's name for their Nexus, and theirs, to say while they are read.
struct ClientGoingPick: Hashable {
    var id: String
    var name: String
}

/// What the page (ClientGoingPage) and its side (ClientGoingSide, ClientGoingCard) share: everyone's reports, and who is picked. Whoever
/// holds the page holds one: ClientGoingView where the page stands by itself, or a frame that has the two in columns of its own.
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

    /// Asks the hub now and again each minute, for as long as the page shows (`.task`).
    func watch(_ client: String) async {
        if hub == nil, let old = ClientUse.keptEveryone() { hub = old; work(client) }
        while !Task.isCancelled {
            await ask(client)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func ask(_ client: String) async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        do {
            let got = try await ClientUse.everyone()
            guard !Task.isCancelled else { return }
            (hub, problem, again) = (got, nil, false)
            version += 1
            work(client)
        } catch {
            guard !Task.isCancelled else { return }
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

/// "How it's going" of the Community (the laptop's community/Health.tsx) as a page that stands by itself: how it runs for everyone, with who
/// needs a look and everyone at its side, or the one he picked. Where there is no room the side is behind People; on an iPhone the people
/// are under the page and each is a page of their own.
struct ClientGoingView: View {
    let client: String
    let pushed: Bool
    /// opens a page in this one's place (the iPad)
    let go: (ClientPage) -> Void

    @State private var state = ClientGoingState()
    @State private var panes = PanesState()
    /// on the iPhone a chat comes over this page, so Back is this page again
    @State private var over: ClientPage?
    @Environment(\.horizontalSizeClass) private var size

    private var slim: Bool { Device.isPhone || size == .compact }

    private var people: ClientGoingPage.People {
        if slim { return .under }
        return panes.restHidden ? .behind({ panes.showRest = true }) : .beside
    }

    var body: some View {
        Panes(picked: $state.picked, state: $panes) {
            ClientGoingPage(client: client, state: state, pushed: pushed, people: people, open: show)
        } side: { who in
            ClientGoingCard(client: client, who: who, state: state, open: show)
        } rest: {
            ScrollView {
                ClientGoingSide(client: client, state: state, pick: { panes.showRest = false; state.pick($0) }, open: { panes.showRest = false; show($0) })
                    .padding(.top, 16).padding(.bottom, 72)
            }
        }
        .navigationDestination(item: $over) { p in ClientPageView(page: p, pushed: true, go: { over = $0 }).id(p) }
    }

    private func show(_ p: ClientPage) {
        if pushed { over = p } else { go(p) }
    }
}
