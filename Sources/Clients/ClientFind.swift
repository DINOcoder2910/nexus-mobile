import NexusCore
import SwiftUI

/// What he looks for in Clients, and the messages found (the laptop's Find; the rules: NexusCore ClientsFind). An answer counts only for
/// the words that stand in the box when it comes.
@MainActor
@Observable
final class ClientFindState {
    var text = ""
    /// goes up when he picks what was found: the box lets the keyboard go
    var picks = 0
    private var found: (words: String, hits: [ClientHit])?

    /// "" while he looks for nothing
    var words: String { Clients.findWords(text) }
    /// nil: under two letters, or still looking
    var hits: [ClientHit]? { found?.words == words && words.count >= 2 ? found?.hits : nil }

    /// Looks through every chat once he stops typing (`.task(id:)` ends the one before).
    func look(in data: URL) async {
        let w = words
        guard w.count >= 2 else { found = nil; return }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let reading = Task.detached(priority: .userInitiated) { Clients.find(w, in: data) }
        let got = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        guard !Task.isCancelled, w == words else { return }
        found = (w, got)
    }
}

/// The box over the list.
struct ClientFindBox: View {
    @Bindable var find: ClientFindState
    @FocusState private var typing: Bool
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted).accessibilityHidden(true)
            TextField("Find a person or message", text: $find.text)
                .font(.nx(.body)).foregroundStyle(Kit.ink)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search)
                .focused($typing)
                .onChange(of: find.picks) { typing = false }
                .onKeyPress(.escape) { if find.text.isEmpty { typing = false } else { find.text = "" }; return .handled }
                .accessibilityIdentifier("clients-find")
            if !find.text.isEmpty {
                Button { find.text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .accessibilityIdentifier("clients-find-clear")
                .padding(.trailing, -12)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Kit.selected, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 8)
    }
}

/// A message found: whose chat, when, and the words around what he looks for.
struct ClientHitRow: View {
    let hit: ClientHit
    let name: String
    let words: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 4)
                if let at = hit.date { Text(ClientWords.short(at)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            (Text(hit.from == .me ? "You: " : "") + BoardSearchView.highlighted(hit.text, words: [words]))
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
