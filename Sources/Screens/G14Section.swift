import SwiftUI
import NexusCore

/// Settings › Sync › What runs on the G14 (the laptop's Project status, nexus docs/sync.md "The G14 in Project status"): memory, the
/// ship queue, the programs by what they do for Nexus, the scheduled tasks, from the hub's `GET /v2/status` (its `machine` block),
/// worded by NexusCore's G14Status. Read once a minute while Settings is open; nothing shows without a hub or with one too old to say.
struct G14Section: View {
    let rows: [G14Status.Row]
    let at: Date?

    var body: some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(color(r.tone)).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.text).font(.nx(.body))
                            if !r.sub.isEmpty { Text(r.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("g14-row")
                }
            } header: {
                Text("What runs on the G14")
            } footer: {
                Text(at.map { "From the G14 hub, \($0.formatted(date: .omitted, time: .shortened)). No Claude involved." } ?? "From the G14 hub.")
            }
        }
    }

    private func color(_ t: G14Status.Tone) -> Color {
        switch t {
        case .ok: return .green
        case .busy: return .blue
        case .warn: return .orange
        case .bad: return .red
        case .quiet: return .secondary
        }
    }

    /// the hub's status -> the rows, or none (no hub, an old hub, the hub unreachable)
    static func load() async -> (rows: [G14Status.Row], at: Date?) {
        guard let st = try? await HubAsk.call("GET", "/v2/status", timeout: 15) else { return ([], nil) }
        return (G14Status.rows(st["machine"]), G14Status.date(st["machine"]?["at"]?.string))
    }
}
