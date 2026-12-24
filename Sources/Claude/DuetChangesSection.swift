import SwiftUI
import NexusCore

/// Settings › Claude › Changed by Claude Duet, as on the laptop (desktop/src/claude/DuetChanges.tsx): what Claude Duet did in Nexus
/// through its connector, newest first, each with Undo. The list and the undo are the shared backend's (`duetChanges`, `duetUndo`,
/// backend duet.rs); an undo here goes in this device's own log (claude/duet/ipad.jsonl or iphone.jsonl) and reaches the laptop by sync like any edit.
struct DuetChangesSection: View {
    @Environment(NexusStore.self) private var store

    struct Item: Identifiable, Equatable {
        let id: String
        let t: String
        let task: String
        let words: String
        let undone: Bool
        let undoneByDuet: Bool
    }

    @State private var items: [Item]?
    @State private var total = 0
    @State private var all = false
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        Section {
            if let items {
                if items.isEmpty {
                    Text("Nothing yet. When you ask Claude Duet to add, move, tick off or plan a task, it shows here.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("duet-none")
                }
                ForEach(items) { c in row(c) }
                if total > items.count && !all {
                    Button("Show all \(total)") { all = true; Task { await load() } }
                        .accessibilityIdentifier("duet-more")
                }
            } else {
                LoadingNote(what: "Reading its changes")
            }
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(.secondary) }
        } header: {
            Text("Changed by Claude Duet")
        } footer: {
            Text("What Claude Duet did in Nexus through its connector. Undo puts back only what is still as Duet left it; anything you changed since is kept.")
        }
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func row(_ c: Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Self.when(c.t, today: store.today)).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
                .frame(minWidth: 96, alignment: .leading)
            if !c.task.isEmpty, let t = store.task(c.task) {
                Button { store.open(t) } label: { Text(c.words).multilineTextAlignment(.leading) }
                    .buttonStyle(.borderless)
            } else {
                Text(c.words)
            }
            Spacer(minLength: 6)
            if c.undone {
                Text(c.undoneByDuet ? "Undone by Duet" : "Undone").font(.nx(.caption)).foregroundStyle(.secondary)
            } else {
                Button { Task { await undo(c) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .softButton().controlSize(.small)
                    .disabled(busy || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("duet-undo-\(c.id)")
            }
        }
        .font(.nx(.callout))
        .foregroundStyle(c.undone ? .secondary : .primary)
    }

    private func load() async {
        guard store.snapshot.isDataFolder else { items = []; return }
        let limit = Double(all ? 200 : 8)
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in
                try SharedBackend.shared.call("duetChanges", [("limit", .number(limit))], folder: folder)
            }.value
            var out: [Item] = []
            for c in v["changes"]?.array ?? [] {
                guard let id = c["id"]?.string else { continue }
                out.append(Item(id: id, t: c["t"]?.string ?? "", task: c["task"]?.string ?? "", words: c["words"]?.string ?? "",
                                undone: c["undone"]?.bool ?? false, undoneByDuet: c["undoneBy"]?.string == "claude-duet"))
            }
            items = out
            total = Int(v["total"]?.number ?? 0)
        } catch {
            items = []
            note = "Couldn't read Duet's changes: \(error)"
        }
    }

    private func undo(_ c: Item) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await Task.detached(priority: .userInitiated) { [folder = store.folder, by = Device.isPhone ? "iphone" : "ipad"] in
                try SharedBackend.shared.call("duetUndo", [("id", .string(c.id)), ("by", .string(by))], folder: folder)
            }.value
            let kept = (r["kept"]?.array ?? []).compactMap(\.string)
            let words = r["words"]?.string ?? "Undone"
            note = kept.isEmpty ? words : "\(words). Kept what you changed since: \(kept.joined(separator: ", "))"
            store.reload()
            store.didWrite()
        } catch {
            note = "\(error)"
        }
        await load()
    }

    /// "Today 14:05", "Yesterday 09:30", "Mon 1 Dec 18:20", in this iPad's time.
    static func when(_ iso: String, today: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let d = f.date(from: iso) ?? plain.date(from: iso) else { return "" }
        let hm = DateFormatter()
        hm.dateFormat = "HH:mm"
        let day = Days.iso(d)
        if day == today { return "Today " + hm.string(from: d) }
        if day == Days.add(today, -1) { return "Yesterday " + hm.string(from: d) }
        let long = DateFormatter()
        long.locale = Locale(identifier: "en_GB")
        long.dateFormat = "EEE d MMM HH:mm"
        return long.string(from: d)
    }
}
