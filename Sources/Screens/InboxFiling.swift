import SwiftUI
import NexusCore

/// The laptop's Inbox filing (Home.tsx InboxList / InboxScreen): each Inbox task gets "File in <subject>" when its words point at
/// one (where capture would land it now: a #tag or the subject's name in the title), a Move to… menu of every subject, and the
/// Inbox page gets "File N where they point". Each is one edit with Undo on the bar.
@MainActor
enum InboxFiling {
    /// The subject a task's title points at, or nil (the laptop's `guess_for`).
    static func guess(_ t: NexusTask, store: NexusStore) -> Workstream? {
        let s = store.snapshot
        let p = CaptureParse.parseLine(t.title, in: s, today: store.today, plan: nil, commands: false)
        guard p.kind == .task else { return nil }
        let l = CaptureParse.land(p, in: s)
        guard l.how == .tag || l.how == .words else { return nil }
        return l.workstream
    }

    /// Every subject that isn't parked, in the sidebar's order.
    static func subjects(_ s: Snapshot) -> [Workstream] {
        var out: [Workstream] = []
        for g in s.groups { for w in s.workstreams(in: g) where !w.parked { out.append(w) } }
        return out
    }

    /// The Inbox's open top-level tasks that point at a subject, with it.
    static func guessed(_ rows: [NexusTask], store: NexusStore) -> [(task: NexusTask, to: Workstream)] {
        var out: [(task: NexusTask, to: Workstream)] = []
        for t in rows where t.hasId { if let w = guess(t, store: store) { out.append((task: t, to: w)) } }
        return out
    }

    static func fileAll(_ rows: [NexusTask], store: NexusStore) {
        let g = guessed(rows, store: store)
        guard !g.isEmpty else { return }
        let moves: [(task: NexusTask, to: String?)] = g.map { (task: $0.task, to: Optional($0.to.id)) }
        store.moveTasks(moves, message: g.count == 1 ? "Filed 1 task" : "Filed \(g.count) tasks")
    }
}

/// "File in <subject>" (when its words point at one) and the Move to… menu, beside an Inbox task.
struct InboxFileControls: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    var compact = false

    var body: some View {
        let guess = InboxFiling.guess(task, store: store)
        let readOnly = store.snapshot.readOnlyReason != nil || !store.canEdit(task)
        HStack(spacing: 6) {
            if let w = guess {
                Button { store.moveTask(task, to: w.id) } label: {
                    HStack(spacing: 5) {
                        Circle().fill(store.color(workstream: w.id)).frame(width: 8, height: 8)
                        Text(compact ? w.name : "File in \(w.name)").lineLimit(1)
                    }
                    .font(.nx(.caption, .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("inbox-file")
                .accessibilityLabel("File in \(w.name)")
            }
            Menu {
                Section("Move to") {
                    ForEach(InboxFiling.subjects(store.snapshot)) { w in
                        Button { store.moveTask(task, to: w.id) } label: { Text(w.name) }
                    }
                }
            } label: {
                Image(systemName: "folder").font(.nx(.callout)).frame(width: 30, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("inbox-move")
            .accessibilityLabel("Move to…")
        }
        .disabled(readOnly)
    }
}

/// "File N where they point", shown when more than one Inbox task names its subject.
struct InboxFileAllButton: View {
    @Environment(NexusStore.self) private var store
    let rows: [NexusTask]

    var body: some View {
        let n = InboxFiling.guessed(rows, store: store).count
        if n > 1 {
            Button { InboxFiling.fileAll(rows, store: store) } label: {
                Label("File \(n) where they point", systemImage: "tray.and.arrow.up")
            }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("inbox-file-all")
        }
    }
}
