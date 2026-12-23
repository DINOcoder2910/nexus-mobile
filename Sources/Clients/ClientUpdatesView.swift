import NexusCore
import SwiftUI

/// Every version of a client's app, the newest first: what is new in it, when it went, and who has it on each system.
struct ClientUpdatesView: View {
    let client: String
    let pushed: Bool
    @State private var lib = ClientsLibrary.shared

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : "Updates", sub: "Versions of \(c.appName)").bareRow()
                if c.updates.isEmpty {
                    EmptyNote(title: "No updates yet", detail: "Make one on your laptop.", icon: "arrow.down.to.line").bareRow()
                } else {
                    Section {
                        ForEach(ClientVersion.group(c.updates)) { v in row(v) }
                    } footer: {
                        Text("Make and send updates on your laptop.")
                    }
                }
            } else {
                LoadingNote(what: "Reading the updates", rows: 3).bareRow()
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .modifier(ClientBar(pushed: pushed, title: "Updates"))
    }

    private func row(_ v: ClientVersion) -> some View {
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
            ForEach(v.updates) { u in system(u) }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-version")
    }

    private func system(_ u: ClientUpdate) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: u.os == .macos ? "laptopcomputer" : "desktopcomputer").imageScale(.small).foregroundStyle(Kit.muted).frame(width: 22)
            Text(u.os?.word ?? u.system).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            Text(stands(u)).font(.nx(.subheadline)).foregroundStyle(u.why == nil ? Kit.muted : Theme.soon).multilineTextAlignment(.leading)
        }
    }

    private func stands(_ u: ClientUpdate) -> String {
        if u.withdrawn { return "Taken back" }
        if !u.hasNames.isEmpty { return "\(ClientWords.names(u.hasNames)) \(u.hasNames.count == 1 ? "has" : "have") it" }
        if u.byHand || u.state == .saved { return "Saved to give by hand" }
        if u.state == .waiting { return u.why ?? "Waiting to go" }
        return "Nobody has it yet"
    }
}
