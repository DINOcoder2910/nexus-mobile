import SwiftUI
import NexusCore

/// Settings › Sync › What runs on the G14 and Ship queue on the G14 (the laptop's Project status, nexus docs/sync.md "The G14 in
/// Project status"): memory, the ship queue branch by branch, the programs by what they do for Nexus, the scheduled tasks, from the
/// hub's `GET /v2/status` (its `machine` block), worded by NexusCore's G14Status. Read once a minute while Settings is open; nothing
/// shows without a hub or with one too old to say.
struct G14Section: View {
    struct Look {
        var rows: [G14Status.Row] = []
        var queue: [G14Status.Row]? = nil
        var at: Date? = nil
    }
    let look: Look

    var body: some View {
        if !look.rows.isEmpty {
            Section {
                ForEach(look.rows) { r in row(r, id: "g14-row") }
            } header: {
                Text("What runs on the G14")
            } footer: {
                Text(look.at.map { "From the G14 hub, \($0.formatted(date: .omitted, time: .shortened)). No Claude involved." } ?? "From the G14 hub.")
            }
        }
        if let queue = look.queue {
            Section {
                if queue.isEmpty { Text("Nothing waiting to ship.").foregroundStyle(.secondary) }
                ForEach(queue) { r in row(r, id: "g14-queue-row") }
            } header: {
                Text("Ship queue on the G14")
            } footer: {
                Text("Every branch not yet in Nexus: testing now first, then urgent ones, then oldest first.")
            }
        }
    }

    private func row(_ r: G14Status.Row, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(color(r.tone)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.text).font(.nx(.body))
                if !r.sub.isEmpty { Text(r.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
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
    static func load() async -> Look {
        guard let st = try? await HubAsk.call("GET", "/v2/status", timeout: 15) else { return Look() }
        let m = st["machine"]
        return Look(rows: G14Status.rows(m), queue: G14Status.queueRows(m), at: G14Status.date(m?["at"]?.string))
    }
}
