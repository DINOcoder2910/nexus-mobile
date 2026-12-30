import SwiftUI

/// Settings › Sync's "Fixed by itself" (nexus `desktop/backend/src/conflictauto.rs`, docs/sync.md "Conflicts that fix themselves"):
/// when a file changed on two devices at once, the hub merges it item by item and the laptop sorts out any copy still kept. Each fix
/// is a line in `sync-fixes/hub.jsonl` or `sync-fixes/laptop.jsonl` in the data folder (synced like any file); this lists the last
/// 14 days, newest first, in the laptop's words. Undo is on the laptop (the versions it put away are in its own sync trash).
struct SyncFixesSection: View {
    let fixes: [Fix]

    struct Fix: Identifiable, Equatable { var id: String; var words: String; var line: String; var left: Bool; var at = ""; var undone = false }

    var body: some View {
        if !fixes.isEmpty {
            Section {
                ForEach(fixes) { f in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: f.left ? "arrow.triangle.branch" : "checkmark")
                            .foregroundStyle(f.left ? Color.orange : Color.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.words).font(.nx(.body))
                            Text(f.line).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sync-fix")
                }
            } header: {
                SectionTitle(title: "Fixed by itself", count: fixes.count)
            } footer: {
                Text("When a file changes on two devices at once, Nexus merges it by itself: lists item by item, anything else with Claude on the laptop. Undo is in the laptop's Settings › Sync.")
            }
        }
    }

    /// both logs, the last 14 days, newest first (a fix undone on the laptop says so)
    static func load(folder: URL, limit: Int = 10) async -> [Fix] {
        if testing { return sample }
        return await Task.detached(priority: .utility) { () -> [Fix] in
            var lines: [[String: Any]] = []
            for name in ["laptop", "hub"] {
                guard let text = try? String(contentsOf: folder.appendingPathComponent("sync-fixes/\(name).jsonl"), encoding: .utf8) else { continue }
                for l in text.split(separator: "\n") {
                    if let d = l.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { lines.append(o) }
                }
            }
            return rows(lines, now: Date(), limit: limit)
        }.value
    }

    /// the rows from the logs' lines (exposed for a test)
    nonisolated static func rows(_ lines: [[String: Any]], now: Date, limit: Int = 10) -> [Fix] {
        let undone = Set(lines.compactMap { $0["undid"] as? String })
        let since = now.addingTimeInterval(-14 * 86_400)
        var out: [(Date, Fix)] = []
        for l in lines {
            guard let at = l["at"] as? String, let words = l["words"] as? String, let d = date(at), d >= since else { continue }
            let by = (l["by"] as? String) == "hub" ? "the hub" : "the laptop"
            var line = "\(by), \(d.formatted(.relative(presentation: .named)))"
            if undone.contains(at) { line += " · undone" }
            out.append((d, Fix(id: "\(at) \(l["file"] as? String ?? "")", words: words, line: line, left: (l["how"] as? String) == "left", at: at, undone: undone.contains(at))))
        }
        return out.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }

    nonisolated static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }

    /// `-NexusTestSyncChip fixed` (UITests/SyncChipTests): two fixes as the laptop and the hub write them
    nonisolated private static var testing: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestSyncChip"), i + 1 < args.count else { return false }
        return args[i + 1] == "fixed"
    }
    private static var sample: [Fix] {
        let now = Date()
        let iso = { (s: TimeInterval) in ISO8601DateFormatter().string(from: now.addingTimeInterval(-s)) }
        return rows([
            ["at": iso(120), "by": "laptop", "file": "classes/spanish/tasks.yaml", "how": "items", "words": "Merged the iPhone’s changes to classes/spanish/tasks.yaml item by item: kept everything from both."],
            ["at": iso(1500), "by": "hub", "file": "nexus-ideas.yaml", "how": "items", "words": "Kept the iPhone’s status of “Stretch reminder app”, “building”, over the laptop’s “asked”."],
        ], now: now)
    }
}
