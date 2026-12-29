import NexusCore
import SwiftUI

/// Beside a person's chat (the laptop's Computers.tsx): their computers, a sentence each, the newest things they asked for, and what they
/// use most, which opens when they use it and how they get on with a course he gave them (ClientActivityView). Where there is a board,
/// whether they get beta updates and what they voted for. Its content alone: PagePanes scrolls it, or ClientPersonSheet.
struct ClientPersonSide: View {
    let client: String
    let person: String
    let show: (ClientPage) -> Void

    private struct Read: Sendable {
        var page: ClientPersonPage?
        var asked: [ClientRequest] = []
    }

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var lib = ClientsLibrary.shared
    @State private var read: Read?
    /// what the G14 said of their use; nil while it is asked
    @State private var use: ClientUse.Answer?
    @State private var tries = 0
    @State private var activity = false

    var body: some View {
        VStack(alignment: .leading, spacing: space.partGap) {
            if let page = read?.page {
                computers(page)
                if let asked = read?.asked, !asked.isEmpty { requests(asked) }
                if page.hasActivity { uses(page) }
                if let b = page.client.board { testing(b, page) }
            } else if read == nil {
                LoadingNote(what: "Reading their computers", rows: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: lib.version) { await load() }
        .task(id: "\(read?.page?.sharesUse == true)/\(tries)") { await ask() }
        // (what it found while it was open is asked for again here, when the G14 was away before)
        .sheet(isPresented: $activity, onDismiss: { if use?.problem != nil { tries += 1 } }) {
            if let page = read?.page { ClientActivitySheet(page: page, known: use) }
        }
    }

    private func load() async {
        let data = store.folder, (c, p) = (client, person)
        let got = await Task.detached(priority: .userInitiated) {
            Read(page: Clients.person(p, of: c, in: data), asked: Clients.requests(of: c, in: data)?.asked(by: p) ?? [])
        }.value
        if !Task.isCancelled { read = got }
    }

    private func ask() async {
        guard let page = read?.page, page.sharesUse else { return }
        let got = await ClientUse.ask(page)
        if !Task.isCancelled { use = got }
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: their computers

    private func computers(_ page: ClientPersonPage) -> some View {
        let all = page.computerLines()
        return VStack(alignment: .leading, spacing: 10) {
            title("\(page.person.name)'s computers")
            if all.isEmpty {
                Text("No computer yet. \(page.client.appName) shows here the first time \(page.person.name) opens it.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("client-no-computer")
            }
            ForEach(all) { c in computer(c, page.client) }
        }
    }

    private func computer(_ c: ClientComputerLine, _ client: Client) -> some View {
        ClientVersionButton(client: client, versions: c.versions, id: "client-computer") {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: c.os == .macos ? "laptopcomputer" : "desktopcomputer").foregroundStyle(Kit.muted).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.nx(.body)).foregroundStyle(Kit.ink)
                    Text(c.seen).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    // (amber only for an install that failed)
                    (Text(c.state).foregroundStyle(c.warn ? Theme.soon : Kit.ink) + Text(" " + c.runs).foregroundStyle(Kit.muted))
                        .font(.nx(.subheadline)).padding(.top, 2)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: what they asked for

    private func requests(_ asked: [ClientRequest]) -> some View {
        ClientPart {
            ClientPartHead(name: "Asked for", id: "client-person-asked") { show(.requests(client: client, open: nil)) }
            ForEach(asked) { r in
                if r.id != asked.first?.id { Kit.line.frame(height: 1) }
                Button { show(.requests(client: client, open: r.id)) } label: { ask(r) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("client-person-ask")
            }
        }
    }

    private func ask(_ r: ClientRequest) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                if let at = Clients.date(r.at) { Text(Clients.seenWords(at, now: Date())).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(r.stands).font(.nx(.footnote)).foregroundStyle(r.state == .stuck ? Theme.soon : Kit.muted).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: space.row2)
        .contentShape(Rectangle())
    }

    // MARK: what they use

    private static let mostUsed = 5

    @ViewBuilder private func uses(_ page: ClientPersonPage) -> some View {
        let all = ClientActivity(hub: use?.use, courses: page.courses)
        let places = use?.use == nil ? [] : ClientActivityLook(all).places
        ClientPart {
            ClientPartHead(name: page.sharesUse ? "What they use most" : "Their course", id: "client-person-use") { activity = true }
            if page.sharesUse, use == nil {
                Text("Asking your G14").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 6)
            } else if let problem = use?.problem, places.isEmpty {
                Text(problem).font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 6)
            } else if page.sharesUse, places.isEmpty {
                Text(all.days.isEmpty || use?.use == nil ? "Not known yet" : "Nothing in the last 14 days").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 6)
            }
            ForEach(places.prefix(Self.mostUsed)) { u in used(u.name, u.amount) }
            ForEach(page.courses) { c in used(c.name, "\(c.topicsDone) of \(c.topicsTotal) topics done") }
        }
    }

    private func used(_ name: String, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            Spacer(minLength: 8)
            Text(words).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-person-used")
    }

    // MARK: the board

    private static let mostVotes = 3

    /// where there is a board: whether they get beta updates, and what they voted for
    private func testing(_ b: ClientBoard, _ page: ClientPersonPage) -> some View {
        let voted: [ClientAsk] = b.voted(by: page.person.id)
        let first: String = page.person.name.split(separator: " ").first.map { String($0) } ?? page.person.name
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Testing").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if b.beta.contains(page.person.id) {
                    Chip(text: "Beta updates", color: Theme.accent).accessibilityIdentifier("client-person-beta")
                }
            }
            Text(voted.isEmpty ? "No votes on the board yet." : "\(first) voted for").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            ForEach(voted.prefix(Self.mostVotes)) { a in
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    Text(a.state.word).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-person-vote")
            }
            if voted.count > Self.mostVotes { Text("and \(voted.count - Self.mostVotes) more").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What stands beside the chat, over it (the iPhone, or a chat opened from another page).
struct ClientPersonSheet: View {
    let client: String
    let person: String
    let name: String
    let show: (ClientPage) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { ClientPersonSide(client: client, person: person, show: show).padding(20) }
                .background(Kit.page)
                .navigationTitle(name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-computers-done") }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// When they use it, their sittings and their lessons: a page to read, so the whole sheet.
private struct ClientActivitySheet: View {
    let page: ClientPersonPage
    let known: ClientUse.Answer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { ClientActivityView(page: page, known: known).padding(20) }
                .background(Kit.page)
                .navigationTitle(page.person.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-activity-done") }
                }
        }
        .presentationDetents([.large])
    }
}
