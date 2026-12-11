import SwiftUI
import NexusCore

/// Roadmap's column beside the list on a wide iPad (Dec 10 2026, his "views like Roadmap are cut off to part of the screen, there
/// is space for a sidebar"): Status (RoadmapStatusCard: the asks read as a status reply), where the asks stand, the questions waiting on him and the areas, each with its count; a tap goes to
/// the first ask of it in the list (store.ideaFocus, as a nexus://idea link does). The laptop's Roadmap (Ideas.tsx, kit/SideCol.tsx)
/// has the same cards.
struct RoadmapSide: View {
    @Environment(NexusStore.self) private var store
    let asks: [Idea]
    private var today: String { Days.today() }

    var body: some View {
        let secs = Roadmap.sections(asks, today: today)
        let open = asks.filter(Roadmap.isAsk)
        let waits = open.filter { Roadmap.status($0) == "waiting" && Roadmap.get($0, "waits") != nil }
        let areas = Dictionary(grouping: open) { x -> String in
            let t = (x.topic ?? "").trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? "Other" : t
        }
        .map { (name: $0.key, asks: $0.value) }
        .sorted { $0.asks.count != $1.asks.count ? $0.asks.count > $1.asks.count : $0.name < $1.name }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // (the column's test id on its title: an id on the scroll view would be taken by every row inside it)
                Text("At a glance").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).accessibilityIdentifier("roadmap.side")
                // Status first (the list leaves it out on a wide iPad, IdeasView `wide`)
                RoadmapStatusCard(items: asks) { store.ideaFocus = $0 }
                card("Where it stands", "flag") {
                    if secs.isEmpty { Text("Nothing asked yet.").font(.nx(.callout)).foregroundStyle(.secondary) }
                    ForEach(secs) { s in
                        line(s.title, "\(s.asks.count)", warn: s.key == "waiting" || s.key == "unclear") { go(s.asks.first) }
                            .accessibilityIdentifier("roadmap.side.\(s.key)")
                    }
                }
                if !waits.isEmpty {
                    card("Waiting on your answer", "questionmark.circle") {
                        ForEach(waits.prefix(6)) { x in
                            Button { go(x) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(x.shownTitle).font(.nx(.callout)).lineLimit(1)
                                    Text(Roadmap.get(x, "waits") ?? "").font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("roadmap.side.wait")
                        }
                    }
                }
                if areas.count > 1 {
                    card("By area", "tag") {
                        ForEach(areas.prefix(8), id: \.name) { a in line(a.name, "\(a.asks.count)") { go(a.asks.first) } }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func go(_ x: Idea?) { if let x { store.ideaFocus = x.id } }

    private func card<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.nx(.subheadline, .semibold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
    }

    private func line(_ label: String, _ value: String, warn: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).font(.nx(.callout)).lineLimit(1)
                Spacer(minLength: 8)
                Text(value).font(.nx(.callout, warn ? .semibold : .regular)).monospacedDigit().foregroundStyle(warn ? Theme.late : .secondary)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
