import NexusCore
import SwiftUI

/// A finished version that waits for his Send (the laptop's ReadyCard): what it is and what is new in it, or that one is being made or
/// couldn't be. Its button opens the sheet that says who gets what, and nothing goes before his press there and Face ID; a device that isn't
/// paired says how to pair. On the app's page and on Updates.
struct ClientReadyCard: View {
    let client: Client
    let ready: ClientReady
    @State private var presses = ClientPresses.shared
    @State private var sending: ClientReady.Build?
    /// the iPhone's card says how much changed, and what only when asked
    @State private var tells = false
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }

    static func shows(_ c: Client, _ r: ClientReady) -> Bool {
        r.waiting(at: c) != nil || r.makingSince != nil || r.problem != nil || !ClientPresses.shared.failed(c.id, [.update]).isEmpty
    }

    var body: some View {
        let w = ready.waiting(at: client)
        if Self.shows(client, ready) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(presses.failed(client.id, [.update])) { PressFailedRow(press: $0) }
                if let w { card(w) }
                if let since = ready.makingSince {
                    let os = ClientReady.words(ready.makingFor)
                    note("clock", "A new version is being made\(os.isEmpty ? "" : " for \(os)"). Started \(made(since)).", "client-ready-making")
                } else if let problem = ready.problem {
                    ProblemNote(what: problem, id: "client-ready-problem")
                }
            }
            .sheet(item: $sending) { b in ClientSendUpdateSheet(client: client, build: b) }
        }
    }

    private func card(_ w: ClientReady.Waiting) -> some View {
        let b = w.build
        let day: String = b.date.map { "Made \(made($0)), for " } ?? "For "
        return VStack(alignment: .leading, spacing: phone ? 6 : 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(client.appName) \(client.versionName(b.version)) is ready").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("client-ready-title")
                Text(day + ClientReady.words(b.systems)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if !b.title.isEmpty || !b.note.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    if !b.title.isEmpty { Text(b.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink) }
                    if !phone { ClientNoteView(note: ClientNote(b.note)).padding(.top, 2) }
                }
            }
            if !w.went.isEmpty { note("checkmark", "The \(ClientReady.words(w.went)) one went. The \(ClientReady.words(w.rest)) one is left.", "client-ready-half") }
            if phone { phoneFoot(w, ClientNote(b.note)) } else { act(w) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16).padding(.vertical, phone ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-ready")
    }

    @ViewBuilder private func act(_ w: ClientReady.Waiting) -> some View {
        if let held = presses.holding([.update], w.build.version, client) {
            PressWaits(press: held)
        } else if presses.paired {
            PressButton(client.lastPeople.isEmpty ? "Send…" : "Send to \(client.to(client.lastPeople))…", .main, icon: "arrow.up", id: "client-ready-send") { sending = w.left }
                .disabled(presses.busy)
        } else {
            PressPairHere(client: client.id, words: phone ? nil : pairWords)
        }
    }

    private var pairWords: String { "This \(Device.name) can send it once it is paired with your laptop." }

    /// The button with "1 changed, 1 fixed" beside it (under it where they don't fit), and what those are once it is pressed.
    @ViewBuilder private func phoneFoot(_ w: ClientReady.Waiting, _ note: ClientNote) -> some View {
        let waits: Bool = presses.holding([.update], w.build.version, client) != nil
        if note.isEmpty {
            act(w)
        } else if waits {
            act(w)
            tellLine(note)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { act(w).fixedSize(); Spacer(minLength: 0); tellLine(note).fixedSize() }
                VStack(alignment: .leading, spacing: 2) { act(w); tellLine(note) }
            }
        }
        if !presses.paired && (tells || note.isEmpty) { Text(pairWords).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        if tells { ClientNoteView(note: note).padding(.bottom, 4) }
    }

    private func tellLine(_ note: ClientNote) -> some View {
        Button { withAnimation(Kit.snap) { tells.toggle() } } label: {
            HStack(spacing: 8) {
                Text(note.counts).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                FoldChevron(open: tells)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("What is new in this version")
        .accessibilityValue(tells ? "Open" : "Closed")
        .accessibilityIdentifier("client-ready-note")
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
