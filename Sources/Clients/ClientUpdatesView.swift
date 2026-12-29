import NexusCore
import SwiftUI

/// Every version of a client's app, the newest first: what is new in it, when it went, and who has it on each system. On top what lies
/// ready on the laptop, which a paired device can send; one that went out can be offered to more people, or stopped.
struct ClientUpdatesView: View {
    let client: String
    let pushed: Bool
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var presses = ClientPresses.shared
    @State private var offering: ClientUpdate?

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : "Updates", sub: "Versions of \(c.appName)").bareRow()
                let failed = presses.failed(client, [.offer, .stop])
                if !failed.isEmpty { Section("Didn't go through") { ForEach(failed) { PressFailedRow(press: $0) } } }
                if let r = c.ready, ClientReadyCard.shows(c, r) { ClientReadyCard(client: c, ready: r).bareRow() }
                if c.updates.isEmpty {
                    if !(c.ready.map { ClientReadyCard.shows(c, $0) } ?? false) {
                        EmptyNote(title: "No updates yet", detail: presses.paired ? "A version made on your laptop shows here, ready to send." : "Make one on your laptop.", icon: "arrow.down.to.line").bareRow()
                    }
                } else {
                    Section {
                        ForEach(ClientVersion.group(c.updates)) { v in row(v, c) }
                    } header: {
                        Text("Sent")
                    } footer: {
                        Text(presses.paired ? "Versions are made on your laptop." : "Make and send updates on your laptop.")
                    }
                }
            } else {
                LoadingNote(what: "Reading the updates", rows: 3).bareRow()
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .modifier(ClientBar(pushed: pushed, title: "Updates"))
        .sheet(item: $offering) { u in if let c = lib.list?[client] { ClientOfferSheet(client: c, update: u) } }
    }

    // MARK: the ones that went

    private func row(_ v: ClientVersion, _ c: Client) -> some View {
        let built = c.about.built(v.version)
        return VStack(alignment: .leading, spacing: 10) {
            ClientVersionButton(client: c, versions: [v.version], id: "client-version") {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Version \(c.versionName(v.version))").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 8)
                        if let d = v.date { Text(ClientWords.when(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                    if !v.title.isEmpty { Text(v.title).font(.nx(.body)).foregroundStyle(Kit.ink) }
                }
                .accessibilityElement(children: .combine)
            }
            ClientNoteView(note: ClientNote(v.note))
            if !built.isEmpty {
                Fold(title: "Built into it", icon: "shippingbox", id: "client-version-built-\(v.version)") { ClientBuiltList(built: built).padding(.leading, 38) }
            }
            ForEach(v.updates) { u in system(u, c) }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private func system(_ u: ClientUpdate, _ c: Client) -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: u.os == .macos ? "laptopcomputer" : "desktopcomputer").imageScale(.small).foregroundStyle(Kit.muted).frame(width: 22)
                Text(u.os?.word ?? u.system).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                Text(stands(u)).font(.nx(.subheadline)).foregroundStyle(u.why == nil ? Kit.muted : Theme.soon).multilineTextAlignment(.leading)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if presses.paired, let os = u.os, !u.byHand, u.state != .saved, presses.holding([.offer, .stop], u.id, c) == nil { choices(u, os, c) }
        }
        if let held = presses.holding([.offer, .stop], u.id, c) { PressWaits(press: held) }
    }

    @ViewBuilder private func choices(_ u: ClientUpdate, _ os: ClientOS, _ c: Client) -> some View {
        let known: Bool = u.sha256 != nil
        if u.withdrawn {
            // (one stopped before it went out is sent again on the laptop)
            if known && u.sentAt != nil { PressButton("Offer again", id: "client-offer-again-\(os.rawValue)") { Task { await again(u, os, c) } } }
        } else {
            PressMore(id: "client-version-more-\(os.rawValue)") {
                if known && !u.people.contains("*") { Button("Offer to more people…") { offering = u }.accessibilityIdentifier("client-offer") }
                Button("Stop offering", role: .destructive) { Task { await stop(u, os, c) } }.accessibilityIdentifier("client-stop")
            }
        }
    }

    private func stop(_ u: ClientUpdate, _ os: ClientOS, _ c: Client) async {
        _ = await presses.ask(.stop(version: u.version, os), "Stop offering \(c.versionName(u.version)) for \(os.word)", seen: ClientPressed.seen(.stop, u.id, c), client: client, store)
    }

    private func again(_ u: ClientUpdate, _ os: ClientOS, _ c: Client) async {
        guard let sha = u.sha256 else { return }
        // (not to someone who is off the app since: the laptop takes none of it then)
        let who = u.people.filter { p in p == "*" || p == Client.beta || c.reachable.contains { $0.id == p } }
        let act = ClientPress.Act.offer(version: u.version, os, sha256: sha, who: who)
        _ = await presses.ask(act, "Offer \(c.versionName(u.version)) for \(os.word) again to \(c.to(who))", seen: ClientPressed.seen(.offer, u.id, c), client: client, store)
    }

    private func stands(_ u: ClientUpdate) -> String {
        if u.withdrawn { return "Taken back" }
        if !u.hasNames.isEmpty { return "\(ClientWords.names(u.hasNames)) \(u.hasNames.count == 1 ? "has" : "have") it" }
        if u.byHand || u.state == .saved { return "Saved to give by hand" }
        if u.state == .waiting { return u.why ?? "Waiting to go" }
        return "Nobody has it yet"
    }
}
