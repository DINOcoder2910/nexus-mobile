import SwiftUI
import NexusCore

/// Claude › What it did (Dec 28 2026, the laptop's desktop/src/claude/Did.tsx): Claude's days, a line for each change with its Undo. Who
/// did it shows only when more than one Claude did something; then the bar's menu shows one of them alone. The rows are History's own
/// (ActionsView.read), which keeps what he did himself and the Nexus updates too: the last line opens it.
struct ClaudeDid: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var items: [ActionsView.Item]?
    /// how many actions were read, his own among them, and how many are kept
    @State private var read = 0
    @State private var total = 0
    @State private var limit = 200
    /// the one Claude to show; nil: every one
    @State private var only: String?
    @State private var busy = false
    @State private var note: String?

    private struct Day: Identifiable {
        let id: String
        var rows: [ActionsView.Item]
    }

    /// the Claudes that did something, in the order they last did
    private var who: [String] {
        var out: [String] = []
        for i in items ?? [] where !out.contains(i.device) { out.append(i.device) }
        return out
    }

    private var days: [Day] {
        var out: [Day] = []
        for r in items ?? [] where only == nil || r.device == only {
            let d = ActionsView.day(r.t, today: store.today)
            if out.last?.id == d { out[out.count - 1].rows.append(r) } else { out.append(Day(id: d, rows: [r])) }
        }
        return out
    }

    var body: some View {
        let who = who, days = days
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.top, space.colPad) }
                if items == nil {
                    LoadingNote(what: "Reading what Claude did").padding(.top, space.colPad)
                } else if days.isEmpty && note == nil {
                    Text("Nothing yet. What a Claude changes shows here, with Undo.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .padding(.top, space.colPad)
                        .accessibilityIdentifier("actions-none")
                }
                ForEach(days) { d in
                    ClaudeGroupHead(name: d.id, count: d.rows.count)
                    ForEach(d.rows) { r in
                        ClaudeDidRow(row: r, who: who.count > 1 && only == nil, busy: busy) { undo(r) }
                    }
                }
                if items != nil { foot }
            }
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .padding(.bottom, Device.isPhone ? 90 : 56)
        }
        .toolbar {
            if who.count > 1 { ToolbarItem(placement: .topBarTrailing) { pick(who) } }
        }
        .task(id: store.snapshot.loadedAt) { await load() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("claude-did-list")
    }

    private func pick(_ who: [String]) -> some View {
        Menu {
            Picker("Which Claude", selection: $only) {
                Text("Every Claude").tag(String?.none)
                ForEach(who, id: \.self) { Text($0).tag(String?.some($0)) }
            }
        } label: {
            Label(only ?? "Every Claude", systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityLabel("Which Claude: \(only ?? "every one")")
        .accessibilityIdentifier("claude-did-who")
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 0) {
            if total > read {
                Button("Show more") { limit += 300; Task { await load() } }
                    .frame(minHeight: space.tap)
                    .accessibilityIdentifier("actions-more")
            }
            NavigationLink { ActionsView() } label: {
                Text("What you did and Nexus updates are in History").multilineTextAlignment(.leading)
                    .frame(minHeight: space.tap)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Kit.muted)
            .accessibilityIdentifier("claude-did-history")
        }
        .buttonStyle(.plain)
        .font(.nx(.footnote, .medium))
        .foregroundStyle(Theme.claude)
        .padding(.top, space.partGap)
    }

    private func load() async {
        guard store.snapshot.isDataFolder else { items = []; return }
        do {
            let r = try await ActionsView.read(store.folder, limit: limit)
            let claude = r.items.filter(\.claude)
            items = claude
            read = r.items.count
            total = r.total
            note = nil
            if let o = only, !claude.contains(where: { $0.device == o }) { only = nil }
        } catch {
            items = []
            note = ActionsView.problem(error)
        }
    }

    private func undo(_ r: ActionsView.Item) {
        Task {
            busy = true
            defer { busy = false }
            await store.undoAction(r.id)
            await load()
        }
    }
}

/// A group's name over its rows, with how many or a quiet word on it ("on the G14, also while the laptop is shut").
struct ClaudeGroupHead: View {
    let name: String
    var count: Int?
    var note = ""
    @Environment(\.space) private var space

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) { title; quiet.lineLimit(1) }
            VStack(alignment: .leading, spacing: 1) { title; quiet }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, space.partGap)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: some View { Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
    private var quiet: some View {
        Text(count.map { "\($0)" } ?? note).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
    }
}

/// One thing a Claude did: when, what (a task's opens it), who when there are several, and Undo.
private struct ClaudeDidRow: View {
    let row: ActionsView.Item
    let who: Bool
    let busy: Bool
    let undo: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .footnote) private var times: CGFloat = 62

    private var across: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if across {
                time.frame(width: times, alignment: .leading)
                words.frame(maxWidth: .infinity, alignment: .leading)
                if who { by }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    words
                    HStack(spacing: 6) { time; if who { by } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            act
        }
        .padding(.vertical, 4)
        .frame(minHeight: across ? space.row : space.row2)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1).accessibilityHidden(true) }
    }

    private var time: some View {
        Text(String(DuetChangesSection.when(row.t, today: store.today).suffix(5)))
            .font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
    }

    private var by: some View {
        Text(row.device).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("action-who")
    }

    @ViewBuilder private var words: some View {
        let said = Text(row.words).font(.nx(.subheadline)).strikethrough(row.undone).foregroundStyle(row.undone ? Kit.muted : Kit.ink)
        if !row.task.isEmpty, let t = store.task(row.task) {
            Button { store.open(t) } label: {
                said.multilineTextAlignment(.leading).frame(minHeight: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the task")
        } else {
            said.fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var act: some View {
        if row.undone {
            Text("Undone").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } else if row.canUndo {
            Button(action: undo) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.uturn.backward").accessibilityHidden(true)
                    Text("Undo")
                }
                .font(.nx(.footnote, .medium))
                .foregroundStyle(Kit.ink)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy || store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("action-undo-\(row.id)")
        }
    }
}
