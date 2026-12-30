import SwiftUI
import NexusCore

/// Project status (⋯ on the Roadmap; Dec 10 2026, the laptop's Status line): what the user gets when he asks Claude "status", read from
/// Roadmap's own rows (NexusCore AskStatus): one line, then Shipping now, In the ship queue (in run order), Ship failed, Landed today,
/// Built, Still building, Nobody on it and last Waiting on you. A row opens its ask. The threads and the ship queue keep each row's step
/// current, so it updates as the list does; no Claude, no hub needed.
struct RoadmapStatus: View {
    let items: [Idea]
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.space) private var space

    var body: some View {
        let v = AskStatus.view(items, today: Days.today())
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap) {
                    if v.line.isEmpty { Text("Nothing is being built, and nothing waits.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Self.tint(v.tone)).frame(width: 8, height: 8)
                            Text(v.line).font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier("roadmap.status.line")
                        }
                    }
                    ForEach(v.sections) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("roadmap.status.sec.\(s.key)")
                            ForEach(s.items) { r in line(r.id, r.text, r.sub) }
                        }
                    }
                    if !v.line.isEmpty { Text("The threads and the ship queue keep each ask's step current. No Claude involved.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle("Project status")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("roadmap.status.done") } }
        }
        .presentationDetents([.medium, .large])
    }

    private func line(_ id: String, _ text: String, _ sub: String) -> some View {
        Button { show(id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                if !sub.isEmpty { Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("roadmap.status.row.\(id)")
    }

    static func tint(_ tone: String) -> Color {
        switch tone {
        case "bad": return Theme.late
        case "warn": return Theme.soon
        case "busy": return Theme.claude
        case "ok": return Theme.accent
        default: return Kit.muted
        }
    }
}
