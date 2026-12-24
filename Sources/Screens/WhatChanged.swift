import NexusCore
import SwiftUI

/// What changed since he last looked, for the top of Home's Needs you (the laptop's Away.tsx; the rules are NexusCore's
/// WhatChanged.swift): the backend's `sinceYesterday` and the Roadmap's `ideas`, read off the main thread. What he has seen is this
/// device's own.
@MainActor
@Observable
final class WhatChangedModel {
    static let shared = WhatChangedModel()
    static let seenKey = "nexus-away-seen", idsKey = "nexus-away-ids"

    private var all: [WhatChanged.Group] = []
    private var seen = WhatChangedModel.kept()
    /// read once, or tried: Needs you comes in whole with it
    private(set) var loaded = false

    var groups: [WhatChanged.Group] { WhatChanged.shown(all, seen: seen) }

    /// Today's rows: what came in and what Claude changed since yesterday, seen on Home or not (he wants it in both places)
    var sinceYesterday: [WhatChanged.Line] { all.filter { !$0.kind.roadmap }.flatMap(\.lines) }

    private static func kept() -> WhatChanged.Seen {
        let d = UserDefaults.standard
        return .start(at: d.object(forKey: seenKey) as? Date, ids: d.stringArray(forKey: idsKey) ?? [], now: Date())
    }

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { loaded = true; return }
        let folder = store.folder
        let got: [WhatChanged.Group] = await Task.detached(priority: .userInitiated) {
            let since = try? SharedBackend.shared.call("sinceYesterday", folder: folder)
            let ideas = try? SharedBackend.shared.call("ideas", [("done", .bool(true))], folder: folder)
            return WhatChanged.read(since: since, ideas: ideas)
        }.value
        seen = Self.kept()
        if got != all { all = got }
        loaded = true
    }

    /// Got it: everything shown is seen, on this device.
    func gotIt() {
        let next = seen.after(groups, now: Date())
        UserDefaults.standard.set(next.at, forKey: Self.seenKey)
        UserDefaults.standard.set(next.ids, forKey: Self.idsKey)
        seen = next
    }
}

/// The block itself: a column a group on the iPad, one under the other on the iPhone; three lines each, the rest one tap away.
struct WhatChangedBlock: View {
    let groups: [WhatChanged.Group]
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    /// groups opened whole
    @State private var whole: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(groups) { g in column(g) }
            }
        }
        .padding(14)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-away")
    }

    private var columns: [GridItem] {
        // all four stand in one row on a page as wide as the iPad's, not three and one
        let least: CGFloat = groups.count > 3 ? 180 : 230
        return Device.isPhone ? [GridItem(.flexible(), alignment: .topLeading)] : [GridItem(.adaptive(minimum: least), spacing: 18, alignment: .topLeading)]
    }

    private var head: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("What changed").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("home-away-title")
                Text("since you last looked").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 0)
            if groups.contains(where: { $0.kind.roadmap }) {
                Button("Open Roadmap") { go(.ideas) }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("home-away-roadmap")
            }
            Button("Got it") { withAnimation(Kit.spring) { WhatChangedModel.shared.gotIt() } }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("home-away-seen")
        }
        .lineLimit(1)
    }

    private func column(_ g: WhatChanged.Group) -> some View {
        let open: Bool = whole.contains(g.id)
        let lines: [WhatChanged.Line] = open ? g.lines : Array(g.lines.prefix(WhatChanged.cap))
        let rest: Int = g.lines.count - lines.count
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: icon(g.kind)).font(.system(size: 11, weight: .semibold))
                Text(g.kind.title).font(.nx(.caption, .semibold))
                Text("\(g.lines.count)").font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
            .foregroundStyle(Kit.muted)
            ForEach(lines) { l in row(l) }
            if rest > 0 {
                Button("\(rest) more") {
                    if g.kind.roadmap { go(.ideas) } else { withAnimation(Kit.spring) { _ = whole.insert(g.id) } }
                }
                .font(.nx(.caption, .medium))
                .buttonStyle(.borderless)
                .padding(.vertical, 4)
                .accessibilityIdentifier("home-away-more-\(g.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-away-\(g.id)")
    }

    private func row(_ l: WhatChanged.Line) -> some View {
        let who: Text = Text(l.who).font(.nx(.subheadline, .semibold))
        return Button { Self.follow(l.to, store, go) } label: {
            (who + Text(l.text))
                .font(.nx(.subheadline))
                .foregroundStyle(Kit.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-away-row")
    }

    private func icon(_ k: WhatChanged.Kind) -> String {
        switch k {
        case .came: return "tray"
        case .changed, .building: return "sparkles"
        case .shipped: return "paperplane"
        }
    }

    /// Opens what a line is about.
    static func follow(_ to: WhatChanged.Target, _ store: NexusStore, _ go: (Screen) -> Void) {
        switch to {
        case .task(let id): if let t = store.task(id) { store.open(t) }
        case .mail(let id): MailLinks.open(id: id)
        case .place(let name):
            let screen: Screen? = name == "whatsapp" ? Screen.messages : Screen.named(name, store)
            go(screen ?? .today)
        // Claude's changes, each with its Undo
        case .claude: go(.history)
        case .roadmap: go(.ideas)
        }
    }
}
