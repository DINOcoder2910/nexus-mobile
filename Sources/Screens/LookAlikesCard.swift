import SwiftUI
import NexusCore

/// Open tasks whose titles say the same thing (TaskLenses.lookAlikes, the laptop's Look-alikes, nexus `desktop/src/screens/
/// PlanTools.tsx` LookAlikes), at the top of Tasks: the two as live task rows (tick, open, change a chip right there), then
/// Merge into one (the laptop's backend `tidyApply` merge: the one kept gets the other's steps, days, deadline, wait, link and words,
/// one Undo) or Not the same (`tidySkip`: off this list and off Tidy up; Undo is `tidyUnskip`). His ask Dec 19 2026: "each hv some
/// diff info", so neither is simply deleted.
struct LookAlikesCard: View {
    @Environment(NexusStore.self) private var store
    let planning: Planning
    /// told of the pairs he said aren't the same (the iPhone's line counts the rest)
    var answered: (Set<String>) -> Void = { _ in }
    /// pairs he said aren't the same (Tidy up's keys, `suggest/tidy.json`)
    @State private var skipped: Set<String> = []

    struct Pair: Identifiable {
        /// `a` is the one a merge keeps, as Tidy up picks it
        let a: NexusTask, b: NexusTask
        /// Tidy up's key for the pair (tidy.rs key_of): "duplicate:" and the two ids, sorted
        var id: String { "duplicate:" + [a.id, b.id].sorted().joined(separator: "+") }
    }

    private var by: String { Device.isPhone ? "iphone" : "ipad" }

    var body: some View {
        // one at a time, so the tasks still start on the first screen; the next comes once this one is answered
        let pairs = Self.pairs(planning).filter { !skipped.contains($0.id) }
        VStack(alignment: .leading, spacing: 10) {
            if let p = pairs.first { pair(p, more: pairs.count - 1).id(p.id) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(pairs.isEmpty ? "" : "look-alikes")
        .task(id: store.snapshot.loadedAt) { skipped = Self.readSkipped(store.folder) }
        .onChange(of: skipped) { _, now in answered(now) }
    }

    /// the one kept first, as the laptop's lookAlikes ranks them: an exam's own task, a starred one, one with a deadline, one with a
    /// link, the older
    static func pairs(_ p: Planning) -> [Pair] {
        func rank(_ t: NexusTask) -> [Int] {
            [t.tags.contains("exam") ? 1 : 0, t.key ? 1 : 0, t.due != nil ? 1 : 0, (t.sourceURL ?? "").isEmpty ? 0 : 1]
        }
        return TaskLenses.lookAlikes(p).map { x, y in
            let rx = rank(x), ry = rank(y)
            let yFirst = rx.lexicographicallyPrecedes(ry) || (rx == ry && (y.added ?? "9999") < (x.added ?? "9999"))
            return yFirst ? Pair(a: y, b: x) : Pair(a: x, b: y)
        }
    }

    private func pair(_ p: Pair, more: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { head(more); Spacer(minLength: 8); buttons(p) }
                VStack(alignment: .leading, spacing: 8) { head(more); buttons(p) }
            }
            ForEach([p.a, p.b]) { t in
                TaskRow(task: t, swipes: .none, testId: "look-alike-task")
                    .padding(.horizontal, 10).padding(.vertical, Device.isPhone ? 3 : 2)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            }
            Text("Merged it will have: " + will(p))
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                .accessibilityIdentifier("look-alike-will")
        }
        .padding(12)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        // a container's id is taken by everything inside it unless it contains them (docs/ci-lessons.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("look-alike")
    }

    private func head(_ more: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "square.on.square").font(.system(size: 13))
            Text("These look like the same task").font(.nx(.subheadline, .semibold))
            if more > 0 { Text("\(more) more after").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .foregroundStyle(Kit.ink)
    }

    private func buttons(_ p: Pair) -> some View {
        HStack(spacing: 8) {
            Button("Merge into one") { Task { await merge(p) } }
                .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                .accessibilityIdentifier("look-alike-merge")
            Button("Not the same") { Task { await notSame(p) } }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("look-alike-not")
        }
        .disabled(!store.canEdit(p.a) || !store.canEdit(p.b))
    }

