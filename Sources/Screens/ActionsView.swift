import SwiftUI
import NexusCore

/// Settings › Actions, as on the laptop (nexus desktop/src/screens/Actions.tsx): what you did on every device (a tick, a question's
/// Done or Hard, a habit…) and what Claude did, newest first, a heading for each day, each with Undo, which puts back just that change.
/// The list and the undo are the shared backend's (`actions`, `actionUndo`, backend actions.rs).
struct ActionsView: View {
    @Environment(NexusStore.self) private var store

    struct Item: Identifiable, Equatable {
        let id: String
        let t: String
        let device: String
        let words: String
        let claude: Bool
        let undone: Bool
        let canUndo: Bool
    }
    enum Show: String, CaseIterable { case all = "All", you = "You", claude = "Claude" }
    struct Day: Identifiable {
        let id: String
        var rows: [Item]
    }

    @State private var items: [Item]?
    @State private var total = 0
    @State private var limit = 100
    @State private var show = Show.all
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        let list = (items ?? []).filter { show == .all || (show == .claude) == $0.claude }
        List {
            Section {
                Picker("Show", selection: $show) { ForEach(Show.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("actions-show")
            } footer: {
                Text("What you did on any device, and what Claude did. Undo puts back just that one change; if you changed the same thing again since, it says so and leaves it.")
            }
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(.secondary) }
            if items == nil {
                ProgressView()
            } else if list.isEmpty {
                Text("Nothing yet. When you tick a task, mark a question Done or Hard, or log a habit, it shows here with Undo.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("actions-none")
            }
            ForEach(days(list)) { day in
                Section(day.id) { ForEach(day.rows) { row($0) } }
            }
            if total > (items?.count ?? 0) {
                Button("Show more") { limit += 200; Task { await load() } }.accessibilityIdentifier("actions-more")
            }
        }
        .navigationTitle("Actions")
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    /// the rows under a heading for each day ("Today", "Yesterday", "Mon 1 Dec"), in order
    private func days(_ list: [Item]) -> [Day] {
        var out: [Day] = []
        for r in list {
            let d = Self.day(r.t, today: store.today)
            if out.last?.id == d { out[out.count - 1].rows.append(r) } else { out.append(Day(id: d, rows: [r])) }
        }
        return out
    }

    private func row(_ r: Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(String(DuetChangesSection.when(r.t, today: store.today).suffix(5))).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
            Label { Text(r.device) } icon: { if r.claude { Image(systemName: "sparkles") } }
                .labelStyle(.titleAndIcon)
                .font(.nx(.caption)).foregroundStyle(r.claude ? Color.accentColor : .secondary)
                .frame(minWidth: 70, alignment: .leading)
                .accessibilityIdentifier("action-who")
            Text(r.words).strikethrough(r.undone).multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            if r.undone {
                Text("Undone").font(.nx(.caption)).foregroundStyle(.secondary)
            } else if r.canUndo {
                Button { Task { await undo(r) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(busy || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("action-undo-\(r.id)")
            }
        }
        .font(.nx(.callout))
        .foregroundStyle(r.undone ? .secondary : .primary)
    }

    private static let devices = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone", "android": "Android"]
    private static func who(_ by: String) -> String {
        switch by { case "claude-duet": return "Duet"; case "panel": return "Claude here"; case "nexus-claude": return "Claude on the G14"; case "claude-code": return "Claude Code"; default: return "Claude" }
    }

    private func load() async {
        guard store.snapshot.isDataFolder else { items = []; return }
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder, limit] in
                try SharedBackend.shared.call("actions", [("limit", .number(Double(limit)))], folder: folder)
            }.value
            var out: [Item] = []
            for a in v["actions"]?.array ?? [] {
                guard let id = a["id"]?.string else { continue }
                let claude = a["who"]?.string == "claude"
                let dev = a["device"]?.string ?? ""
                out.append(Item(id: id, t: a["t"]?.string ?? "", device: claude ? Self.who(a["by"]?.string ?? "") : Self.devices[dev] ?? dev,
                                words: a["words"]?.string ?? "", claude: claude, undone: a["undone"]?.bool ?? false, canUndo: a["canUndo"]?.bool ?? false))
            }
            items = out
            total = Int(v["total"]?.number ?? 0)
            note = nil
        } catch {
            items = []
            // a core older than Actions answers "unknown command"
            note = "\(error)".hasPrefix("unknown command") ? "Actions needs the newer Nexus core: reinstall Nexus on this \(Device.name)." : "Couldn't read Actions: \(error)"
        }
    }

    private func undo(_ r: Item) async {
        busy = true
        defer { busy = false }
        await store.undoAction(r.id)
        await load()
    }

    /// the day heading of a time: "Today", "Yesterday", "Mon 1 Dec"
    static func day(_ iso: String, today: String) -> String {
        let w = DuetChangesSection.when(iso, today: today)
        return w.count > 6 ? String(w.dropLast(6)) : w
    }
}
