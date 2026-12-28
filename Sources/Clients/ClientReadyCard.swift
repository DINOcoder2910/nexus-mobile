import NexusCore
import SwiftUI

/// A finished version that waits for his Send (the laptop's ReadyCard): what it is and what is new in it, or that one is being made or
/// couldn't be. The app has no press that sends a version (ClientPress.Act holds them all), so the card says where it goes from.
struct ClientReadyCard: View {
    let client: Client
    let ready: ClientReady

    var body: some View {
        let w = ready.waiting(at: client)
        if w != nil || ready.makingSince != nil || ready.problem != nil {
            VStack(alignment: .leading, spacing: 10) {
                if let w { card(w) }
                if let since = ready.makingSince {
                    let os = ClientReady.words(ready.makingFor)
                    note("clock", "A new version is being made\(os.isEmpty ? "" : " for \(os)"). Started \(made(since)).", "client-ready-making")
                } else if let problem = ready.problem {
                    ProblemNote(what: problem, id: "client-ready-problem")
                }
            }
        }
    }

    private func card(_ w: ClientReady.Waiting) -> some View {
        let b = w.build
        let day: String = b.date.map { "Made \(made($0)), for " } ?? "For "
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(client.appName) \(b.version) is ready").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("client-ready-title")
                Text(day + ClientReady.words(b.systems)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if !b.title.isEmpty || !b.note.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    if !b.title.isEmpty { Text(b.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink) }
                    if !b.note.isEmpty { Text(b.note).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                }
            }
            if !w.went.isEmpty { note("checkmark", "The \(ClientReady.words(w.went)) one went. The \(ClientReady.words(w.rest)) one is left.", "client-ready-half") }
            note("laptopcomputer", "Send it from your laptop.", "client-ready-where")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-ready")
    }

    /// "today at 7:30am", "8 min ago"
    private func made(_ d: Date) -> String {
        let w = Clients.seenWords(d, now: Date())
        return w.hasSuffix("am") || w.hasSuffix("pm") ? "today at \(w)" : w
    }

    private func note(_ icon: String, _ words: String, _ id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityHidden(true)
            Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier(id)
        }
    }
}