    /// what the merged task will have, from both
    private func will(_ p: Pair) -> String {
        let today = store.today
        var bits: [String] = []
        let next = (p.a.plannedDays + p.b.plannedDays).filter { Days.isIso($0) && $0 >= today }.min()
        if let next { bits.append(TimeWords.dayName(next, today: today)) }
        let est = TodayPlan.minutes(p.a) > 0 ? TodayPlan.minutes(p.a) : TodayPlan.minutes(p.b)
        if est > 0 { bits.append(TimeWords.dur(est)) }
        if let due = p.a.due ?? p.b.due { bits.append("due " + Days.label(due)) }
        let steps = p.a.children.count + p.b.children.count
        if steps > 0 { bits.append("\(steps) step\(steps == 1 ? "" : "s")") }
        if let w = p.a.waitingOn ?? p.b.waitingOn { bits.append("waiting on \(w)") }
        if p.a.title.trimmingCharacters(in: .whitespaces).lowercased() != p.b.title.trimmingCharacters(in: .whitespaces).lowercased() {
            bits.append("“Also written as: \(p.b.title)”")
        }
        return bits.isEmpty ? "everything from both" : bits.joined(separator: " · ")
    }

    private func merge(_ p: Pair) async {
        let folder = store.folder, by = self.by
        let item = JSONValue.object([("list", .string("tasks")), ("act", .string("merge")), ("kind", .string("duplicate")),
                                     ("ids", .array([.string(p.a.id), .string(p.b.id)])), ("titles", .array([.string(p.a.title), .string(p.b.title)]))])
        do {
            let r = try await Task.detached(priority: .userInitiated) {
                try SharedBackend.shared.call("tidyApply", [("item", item), ("by", .string(by))], folder: folder)
            }.value
            withAnimation(Kit.spring) { store.reload() }
            store.didWrite(listChanged: true)
            var t = NexusStore.Toast(message: r["words"]?.string ?? "Merged into “\(p.a.title)”")
            if let change = r["change"]?.string {
                t.action = .init(label: "Undo", testId: "look-alike-undo") { [store] in
                    _ = try? SharedBackend.shared.call("duetUndo", [("id", .string(change)), ("by", .string(by))], folder: folder)
                    store.reload()
                    store.didWrite(listChanged: true)
                    store.toast = .init(message: "Undone")
                }
            }
            store.toast = t
        } catch {
            store.toast = .init(message: "Could not merge them: " + ((error as? SharedBackend.Failure)?.description ?? error.localizedDescription))
        }
    }

    private func notSame(_ p: Pair) async {
        let folder = store.folder, key = p.id
        withAnimation(Kit.spring) { _ = skipped.insert(key) }
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("tidySkip", [("key", .string(key))], folder: folder) }.value
            store.didWrite(touched: ["suggest/tidy.json"])
            var t = NexusStore.Toast(message: "Kept both: this pair won’t be suggested again")
            t.action = .init(label: "Undo", testId: "look-alike-undo") { [store] in
                // tidyUnskip came with the one task row (Dec 20 2026); a core from before it hasn't it, so the list is written here
                if (try? SharedBackend.shared.call("tidyUnskip", [("key", .string(key))], folder: folder)) == nil {
                    Self.unskip(key, folder)
                    SharedBackend.shared.changed(["suggest/tidy.json"])
                }
                store.reload()
                store.didWrite(touched: ["suggest/tidy.json"])
            }
            store.toast = t
        } catch {
            skipped.remove(key)
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    // the pairs he said aren't the same: Tidy up's list (nexus desktop/backend/src/tidy.rs, `suggest/tidy.json` {skipped: [key]})
    private static func skippedFile(_ folder: URL) -> URL { folder.appendingPathComponent("suggest/tidy.json") }

    static func readSkipped(_ folder: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: skippedFile(folder)),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return Set((o["skipped"] as? [String]) ?? [])
    }

    private static func unskip(_ key: String, _ folder: URL) {
        let left = readSkipped(folder).subtracting([key]).sorted()
        guard let data = try? JSONSerialization.data(withJSONObject: ["skipped": left]) else { return }
        try? data.write(to: skippedFile(folder), options: .atomic)
    }
}
