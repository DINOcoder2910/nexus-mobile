import NexusCore
import SwiftUI

/// The side of How it's going in Clients' frame: who needs a look and everyone, or the one he picked. Its content alone (PagePanes scrolls it).
struct ClientGoingColumn: View {
    let client: String
    let state: ClientGoingState
    /// it lies over the page, so Esc closes the whole side
    let over: Bool
    let open: (ClientPage) -> Void

    var body: some View {
        if let who = state.picked {
            ClientGoingCard(client: client, who: who, state: state, over: over, open: open).id(who)
        } else {
            ClientGoingSide(client: client, state: state, pick: { state.pick($0) }, open: open)
        }
    }
}

/// Beside How it's going while nobody is picked: who needs a look (errors first, then who hasn't opened it for long), then everyone. It
/// scrolls with whatever holds it. A chat opens as it is; nothing is sent from here.
struct ClientGoingSide: View {
    let client: String
    let state: ClientGoingState
    let pick: (ClientGoing.Person) -> Void
    let open: (ClientPage) -> Void

    /// more than this many need a look: the rest under one press
    private static let first = 5
    @State private var more = false
    @Environment(\.space) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: space.partGap + 6) {
            if let g = state.going, !g.people.isEmpty {
                if !g.needs.isEmpty {
                    part("Needs a look", g.needs.count, id: "client-going-needs") {
                        ForEach(more ? g.needs : Array(g.needs.prefix(Self.first))) { p in
                            HStack(spacing: 8) {
                                row(p, p.need ?? "", end: nil).accessibilityIdentifier("client-going-need")
                                if let chat = p.chat {
                                    let word = p.errors > 0 ? "Open" : "Write"
                                    Button(word) { open(.person(client: client, person: chat)) }
                                        .buttonStyle(.kit)
                                        .accessibilityLabel("\(word), \(p.name)'s chat")
                                        .accessibilityIdentifier("client-going-need-open")
                                }
                            }
                        }
                        if g.needs.count > Self.first && !more {
                            Button("\(g.needs.count - Self.first) more") { more = true }
                                .buttonStyle(KitButtonStyle(kind: .plain, small: true)).frame(minHeight: 44)
                                .accessibilityIdentifier("client-going-needs-more")
                        }
                    }
                }
                part("Everyone", g.people.count, id: "client-going-everyone") {
                    ForEach(g.people) { p in row(p, p.uses, end: p.last).accessibilityIdentifier("client-going-someone") }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func part<Content: View>(_ name: String, _ count: Int, id: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text("\(count)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
            content()
        }
    }

    private func row(_ p: ClientGoing.Person, _ words: String, end: String?) -> some View {
        Button { pick(p) } label: {
            HStack(spacing: 12) {
                if let look = ClientsLibrary.shared.list?[client]?.look { ClientFace(name: p.name, look: look) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let end { Text(end).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize() }
            }
            .padding(.vertical, 6)
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The one he picked: their account, minutes a day, their screens, errors, computer and settings, with their chat when
/// they have one. In the side it is content alone, with a way back to everyone; on a page of its own it is a Detail.
struct ClientGoingCard: View {
    let client: String
    let who: ClientGoingPick
    let state: ClientGoingState
    var over = false
    let open: (ClientPage) -> Void

    @State private var person: ClientGoingPerson?
    @State private var problem: String?
    @State private var again = false
    @State private var tries = 0
    /// on a page of its own the chat comes over it, so Back is this person again
    @State private var next: ClientPage?
    @Environment(\.detailPushed) private var pushed
    @Environment(\.space) private var space

    private struct Ask: Hashable { var version: Int, tries: Int }
    private var chat: String? { state.going?.people.first { $0.id == who.id }?.chat }

    var body: some View {
        card
            .task(id: Ask(version: state.version, tries: tries)) { await read() }
            .navigationDestination(item: $next) { p in ClientPageView(page: p, pushed: true, go: { next = $0 }).id(p) }
    }

    @ViewBuilder private var card: some View {
        if !pushed {
            beside
        } else if let chat {
            Detail(who.name, id: who, onClose: close) { content } head: { tag } foot: { chatButton { next = .person(client: client, person: chat) } }
        } else {
            Detail(who.name, id: who, onClose: close) { content } head: { tag }
        }
    }

    private var beside: some View {
        VStack(alignment: .leading, spacing: space.partGap) {
            VStack(alignment: .leading, spacing: 8) {
                Button(action: close) { Label("Everyone", systemImage: "chevron.left").frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .hoverEffect()
                    .keyboardShortcut(over ? nil : KeyboardShortcut.cancelAction)
                    .accessibilityIdentifier("client-going-back")
                VStack(alignment: .leading, spacing: 2) {
                    Text(who.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("detail-title")
                    if person?.tag.isEmpty == false { tag }
                }
                if let chat { chatButton { open(.person(client: client, person: chat)) }.padding(.top, 4) }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chatButton(_ press: @escaping () -> Void) -> some View {
        Button(action: press) { Label("Open the chat", systemImage: "bubble.left") }
            .buttonStyle(.kitPrimary)
            .accessibilityIdentifier("client-going-chat")
    }

    private var tag: some View { Text(person?.tag ?? "").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
    private func close() { state.picked = nil }

    private func read() async {
        do {
            let got = ClientGoingPerson(hub: try await ClientUse.one(who.id), about: ClientsLibrary.shared.list?[client]?.about ?? ClientVersions(), when: ClientWords.when)
            guard !Task.isCancelled else { return }
            (person, problem) = (got, nil)
        } catch {
            guard !Task.isCancelled else { return }
            let why = ClientUse.said(error)
            (problem, again) = (why.problem, why.again)
        }
    }

    @ViewBuilder private var content: some View {
        if let problem {
            ProblemNote(what: problem, id: "client-going-card-problem", action: again ? { tries += 1 } : nil)
        }
        if let p = person {
            facts(p.account).accessibilityIdentifier("client-going-account")
            if !p.days.isEmpty { DetailPart("Minutes a day") { minutes(p.days) } }
            DetailPart("Their screens, minutes in 30 days") { ClientGoingBars(bars: p.screens) }
            if !p.errors.isEmpty {
                DetailPart("Errors") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(p.errors) { e in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.words).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                                Text("\(e.at) · \(e.version)").font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("client-going-error")
                        }
                    }
                }
            }
            DetailPart("Their computer and settings") { facts(p.computer).padding(.top, 4) }
        } else if problem == nil {
            LoadingNote(what: "Asking your G14", rows: 4)
        }
    }

    private func facts(_ all: [ClientGoing.Fact]) -> DetailFacts { DetailFacts(all.map { DetailFact($0.name, $0.value) }) }

    private func minutes(_ days: [ClientGoingPerson.Minutes]) -> some View {
        GeometryReader { r in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { d in
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Theme.accent.opacity(0.8))
                        .frame(height: max(2, r.size.height * d.share))
                        .frame(maxWidth: 24)
                        .accessibilityElement()
                        .accessibilityLabel(d.words)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(height: 64)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-going-minutes")
    }
}
