import SwiftUI
import NexusCore

/// Tidy up (the laptop's Tidy.tsx, backend tidy.rs): a review of the task lists or of Roadmap, never a sort. The rules answer at
/// once (the same thing twice, a one-day thing whose day went by, every step ticked, gone quiet, parked long ago; on Roadmap the
/// same ask twice, one a feature card already covers, one unchanged for a fortnight); Claude reads the lists too and adds what the
/// rules can't see. Each suggestion does its one thing only on Accept, with Undo on the bar; Skip keeps it off the list for good.
struct TidyView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// "tasks" or "ideas"
    let list: String
    var onChanged: () -> Void = {}

    struct Item: Identifiable {
        var raw: JSONValue
        var id: String { raw["key"]?.string ?? "" }
        var kind: String { raw["kind"]?.string ?? "" }
        var act: String { raw["act"]?.string ?? "" }
        var why: String { raw["why"]?.string ?? "" }
        var titles: [String] { (raw["titles"]?.array ?? []).compactMap(\.string) }
        var ids: [String] { (raw["ids"]?.array ?? []).compactMap(\.string) }
        var byClaude: Bool { raw["by"]?.string == "claude" }
    }

    @State private var items: [Item]?
    @State private var claude = "looking"
    @State private var busy = ""

    static let order = ["duplicate", "done", "shipped", "conflict", "stale", "letgo"]

    static func heading(_ kind: String, ideas: Bool) -> String {
        switch kind {
        case "duplicate": return ideas ? "The same ask twice" : "The same task twice"
        case "done": return "Probably done"
        case "shipped": return "Already in Nexus"
        case "conflict": return "A decision says otherwise"
        case "stale": return ideas ? "No change in a while" : "Gone quiet"
        case "letgo": return "Parked long ago"
        default: return kind
        }
    }

    static func button(_ act: String) -> String {
        ["merge": "Merge", "done": "Tick off", "park": "Park", "delete": "Take out", "shipped": "Mark shipped"][act] ?? "Accept"
    }

    var body: some View {
        let ideas = list == "ideas"
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(summary).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("tidy-sum")
                if claude == "looking" {
                    LoadingNote(what: "Claude is reading the list too", claude: true, now: true)
                } else if claude != "done" {
                    Text("Claude couldn't look: \(claude)").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                }
                ForEach(Self.order, id: \.self) { k in
                    let rows = (items ?? []).filter { $0.kind == k }
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(Self.heading(k, ideas: ideas)) · \(rows.count)").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                            ForEach(rows) { row($0) }
                        }
                    }
                }
            }
            .padding(Device.isPhone ? 16 : 24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .navigationTitle(ideas ? "Tidy up Roadmap" : "Tidy up tasks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.accessibilityIdentifier("tidy-close") } }
        // its own Undo bar, as TaskDetailView's: the window's sits under this sheet, and a tap there closes the sheet (train 12 run 5)
        .overlay(alignment: .bottom) { UndoBar().animation(.snappy, value: store.toast) }
        .task { await load() }
    }

    private var summary: String {
        guard let items else { return "Looking…" }
        let what = list == "ideas" ? "Roadmap" : "your tasks"
        if items.isEmpty { return claude == "looking" ? "Nothing yet from the rules; Claude is still reading." : "Nothing to tidy in \(what)." }
        return "\(items.count) suggestion\(items.count == 1 ? "" : "s") for \(what). Nothing changes until you Accept, and each has Undo."
    }

    private func row(_ it: Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: it.byClaude ? "sparkles" : "checklist").foregroundStyle(Theme.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(it.titles.map { "“\($0)”" }.joined(separator: it.act == "merge" ? " and " : ", "))
                    .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                Text(it.why).font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                if it.byClaude { Text("Claude's find").font(.nx(.caption2)).foregroundStyle(Kit.faint).accessibilityIdentifier("tidy-by-claude") }
                // under the words on the iPhone: beside them two tasks' names had a third of the row
                if Device.isPhone { HStack(spacing: 10) { answers(it) }.padding(.top, 6) }
            }
            Spacer(minLength: 6)
            if !Device.isPhone { answers(it) }
        }
        .padding(12)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tidy-row-\(it.kind)")
    }

    @ViewBuilder
    private func answers(_ it: Item) -> some View {
        Button(Self.button(it.act)) { Task { await accept(it) } }
            .mainButton().disabled(!busy.isEmpty)
            .accessibilityIdentifier("tidy-accept")
        Button("Skip") { Task { await skip(it) } }
            .softButton().disabled(!busy.isEmpty)
            .accessibilityIdentifier("tidy-skip")
    }

    private var cmd: String { list == "ideas" ? "tidyIdeas" : "tidyTasks" }
    private var by: String { Device.isPhone ? "iphone" : "ipad" }

    /// -NexusTestTidy: the Physics HW sheet a second time and a quiz whose day went by (Tasks), and with -NexusTestRoadmap the
    /// phone-remote ask twice (IdeasModel.roadmapAsks), so the screenshots show a review with something in it
    static let seed = ProcessInfo.processInfo.arguments.contains("-NexusTestTidy")
    static func write(_ folder: URL, today: String) {
        let tasks = folder.appendingPathComponent("classes/physics-hl/tasks.yaml")
        guard let text = try? String(contentsOf: tasks, encoding: .utf8), !text.contains("smtd1") else { return }
        let more = "  - id: smtd1\n    title: Physics HW sheet\n    due: \(Days.add(today, 2))\n  - id: smtd2\n    title: Physics quiz\n    due: \(Days.add(today, -4))\n"
        try? (text.hasSuffix("\n") ? text : text + "\n").appending(more).write(to: tasks, atomically: true, encoding: .utf8)
        // the open backend read the tasks before this write (RadarCard's seed, train 12 run 3)
        SharedBackend.shared.changed(["classes/physics-hl/tasks.yaml"])
    }

    private func load() async {
        let folder = store.folder, cmd = self.cmd
        if Self.seed && list == "tasks" { Self.write(folder, today: store.today); store.reload() }
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, [], folder: folder) }.value
            items = (v["items"]?.array ?? []).map { Item(raw: $0) }
        } catch {
            items = []
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
        // Claude's look comes in after the rules', without what they found already; the screenshots never ask real Claude
        if ClaudeDemo.active || ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-NexusTest") }) { claude = "done"; return }
        do {
            BackendClaude.install()
            let started = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd + "Claude", [], folder: folder) }.value
            var value = started
            if let job = started["job"] {
                value = .null
                for _ in 0..<240 {
                    try await Task.sleep(for: .seconds(1))
                    let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("claudeJob", [("job", job)], folder: folder) }.value
                    if v["done"]?.bool == true { value = v["value"] ?? .null; break }
                }
            }
            let have = items ?? []
            let more = (value["items"]?.array ?? []).map { Item(raw: $0) }
                .filter { x in !have.contains { $0.id == x.id || !Set($0.ids).isDisjoint(with: x.ids) } }
            items = have + more
            claude = "done"
        } catch {
            claude = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }

    private func accept(_ it: Item) async {
        busy = it.id
        defer { busy = "" }
        let folder = store.folder, by = self.by
        do {
            let r = try await Task.detached(priority: .userInitiated) {
                try SharedBackend.shared.call("tidyApply", [("item", it.raw), ("by", .string(by))], folder: folder)
            }.value
            items?.removeAll { $0.id == it.id }
            store.reload()
            onChanged()
            var t = NexusStore.Toast(message: r["words"]?.string ?? "Done")
            if let change = r["change"]?.string {
                t.action = .init(label: "Undo", testId: "tidy-undo") { [store] in
                    _ = try? SharedBackend.shared.call("duetUndo", [("id", .string(change)), ("by", .string(by))], folder: folder)
                    store.reload()
                    onChanged()
                    store.toast = .init(message: "Undone")
                }
            }
            store.toast = t
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    private func skip(_ it: Item) async {
        items?.removeAll { $0.id == it.id }
        let folder = store.folder, key = it.id
        _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("tidySkip", [("key", .string(key))], folder: folder) }.value
    }
}
