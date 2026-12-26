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
    @State private var sending: ClientReady.Build?
    @State private var offering: ClientUpdate?

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : "Updates", sub: "Versions of \(c.appName)").bareRow()
                let failed = presses.failed(client, [.update, .offer, .stop])
                if !failed.isEmpty { Section("Didn't go through") { ForEach(failed) { PressFailedRow(press: $0) } } }
                if let r = c.ready, !r.isEmpty { waiting(r, c) }
                if c.updates.isEmpty {
                    if c.ready?.isEmpty ?? true {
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
        .sheet(item: $sending) { b in if let c = lib.list?[client] { ClientSendUpdateSheet(client: c, build: b) } }
        .sheet(item: $offering) { u in if let c = lib.list?[client] { ClientOfferSheet(client: c, update: u) } }
    }

    // MARK: ready on the laptop

    private func waiting(_ r: ClientReady, _ c: Client) -> some View {
        Section("Ready to send") {
            ForEach(r.builds) { b in build(b, c) }
            if let m = r.making { Text(making(m)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-ready-making") }
            if let why = r.problem {
                Label(why, systemImage: "exclamationmark.triangle").font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("client-ready-problem")
            }
        }
    }

    private func making(_ m: ClientReady.Making) -> String {
        let what: String = m.version.isEmpty ? "A new version" : m.version
        let os: String = m.os.map { " for \($0.word)" } ?? ""
        return "\(what)\(os) is being made" + (m.date.map { ", since \(ClientWords.when($0))" } ?? "")
    }

    private func build(_ b: ClientReady.Build, _ c: Client) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(b.version).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Text("For \(b.systems)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 8)
                    if let d = b.date { Text("Made \(ClientWords.when(d))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                if !b.title.isEmpty { Text(b.title).font(.nx(.body)).foregroundStyle(Kit.ink) }
                if !b.note.isEmpty { Text(b.note).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("client-ready")
            if let held = presses.holding([.update], b.version, c) {
                PressWaits(press: held)
            } else if presses.paired {
                PressButton("Send…", .main, icon: "arrow.up", id: "client-ready-send") { sending = b }
            } else {
                PressPairHere(client: client, words: "Send it from your laptop.")
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: the ones that went

    private func row(_ v: ClientVersion, _ c: Client) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(v.version).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    if let d = v.date { Text(ClientWords.when(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                if !v.title.isEmpty { Text(v.title).font(.nx(.body)).foregroundStyle(Kit.ink) }
                if !v.note.isEmpty { Text(v.note).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("client-version")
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
        _ = await presses.ask(.stop(version: u.version, os), "Stop offering \(u.version) for \(os.word)", seen: ClientPressed.seen(.stop, u.id, c), client: client, store)
    }

    private func again(_ u: ClientUpdate, _ os: ClientOS, _ c: Client) async {
        guard let sha = u.sha256 else { return }
        // (not to someone who is off the app since: the laptop takes none of it then)
        let who = u.people.filter { p in p == "*" || p == Client.beta || c.reachable.contains { $0.id == p } }
        let act = ClientPress.Act.offer(version: u.version, os, sha256: sha, who: who)
        _ = await presses.ask(act, "Offer \(u.version) for \(os.word) again to \(c.to(who))", seen: ClientPressed.seen(.offer, u.id, c), client: client, store)
    }

    private func stands(_ u: ClientUpdate) -> String {
        if u.withdrawn { return "Taken back" }
        if !u.hasNames.isEmpty { return "\(ClientWords.names(u.hasNames)) \(u.hasNames.count == 1 ? "has" : "have") it" }
        if u.byHand || u.state == .saved { return "Saved to give by hand" }
        if u.state == .waiting { return u.why ?? "Waiting to go" }
        return "Nobody has it yet"
    }
}
