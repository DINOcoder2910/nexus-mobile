import NexusCore
import SwiftUI
import UIKit

/// Studio on the iPad and iPhone: launch films and ads to say yes to, share and ask for (StudioSets), his forms and what people answered
/// (StudioFormsPart), and the films he keeps on his
/// devices, sent from Studio on the laptop. Each film opens to be watched, commented on and trimmed (StudioFilmView), with the laptop asleep.
struct StudioView: View {
    @Environment(NexusStore.self) private var store
    @State private var films: [StudioEntry]?
    @State private var sets: [StudioSetEntry]?
    @State private var asks: [StudioAsk] = []
    @State private var forms: [StudioFormEntry] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                StudioSets(sets: sets, asks: asks)
                filmsPart
                StudioFormsPart(forms: forms)
                StudioDesigns()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Kit.page)
        .navigationTitle("Studio")
        .task { await load() }
        .refreshable { await load() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { n in changed(n) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in changed(n) }
    }

    @ViewBuilder private var filmsPart: some View {
        if let films {
            if films.isEmpty {
                EmptyNote(title: "No films here yet",
                          detail: "In Studio on your laptop, open a film and choose “On iPad and iPhone”. It comes over by itself, to watch, comment on and trim here even while the laptop sleeps.",
                          icon: "film")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Films").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 300 : 250, maximum: 420), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
                        ForEach(films) { f in
                            NavigationLink(value: Screen.studio(f.id)) { StudioTile(entry: f) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("studio-film-\(f.id)")
                        }
                    }
                }
            }
        } else {
            LoadingNote(what: "Looking for your films", rows: 3)
        }
    }

    private func changed(_ n: Notification) {
        if let paths = n.userInfo?["touched"] as? [String], !Studio.touches(paths) { return }
        Task { await load() }
    }

    private func load() async {
        let folder: URL = store.folder
        let found: (films: [StudioEntry], sets: [StudioSetEntry], asks: [StudioAsk], forms: [StudioFormEntry]) = await Task.detached(priority: .userInitiated) {
            let sets: [StudioSetEntry] = StudioShelf.sets(folder)
            return (StudioShelf.films(folder), sets, StudioShelf.asks(folder, sets: sets), StudioForms.all(folder))
        }.value
        films = found.films
        sets = found.sets
        asks = found.asks
        forms = found.forms
    }
}

/// A film in the list: a picture out of it, how long it is with his cuts, when it was sent, and what waits.
private struct StudioTile: View {
    let entry: StudioEntry
    @State private var picture: UIImage?

    var body: some View {
        let film: StudioFilm = entry.film
        let edit: StudioEdit = entry.edit
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(Kit.hover).aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: film.width > film.height ? .fill : .fit)
                } else {
                    Image(systemName: "film").font(.system(size: 28)).foregroundStyle(Kit.faint)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                Text(Studio.length(edit.time.total, fps: film.fps)).font(.nx(.caption, .semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(8)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(film.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                if let at = DropFolder.date(film.at) {
                    Text("Sent \(MadeAgo.ago(at, now: Date()))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                if let waits = waits(edit) {
                    Text(waits).font(.nx(.footnote, .medium)).foregroundStyle(entry.picture == nil ? Kit.muted : Theme.accent).multilineTextAlignment(.leading)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: "\(film.rev)|\(entry.picture == nil)") { await look(film, edit) }
    }

    private func waits(_ e: StudioEdit) -> String? {
        if entry.picture == nil { return "Still on its way from your laptop" }
        var parts: [String] = []
        let said: Int = entry.notes.open
        if said > 0 { parts.append(said == 1 ? "1 open comment" : "\(said) open comments") }
        let cuts: Int = e.waiting.count
        if cuts > 0 { parts.append(cuts == 1 ? "1 cut waits for your laptop" : "\(cuts) cuts wait for your laptop") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// A quarter of the way in: films begin on black, or on a title.
    private func look(_ film: StudioFilm, _ e: StudioEdit) async {
        guard let url = entry.picture else { return }
        let frame: Int = e.time.sent(e.time.total / 4)
        picture = await StudioPictures.shared.picture(url, film: film, frame: frame)
    }
}
