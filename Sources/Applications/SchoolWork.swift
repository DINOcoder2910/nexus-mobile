import NexusCore
import SwiftUI

// A school's work as rows, on its page and beside the list: its tasks with what a next step can do, and what it asks him to tick off.

struct SchoolTasks: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let tasks: [NexusTask]
    var go: (Screen) -> Void
    /// Draft it: Claude with the words written
    var draft: (NexusTask) -> Void
    /// The facts: Since you applied
    var facts: () -> Void

    /// its open tasks
    static func open(_ s: School, _ store: NexusStore) -> [NexusTask] {
        let snap = store.snapshot
        return snap.order.compactMap { snap.tasks[$0] }.filter { $0.shows(in: s.id) && !$0.done && !$0.someday && !$0.isQuietAsk }
    }

    var body: some View {
        let result: String? = AppsResults.decision(s.raw)?.result
        ForEach(tasks.prefix(12)) { t in
            TaskRow(task: t, showWorkstream: false, showCrumb: false, compact: true)
            stepButton(t, s, result: result)
        }
        if tasks.count > 12 { Button("All \(tasks.count) tasks") { go(.workstream(s.id)) }.font(.nx(.subheadline)) }
    }

    /// Under a next step, as the laptop's school page has it: a word to the counsellor gets Draft it (Claude opens with the ask
    /// filled in, for him to send and then edit; Nexus never sends it), the letter of continued interest gets The facts (Since
    /// you applied, on the page).
    @ViewBuilder
    private func stepButton(_ t: NexusTask, _ s: School, result: String?) -> some View {
        if AppsDraft.drafts(step: t.step) && !t.done {
            Button { draft(t) } label: {
                Label("Draft it", systemImage: "square.and.pencil").font(.nx(.caption, .semibold))
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .padding(.leading, 34)
            .accessibilityIdentifier("school-task-voice")
        } else if AppsDraft.letter(step: t.step, result: result) && !t.done {
            Button { facts() } label: {
                Label("The facts", systemImage: "graduationcap").font(.nx(.caption, .semibold))
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .padding(.leading, 34)
            .accessibilityIdentifier("school-task-since")
        }
    }
}

/// Something it asks for, ticked with one press; held, it can be said not to be needed, or removed.
struct SchoolRequirementRow: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    let school: School
    let at: Int
    let q: Requirement

    var body: some View {
        let s = school, i = at
        return HStack(alignment: .center, spacing: 8) {
            Button { AppsData.shared.edit(store) { e, _ in try e.toggleRequirement(s, at: i) } } label: {
                Image(systemName: q.done ? "checkmark.circle.fill" : q.na ? "minus.circle" : "circle")
                    .foregroundStyle(q.done ? Theme.accent : .secondary).imageScale(.large)
                    .frame(width: max(32, space.tap), height: max(32, space.tap)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(q.t).accessibilityValue(q.done ? "done" : q.na ? "not needed" : "not done")
            VStack(alignment: .leading, spacing: 1) {
                Text(q.t).strikethrough(q.na).foregroundStyle(q.na ? .secondary : .primary)
                if !q.note.isEmpty { Text(written: q.note).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if !q.src.isEmpty, let u = URL(string: q.src) { Button { openURL(u) } label: { Image(systemName: "link").font(.nx(.caption)) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Open the source") }
        }
        .contextMenu {
            Button { AppsData.shared.edit(store) { e, _ in try e.toggleRequirement(s, at: i, na: true) } } label: { Label(q.na ? "Needed after all" : "Not needed", systemImage: "minus.circle") }
            Button(role: .destructive) { AppsData.shared.edit(store) { e, _ in try e.removeRequirement(s, at: i) } } label: { Label("Remove", systemImage: "trash") }
        }
    }
}
