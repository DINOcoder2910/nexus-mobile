import SwiftUI
import NexusCore

/// To sort (Dec 2026, flow map suggestion 3; the laptop's Home.tsx InboxScreen): the Inbox is one queue of what waits on him to
/// decide. Above its tasks (WorkstreamView with no workstream): **To confirm** (RadarModel, the laptop's radar.rs: Add makes the
/// task, Dismiss lets it go) and **New in Drop** (files another device sent since Drop was last looked at: a tap opens Drop, where
/// its actions are; Leave them in Drop marks them seen). The strip of links to Drop, Mail, Recordings and Ideas that sat on top
/// went with it: each shows in the sidebar while it has something new, else under More.
struct ToSortSections: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var push
    @State private var radar = RadarModel.shared
    @State private var drops = ToSortDrops.shared

    var body: some View {
        if !radar.items.isEmpty {
            Section {
                ForEach(radar.items) { i in confirmRow(i) }
            } header: {
                SectionTitle(title: "To confirm", count: radar.items.count)
            } footer: {
                Text("Dates that reached you from Mail, chats and Schoology. Nothing is added until you say.")
            }
        }
        if !drops.rows.isEmpty {
            Section {
                ForEach(drops.rows) { d in
                    Button { push?(.drop) } label: { DropRowView(row: d, isNew: true) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tosort-drop-\(d.name)")
                }
                Button { drops.leave() } label: { Label("Leave them in Drop", systemImage: "checkmark.circle") }
                    .accessibilityIdentifier("tosort-drop-leave")
            } header: {
                SectionTitle(title: "New in Drop", count: drops.rows.count)
            }
        }
    }

    private func confirmRow(_ i: RadarCard.Item) -> some View {
        let when = Days.relative(i.due, today: store.today) + (i.time.map { " · \($0)" } ?? "")
        let places = ([i.label] + i.also).filter { !$0.isEmpty }.joined(separator: " + ")
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(i.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(when).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                Text(places).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                // a step of a task he has (Dec 17): Make a task puts it inside that task
                if let u = i.under {
                    Label("Goes inside “\(u)” as a step", systemImage: "link").font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2)
                        .accessibilityIdentifier("tosort-confirm-under-\(i.id)")
                }
            }
            HStack(spacing: 8) {
                Button("Make a task") { radar.settle(i, add: true, store) }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    .accessibilityIdentifier("tosort-confirm-add-\(i.id)")
                Button("Not a task") { radar.settle(i, add: false, store) }
                    .buttonStyle(.bordered).controlSize(.small)
                    .accessibilityIdentifier("tosort-confirm-dismiss-\(i.id)")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tosort-confirm-\(i.id)")
    }
}

/// New in Drop's rows, read again with the Inbox (WorkstreamView's load), never marked seen by opening To sort.
@MainActor
@Observable
final class ToSortDrops {
    static let shared = ToSortDrops()
    var rows: [DropRow] = []

    func reload(_ store: NexusStore) {
        let found = DropRow.list(store.folder).filter(\.isNew)
        if found != rows { rows = found }
    }

    func leave() { DropCount.markSeen(); rows = [] }
}

/// To sort's second guess for each Inbox task whose words name no subject (the laptop's home.rs `like_guess`), read through the
/// shared backend's `inbox`: task id -> the subject and its task most like it. A backend from before Dec 10 sends no `by`: nothing.
@MainActor
@Observable
final class InboxGuesses {
    static let shared = InboxGuesses()
    struct Like: Equatable { let ws: String; let example: String? }
    var like: [String: Like] = [:]

    nonisolated static func parse(_ v: JSONValue) -> [String: Like] {
        var out: [String: Like] = [:]
        for r in v["rows"]?.array ?? [] {
            guard let id = r["id"]?.string, r["guess"]?["by"]?.string == "like", let ws = r["guess"]?["id"]?.string else { continue }
            out[id] = Like(ws: ws, example: r["guess"]?["like"]?.string)
        }
        return out
    }

    func load(_ store: NexusStore) async {
        let folder = store.folder
        let found: [String: Like] = (try? await Task.detached(priority: .utility) { () throws -> [String: Like] in
            InboxGuesses.parse(try SharedBackend.shared.call("inbox", [], folder: folder))
        }.value) ?? [:]
        if found != like { like = found }
    }
}
