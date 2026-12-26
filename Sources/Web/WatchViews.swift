import SwiftUI
import NexusCore

/// Watching mode's one bar, in the address bar's place (WatchTab.swift): Back, what is on and where he is in it, the episodes
/// either side, Skip opening, Big player, what was stopped, Done. The iPhone keeps Next and Big player and has the rest in ⋯.
struct WatchBar: View {
    let watch: WatchTab
    let model: BrowserModel
    @Environment(\.horizontalSizeClass) private var size

    var body: some View {
        HStack(spacing: size == .regular ? 10 : 4) {
            sign("chevron.left", "Back", "watch-back") {
                if model.canBack { model.web.goBack() } else { model.leaveWatching() }
            }
            if size == .regular { wide } else { narrow }
        }
        .tint(Kit.ink)
        .font(.nx(.subheadline))
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    // MARK: the iPad

    @ViewBuilder private var wide: some View {
        VStack(alignment: .leading, spacing: 1) {
            name
            place
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !watch.prev.isEmpty { sign("backward.end.fill", "Previous episode", "watch-prev") { watch.goPrev() }.disabled(!watch.fresh) }
        if !watch.next.isEmpty { sign("forward.end.fill", "Next episode", "watch-next") { watch.goNext() }.disabled(!watch.fresh) }
        Button("Skip opening") { watch.skipOpening() }
            .fixedSize().disabled(watch.video == nil || !watch.fresh)
            .accessibilityIdentifier("watch-skip")
        Button { watch.setBig(!watch.big) } label: { Label(watch.big ? "Whole page" : "Big player", systemImage: bigIcon) }
            .fixedSize()
            .accessibilityIdentifier("watch-big")
        if let s = watch.just { notice(s).frame(maxWidth: 240) } else if !watch.stopped.isEmpty {
            Menu { stoppedList } label: { Text(count).foregroundStyle(Kit.muted) }
                .fixedSize()
                .accessibilityIdentifier("watch-stopped")
        }
        Button("Done") { model.endWatching() }
            .font(.nx(.subheadline, .semibold)).fixedSize()
            .accessibilityIdentifier("watch-done")
    }

    // MARK: the iPhone

    @ViewBuilder private var narrow: some View {
        VStack(alignment: .leading, spacing: 1) {
            name
            // (what was just stopped takes the second line for a moment: there is no counter here to take)
            if let s = watch.just { notice(s) } else { place }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if !watch.next.isEmpty { sign("forward.end.fill", "Next episode", "watch-next") { watch.goNext() }.disabled(!watch.fresh) }
        sign(bigIcon, watch.big ? "Whole page" : "Big player", "watch-big") { watch.setBig(!watch.big) }
        Menu {
            Button { watch.skipOpening() } label: { Label("Skip opening", systemImage: "goforward.90") }.disabled(watch.video == nil || !watch.fresh)
            if !watch.prev.isEmpty { Button { watch.goPrev() } label: { Label("Previous episode", systemImage: "backward.end") }.disabled(!watch.fresh) }
            if !watch.stopped.isEmpty { Menu(count) { stoppedList } }
            Button { model.endWatching() } label: { Label("Done watching", systemImage: "checkmark") }
        } label: { Image(systemName: "ellipsis.circle").frame(width: 36, height: 36).contentShape(Rectangle()) }
            .accessibilityLabel("More").accessibilityIdentifier("watch-more")
    }

    // MARK: pieces

    private var name: some View {
        Text(watch.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
            .accessibilityIdentifier("watch-show")
    }
    private var place: some View {
        Text(watch.line).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1)
            .accessibilityIdentifier("watch-line")
    }
    private var bigIcon: String { watch.big ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right" }
    private var count: String { "\(watch.stopped.count) stopped" }

    private var stoppedList: some View {
        ForEach(watch.stopped.prefix(8)) { s in
            Button("Open \(s.site)") { watch.open(s) }
        }
    }

    /// "Stopped ads.com · Open": the whole of it opens the page
    private func notice(_ s: WatchTab.Stopped) -> some View {
        Button { watch.open(s) } label: {
            HStack(spacing: 4) {
                Text("Stopped \(s.site) ·").foregroundStyle(Kit.muted).lineLimit(1).truncationMode(.middle)
                Text("Open").fontWeight(.semibold).foregroundStyle(Color.accentColor).fixedSize()
            }
            .font(.nx(.caption))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Stopped \(s.site), open it")
        .accessibilityIdentifier("watch-just-stopped")
    }

    private func sign(_ icon: String, _ words: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).frame(width: 36, height: 36).contentShape(Rectangle()) }
            .accessibilityLabel(words).accessibilityIdentifier(id)
    }
}

/// The episode is over and the next one is known: it starts by itself in a few seconds, unless he stays.
struct NextEpisodeCard: View {
    let watch: WatchTab
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(watch.nextName) in \(watch.countdown ?? 0) s").font(.nx(.headline, .semibold)).monospacedDigit()
                .accessibilityIdentifier("watch-next-in")
            HStack(spacing: 8) {
                Button("Play now") { watch.goNext() }.mainButton().accessibilityIdentifier("watch-play-now")
                Button("Stay") { watch.stay() }.softButton().accessibilityIdentifier("watch-stay")
            }
        }
        .padding(14)
        .kitSurface(Kit.paper)
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(16)
        // (on the left: Capture's + and the feedback button stand in the right corner, and Stay was under them; Dec 26 2026)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// The start page's Continue watching: each show with its picture and where he is; a tap goes on, holding it can take it away.
struct WatchRow: View {
    let shows: [Watching.Show]
    let open: (Watching.Show) -> Void
    let remove: (Watching.Show) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Continue watching").font(.nx(.headline, .semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(shows) { s in card(s) }
                }
            }
        }
    }

    private func card(_ s: Watching.Show) -> some View {
        let line = Watching.card(s).line
        return Button { open(s) } label: {
            VStack(alignment: .leading, spacing: 2) {
                picture(s.image).padding(.bottom, 4)
                Text(s.show).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(line.isEmpty ? s.site : line).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(width: 176, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { remove(s) } label: { Label("Remove", systemImage: "trash") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(line.isEmpty ? s.show : "\(s.show), \(line)")
        .accessibilityIdentifier("browser-watching-card")
    }

    private func picture(_ url: String) -> some View {
        ZStack {
            Kit.hover
            Image(systemName: "play.tv").font(.nx(.title2)).foregroundStyle(Kit.faint)
            if let u = URL(string: url) {
                AsyncImage(url: u) { p in
                    if let i = p.image { i.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: 176, height: 99)
        .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}
