import SwiftUI
import NexusCore

/// Status at the top of Roadmap (Dec 10 2026, as the laptop's Status line): what the user gets when he asks Claude "status", read
/// from Roadmap's own rows (NexusCore AskStatus): one line, and open, Shipping now, In the ship queue (in run order), Ship failed,
/// Landed today, Built, Still building, Nobody on it and last Waiting on you. A row goes to its ask in the list. The threads and the
/// ship queue on the G14 keep each row's step current, so it updates as the list does; no Claude, no hub needed.
struct RoadmapStatus: View {
    let items: [Idea]
    /// shows an ask in the list (the screen's own "go to this idea")
    let show: (String) -> Void
    // (folded each time the screen opens: an open Status kept from before would push Roadmap down past the first screen)
    @State private var open = false
    /// false: its rows go inside Roadmap's own first section, under Roadmap's line (the iPhone, RoadmapSections), so that line stays
    /// on the first screen; true: a section of its own (when Roadmap has no open asks to head)
    var ownSection = true

    var body: some View {
        let v = AskStatus.view(items, today: Days.today())
        if !v.line.isEmpty {
            if ownSection {
                Section { rows(v) } footer: { if open { Text(Self.from) } }
            } else {
                rows(v)
                if open { Text(Self.from).font(.nx(.footnote)).foregroundStyle(.secondary) }
            }
        }
    }

    static let from = "From Roadmap: the threads and the ship queue keep each ask's step current. No Claude involved."

    @ViewBuilder private func rows(_ v: AskStatus.Reply) -> some View {
        Button { withAnimation(Kit.snap) { open.toggle() } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(Self.tint(v.tone)).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Status").font(.nx(.headline)).foregroundStyle(.primary)
                    Text(v.line).font(.nx(.callout)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.nx(.footnote)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("roadmap.status")
        if open {
            ForEach(v.sections) { s in
                Text(s.title.uppercased()).font(.nx(.caption, .semibold)).foregroundStyle(.secondary).padding(.top, 4)
                    .accessibilityIdentifier("roadmap.status.sec.\(s.key)")
                ForEach(s.items) { r in
                    Button { show(r.id) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(Self.tint(r.tone)).frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.text).foregroundStyle(.primary)
                                if !r.sub.isEmpty { Text(r.sub).font(.nx(.footnote)).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("roadmap.status.row.\(r.id)")
                }
            }
        }
    }

    static func tint(_ tone: String) -> Color {
        switch tone {
        case "bad": return Theme.late
        case "warn": return .orange
        case "busy": return Theme.accent
        case "ok": return .green
        default: return .secondary
        }
    }
}

/// Status as the first card of Roadmap's column beside the list on a wide iPad (RoadmapSide): the line and every section, open,
/// so the list keeps Roadmap's asks on its first screen. A row goes to its ask in the list.
struct RoadmapStatusCard: View {
    let items: [Idea]
    let show: (String) -> Void

    var body: some View {
        let v = AskStatus.view(items, today: Days.today())
        if !v.line.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(RoadmapStatus.tint(v.tone)).frame(width: 8, height: 8)
                    Text("Status").font(.nx(.subheadline, .semibold))
                }
                Text(v.line).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("roadmap.status.line")
                ForEach(v.sections) { s in
                    Text(s.title.uppercased()).font(.nx(.caption2, .semibold)).foregroundStyle(.secondary).padding(.top, 4)
                        .accessibilityIdentifier("roadmap.status.sec.\(s.key)")
                    ForEach(s.items) { r in
                        Button { show(r.id) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(RoadmapStatus.tint(r.tone)).frame(width: 6, height: 6)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.text).font(.nx(.callout)).lineLimit(2)
                                    if !r.sub.isEmpty { Text(r.sub).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(3) }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("roadmap.status.row.\(r.id)")
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
        }
    }
}
