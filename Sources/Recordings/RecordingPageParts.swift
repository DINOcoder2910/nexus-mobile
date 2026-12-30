import SwiftUI
import NexusCore

/// The rows of an opened recording, flat on the page's own tone: the kit's sections without their cards.
struct RecRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        SwiftUI.List {
            content
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Kit.line)
                .listSectionSeparator(.hidden)
        }
        .listStyle(.grouped)
        .listSectionSpacing(4)
        .contentMargins(.top, 6, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Kit.page)
    }
}

/// An opened recording's tabs: as many as fit, the others behind More, which says the open one's name when it is one of those.
struct RecTabs: View {
    struct Item: Identifiable, Equatable {
        let tab: RecordingLayout.Tab
        let name: String
        var n = 0
        var id: String { tab.rawValue }
        var words: String { n > 0 ? "\(name) \(n)" : name }
    }
    let all: [Item]
    let on: RecordingLayout.Tab
    let pick: (RecordingLayout.Tab) -> Void
    @Environment(\.space) private var space

    var body: some View {
        // (the first that fits: all of them, then one less each time)
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: all.count, through: 1, by: -1)), id: \.self) { n in line(n) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rec-tabs")
    }

    private func line(_ n: Int) -> some View {
        HStack(spacing: 20) {
            ForEach(all.prefix(n)) { t in tab(t) }
            if n < all.count { more(Array(all.dropFirst(n))) }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func tab(_ t: Item) -> some View {
        Button { pick(t.tab) } label: { label(t.name, t.n, lit: t.tab == on) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(t.tab == on ? .isSelected : [])
            .accessibilityIdentifier("rec-tab-\(t.id)")
    }

    private func more(_ rest: [Item]) -> some View {
        let away: Item? = rest.first { $0.tab == on }
        return Menu {
            ForEach(rest) { t in
                Button { pick(t.tab) } label: {
                    if t.tab == on { Label(t.words, systemImage: "checkmark") } else { Text(t.words) }
                }
                .accessibilityIdentifier("rec-tab-\(t.id)")
            }
        } label: {
            HStack(spacing: 4) {
                label(away?.name ?? "More", 0, lit: away != nil)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.muted)
            }
        }
        .accessibilityLabel(away.map { "More, \($0.name)" } ?? "More")
        .accessibilityIdentifier("rec-tabs-more")
    }

    private func label(_ name: String, _ n: Int, lit: Bool) -> some View {
        HStack(spacing: 5) {
            Text(name).font(.nx(.subheadline, lit ? .semibold : .medium)).foregroundStyle(lit ? Kit.ink : Kit.muted).lineLimit(1)
            if n > 0 { Text("\(n)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) { Capsule().fill(lit ? Theme.accent : Color.clear).frame(height: 2.5) }
        .contentShape(Rectangle())
    }
}

/// A paragraph of what was said: when, in a quiet column; who, where that changes; the words. It reads for itself whether it is the one
/// being said.
struct RecPara: View {
    let para: Recordings.Segment
    let i: Int
    /// "" where the one before is the same person's
    let who: String
    let player: RecPlayer
    let color: Color
    let play: () -> Void
    @ScaledMetric(relativeTo: .footnote) private var times: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let on: Bool = player.para == i && player.has
        // (at the largest text the time goes over the words: beside them there would be room for a word or two)
        let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        Button(action: play) {
            across {
                Text(Recordings.clock(para.start)).font(.nx(.footnote)).monospacedDigit().foregroundStyle(on ? Theme.accent : Kit.muted)
                    .frame(minWidth: times, alignment: .leading)
                words
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(on ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(player.has ? "Plays from there" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("rec-para")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !who.isEmpty { Text(who).font(.nx(.subheadline, .semibold)).foregroundStyle(color) }
            Text(para.text).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            if let f = para.from {
                Text("heard on \(f)").font(.nx(.caption2)).foregroundStyle(Kit.muted).accessibilityIdentifier("rec-para-from")
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
    }
}

/// The words keep up with what plays until he scrolls them by hand; then a small button takes him back. Playing anew follows again.
/// Its own view under the list: only this is drawn again as the sound moves on, never the page.
struct RecFollow: ViewModifier {
    let player: RecPlayer
    /// the words are what the list shows
    let on: Bool
    let go: (Int) -> Void
    @State private var follows = true

    func body(content: Content) -> some View {
        content
            .modifier(HandScroll { if on, follows, player.playing { follows = false } })
            .background { RecFollowing(player: player, on: on && follows, go: go).allowsHitTesting(false) }
            .overlay(alignment: .bottom) { RecFollowBack(player: player, shows: on && !follows) { follows = true } }
            .onChange(of: player.playing) { _, now in if now { follows = true } }
    }
}

private struct RecFollowing: View {
    let player: RecPlayer
    let on: Bool
    let go: (Int) -> Void

    var body: some View {
        Color.clear
            .onChange(of: player.para) { _, _ in keep() }
            .onChange(of: on) { _, now in if now { keep() } }
            .accessibilityHidden(true)
    }

    private func keep() {
        guard on, player.playing, let i = player.para else { return }
        go(i)
    }
}

private struct RecFollowBack: View {
    let player: RecPlayer
    let shows: Bool
    let again: () -> Void

    var body: some View {
        if shows && player.playing {
            Button(action: again) {
                Label("Back to what plays", systemImage: "arrow.down.to.line")
                    .font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Kit.hover, in: Capsule())
                    .overlay { Capsule().strokeBorder(Kit.line) }
            }
            .buttonStyle(.plain)
            .padding(.bottom, 10)
            .accessibilityIdentifier("rec-follow")
        }
    }
}

/// A finger scrolling the list (never the list moving by itself). iOS 17 can't tell: there the words go on following.
private struct HandScroll: ViewModifier {
    let moved: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, now in if now == .interacting { moved() } }
        } else {
            content
        }
    }
}

/// Pin the moment it is playing at, afterwards: the time is the one when he pressed it, however long he takes to say what it was.
struct RecPinHere: View {
    let player: RecPlayer
    let words: Bool
    let pin: (Double, String) -> Void
    @State private var at: Double?

    var body: some View {
        Button { at = player.now } label: {
            HStack(spacing: 5) {
                Image(systemName: "star")
                if words { Text("Pin this moment") }
            }
            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pin this moment")
        .accessibilityIdentifier("rec-pin-here")
        .confirmationDialog("Pin \(Recordings.clock(at ?? 0)) as", isPresented: Binding(get: { at != nil }, set: { if !$0 { at = nil } }),
                            titleVisibility: .visible, presenting: at) { t in
            ForEach(Recordings.pinKinds, id: \.self) { k in
                Button(Recordings.pinLabel(k)) { pin(t, k) }
            }
        }
    }
}

extension RecordingService {
    /// Pins a moment of a recording that is done (the one running has `pin`). The file is read as it is, so nothing else in it changes.
    /// What was pinned, or nil when that kind is there already or the file can't be written.
    func pinAfter(_ path: String, _ kind: String, at: Double, store: NexusStore) -> Recordings.Pin? {
        guard var m = rawMeta(path, store), let pins = RecordingLayout.pinned(m.pins, kind, at: at) else { return nil }
        let new: Recordings.Pin? = pins.first { p in !m.pins.contains(p) }
        m.pins = pins
        guard save(path, m, store) else { return nil }
        return new
    }

    func unpinAfter(_ path: String, _ pin: Recordings.Pin, store: NexusStore) {
        guard var m = rawMeta(path, store), let i = m.pins.firstIndex(of: pin) else { return }
        m.pins.remove(at: i)
        _ = save(path, m, store)
    }

    /// (`readMeta` adds the snips beside it to the pictures: those aren't the file's)
    private func rawMeta(_ path: String, _ store: NexusStore) -> Recordings.Meta? {
        let file = store.folder.appendingPathComponent(path + "/" + Recordings.metaFile)
        guard let text = try? FolderAccess.read(file), let v = try? JSONValue.parse(text) else { return nil }
        return Recordings.Meta(json: v)
    }

    private func save(_ path: String, _ m: Recordings.Meta, _ store: NexusStore) -> Bool {
        do { try writeMeta(path, m) } catch {
            store.toast = .init(message: "The moment couldn't be saved: \(error.localizedDescription)")
            return false
        }
        store.didWrite(touched: [path])
        changed()
        return true
    }
}
