import SwiftUI
import NexusCore

/// Notifications on the iPad and iPhone (Dec 10 2026, the laptop's Notifications place, desktop/src/notices/Notices.tsx): the focus mode
/// on now and the modes (FocusModesView). Claude's brief (its sweep of what came in) and what it did on its own moved to the Claude
/// place on Dec 21 2026 (Sources/Claude/ClaudePlace.swift), as on the laptop; one row here opens it. This device still tells each new
/// thing Claude did once as a notification of its own (ReminderCenter.tellClaude).
struct NoticesScreen: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    private var now: ClaudeNow { .shared }

    var body: some View {
        List {
            FocusModesView()
            if store.snapshot.isDataFolder {
                Section {
                    Button {
                        ClaudePlaceRoute.shared.tab = .today
                        if let u = URL(string: "nexus://screen/claude") { openURL(u) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.claude)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Claude’s brief and what it did").font(.nx(.body)).foregroundStyle(Kit.ink)
                                Text(line).font(.nx(.caption)).foregroundStyle(Kit.muted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.faint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notices-claude")
                } header: {
                    Text("Claude")
                }
            }
        }
        // the list by name, for the tests to scroll it (the sidebar's list comes first in the tree on the iPad)
        .accessibilityIdentifier("notices-list")
        .navigationTitle("Notifications")
        .task(id: store.snapshot.loadedAt) { await now.ensure(store) }
    }

    /// "2 need you · 3 done for you today", or where they are
    private var line: String {
        let needs = now.needsToday(store.today).count
        let did = now.doneToday(store.today)
        var parts: [String] = []
        if needs > 0 { parts.append("\(needs) need\(needs == 1 ? "s" : "") you") }
        if did > 0 { parts.append("\(did) done for you today") }
        return parts.isEmpty ? "In Claude: the brief, what it did with Undo, what runs on its own" : parts.joined(separator: " · ")
    }
}
