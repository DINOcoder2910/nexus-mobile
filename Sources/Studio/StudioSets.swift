import NexusCore
import SwiftUI

/// "Launch films and ads" on Studio's page: each set with a picture, its name and what waits, what he asked for and isn't here yet, and
/// New, which asks the laptop for one from a link.
struct StudioSets: View {
    /// nil while the folder is read
    let sets: [StudioSetEntry]?
    let asks: [StudioAsk]
    @Environment(NexusStore.self) private var store
    @State private var asking = false

    private var canWrite: Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            if let sets {
                ForEach(asks) { a in StudioAskRow(ask: a, canWrite: canWrite) }
                if sets.isEmpty && asks.isEmpty {
                    empty
                } else if !sets.isEmpty {
                    grid(sets)
                }
            } else {
                LoadingNote(what: "Looking for launch films and ads", rows: 2)
            }
        }
        .sheet(isPresented: $asking) { StudioAskSheet() }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No launch films or ads yet").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
            Text("Press New and give a link to a product or a shop. Studio on your laptop makes the storyboard or the ads, and they come here for you to say yes to and share.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("studio-sets-empty")
    }

    private var head: some View {
        HStack(spacing: 8) {
            StudioHead(title: "Launch films and ads")
            Spacer(minLength: 8)
            if canWrite {
                Button { asking = true } label: { Label("New", systemImage: "plus") }
                    .buttonStyle(.kit)
                    .accessibilityLabel("New launch film or ads")
                    .accessibilityIdentifier("studio-new")
            }
        }
    }

    private func grid(_ sets: [StudioSetEntry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 300 : 250, maximum: 420), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(sets) { e in
                NavigationLink(value: Screen.studio(e.id)) { StudioSetTile(entry: e) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio-set-\(e.id)")
            }
        }
    }
}

private struct StudioSetTile: View {
    let entry: StudioSetEntry

    var body: some View {
        let launch: Bool = entry.sent.kind == .launch
        VStack(alignment: .leading, spacing: 8) {
            StudioStill(url: entry.file(entry.cover), icon: launch ? "film.stack" : "megaphone", coming: nil)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.sent.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(facts(launch)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if let waits = entry.waits {
                    Text(waits).font(.nx(.footnote, .medium)).foregroundStyle(mine ? Theme.accent : Kit.muted).multilineTextAlignment(.leading)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Something here waits for him, not for the laptop.
    private var mine: Bool { entry.yes == .wanted || (entry.sent.kind == .ads && entry.newAds > 0) }

    private func facts(_ launch: Bool) -> String {
        let what: String = launch ? "Launch film" : (entry.shown.ads.count == 1 ? "1 ad" : "\(entry.shown.ads.count) ads")
        guard let at = DropFolder.date(entry.sent.at) else { return what }
        return "\(what), sent \(MadeAgo.ago(at, now: Date()))"
    }
}

/// One he asked for: waiting for the laptop, or started there and not here yet.
private struct StudioAskRow: View {
    let ask: StudioAsk
    let canWrite: Bool
    @Environment(NexusStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ask.kind == .launch ? "film.stack" : "megaphone").font(.nx(.title3)).foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                if !ask.text.isEmpty { Text(ask.text).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(3) }
                Text(ask.took == nil ? "Waiting for your laptop" : "Started on your laptop. It comes here when there is something to see.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("studio-ask-state")
            }
            Spacer(minLength: 4)
            if canWrite && ask.took == nil {
                Button { takeBack() } label: {
                    Text("Take back").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio-ask-back")
            }
        }
        .padding(12)
        .frame(maxWidth: 640, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio-ask")
    }

    private var title: String {
        let place: String = URL(string: ask.link)?.host() ?? ask.link
        return ask.kind == .launch ? "Launch film for \(place)" : "Ads for \(place)"
    }

    private func takeBack() {
        _ = StudioWriter.add([StudioLine.gone(ask.id, device: BoardLog.device)], to: Studio.asksPath(device: BoardLog.device), store)
    }
}

/// New: a launch film or ads, a link, and words if he has any. The laptop starts it when Studio is next open there.
private struct StudioAskSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var kind: StudioSet.Kind = .launch
    @State private var link = ""
    @State private var text = ""
    @FocusState private var onLink: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    KitSwitch(items: [(StudioSet.Kind.launch, "Launch film"), (StudioSet.Kind.ads, "Ads")], selection: $kind)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("studio-ask-kind")
                    field(kind == .launch ? "Link to the product" : "Link to the shop") {
                        TextField("https://", text: $link)
                            .textFieldStyle(.kit).font(.nx(.body)).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($onLink)
                            .accessibilityLabel(kind == .launch ? "Link to the product" : "Link to the shop")
                            .accessibilityIdentifier("studio-ask-link")
                    }
                    field("Anything Claude should know (optional)") {
                        TextField(kind == .launch ? "Who it is for, what to show" : "Which products, which month", text: $text, axis: .vertical)
                            .textFieldStyle(.kit).font(.nx(.body)).lineLimit(3...8)
                            .accessibilityLabel("Anything Claude should know")
                            .accessibilityIdentifier("studio-ask-text")
                    }
                    Text(kind == .launch ? "Your laptop makes a storyboard first. It comes here for your yes before the film is made."
                                         : "Your laptop makes the ads from the shop’s own pages and photos. They come here for you to choose from.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
            // held at the foot, so on the iPad it stands on the keyboard and not under it
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { ask() } label: {
                    Text("Ask your laptop").font(.nx(.headline, .semibold)).frame(maxWidth: .infinity, minHeight: 34)
                }
                .mainButton()
                .disabled(address == nil)
                .accessibilityIdentifier("studio-ask-send")
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Kit.page)
            }
            .background(Kit.page)
            .navigationTitle("New").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("studio-ask-cancel") } }
            .onAppear { onLink = true }
        }
        .presentationDetents(Device.isPhone ? [.large] : [.medium, .large])
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ inside: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).accessibilityHidden(true)
            inside()
        }
    }

    /// What he typed as a whole address; nil when it is none.
    private var address: String? { Studio.address(link) }

    private func ask() {
        guard let address else { return }
        let words: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let line: String = StudioLine.ask(kind, link: address, text: words, device: BoardLog.device)
        if StudioWriter.add([line], to: Studio.asksPath(device: BoardLog.device), store) { dismiss() }
    }
}
