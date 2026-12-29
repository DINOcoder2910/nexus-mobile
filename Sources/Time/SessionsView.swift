import SwiftUI
import NexusCore

/// Time's Sessions tab (redrawn Dec 28 2026, the laptop's time/Sessions.tsx): this week, this month or all of them, by day, class or
/// task, with the hours added up, in the one table (DataTable, NexusCore SessionTable). The one he picks is at the side, or the
/// iPhone's page: its times and what got done are changed there, and it is resumed, opened or removed.
struct SessionsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @State private var rows: [SessionTable.Row] = []
    @State private var loaded = false
    @State private var picked: String?
    /// room for the time beside the name
    @State private var wide = true
    private var tracker: TimeTracker { .shared }
    private var slim: Bool { Device.isPhone || across == .compact }

    var body: some View {
        let spec = spec
        let days = TableState.of(spec.page).look(spec).group.first.map { $0.col == "on" && $0.by == "day" } ?? false
        Panes(picked: $picked) {
            DataTable(spec, rows: rows, loaded: loaded) { r in
                SessionMenu(entry: r.entry) { picked = r.id }
            } row: { r in
                SessionRow(entry: r.entry, showDay: !days, wide: wide) { picked = r.id }
            }
            .refreshable { store.reload() }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 520 } action: { wide = $0 }
        } side: { id in
            if let e = tracker.entries.first(where: { $0.id == id }) {
                SessionPicked(entry: e) { picked = $0 }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec, rows: rows, slim: slim) }
        }
        .onChange(of: tracker.entries, initial: true) { read() }
        .onChange(of: store.snapshot.loadedAt) { read() } // (a task renamed or moved)
    }

    private func read() {
        let s = store.snapshot, now = Date()
        // (the table sorts by day and keeps this order within one: the latest first there too)
        let latest = tracker.entries.sorted { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) }
        rows = latest.map { e in
            let place = TimeTracker.place(e, in: s)
            return SessionTable.Row(e, title: tracker.title(e, in: s), subject: s.workstreams[place] == nil ? nil : place, now: now)
        }
        loaded = true
        // (removed, here or on another device: nothing to stand beside the list any more)
        if let picked, !rows.contains(where: { $0.id == picked }) { self.picked = nil }
    }

    private var spec: TableSpec<SessionTable.Row> {
        let places = store.snapshot.groups.flatMap(\.workstreams).compactMap { store.workstream($0) }
        let columns = SessionTable.columns(subjects: places.map { TableOption($0.id, $0.name, mark: $0.color) })
        let views = SessionTable.views(today: store.today).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) }
        return TableSpec(page: "time-sessions", one: "session", many: "sessions", columns: columns, views: views, findPrompt: "Find a session",
                         open: { picked = $0.id }, empty: "Nothing tracked yet.",
                         framed: true, picked: picked, lineFrom: space.colPad + SessionRow.mark)
    }
}

/// A session in the list: a tap picks it; a swipe or a hold resumes or removes it.
struct SessionRow: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    let entry: TimeLog.Entry
    /// not under its day already
    let showDay: Bool
    let wide: Bool
    let pick: () -> Void
    private var tracker: TimeTracker { .shared }

    /// the dot and the gap after it
    static let mark: CGFloat = 18

    var body: some View {
        let one: Bool = wide && !type.isAccessibilitySize
        Button(action: pick) {
            HStack(spacing: Self.mark - 8) {
                Circle().fill(SessionRow.color(entry, store)).frame(width: 8, height: 8)
                if one { line } else { twoLines }
                long
            }
            .padding(.horizontal, space.colPad)
            .padding(.vertical, one ? 0 : 6)
            .frame(minHeight: max(space.tap, one ? space.row : space.row2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("session-row")
        .swipeActions(edge: .trailing) {
            if !entry.running { Button("Remove", role: .destructive) { tracker.remove(entry, store: store) } }
        }
        .swipeActions(edge: .leading) {
            if tracker.canResume(entry, store: store) { Button("Resume") { tracker.resume(entry, store: store) }.tint(Theme.accent) }
        }
        .contextMenu { SessionMenu(entry: entry, change: pick) }
    }

    private var title: some View {
        Text(written: tracker.title(entry, in: store.snapshot), links: false).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
    }
    @ViewBuilder private var note: some View {
        if let n = entry.note { Text(written: n, links: false).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
    }
    private var when: some View {
        Text(SessionRow.when(entry, day: showDay)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
    }

    private var line: some View {
        HStack(spacing: 12) {
            title.lineLimit(1).layoutPriority(1)
            note
            Spacer(minLength: 4)
            when.fixedSize()
        }
    }
    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            title.lineLimit(2).multilineTextAlignment(.leading)
            when
            note
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var long: some View {
        Group {
            if entry.running { TimerClock(entry: entry).foregroundStyle(Theme.accent) } else {
                Text(TimeLog.spentOrZero(entry.seconds())).monospacedDigit().foregroundStyle(Kit.ink)
            }
        }
        .font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
        .frame(minWidth: 58, alignment: .trailing)
    }

    /// "Sun 27 Dec · 10:15 – 11:20"
    static func when(_ e: TimeLog.Entry, day: Bool) -> String {
        let on: String = day ? (e.startDate.map { Days.label(Days.today(now: $0)) + " · " } ?? "") : ""
        return on + TimeLog.hm(e.start) + " – " + (e.end.map { TimeLog.hm($0) } ?? "now")
    }

    @MainActor static func color(_ e: TimeLog.Entry, _ store: NexusStore) -> Color {
        let place = TimeTracker.place(e, in: store.snapshot)
        return store.snapshot.workstreams[place] == nil ? Kit.faint : store.color(workstream: place)
    }
}

struct SessionMenu: View {
    @Environment(NexusStore.self) private var store
    let entry: TimeLog.Entry
    let change: () -> Void

    var body: some View {
        let tracker = TimeTracker.shared
        if tracker.canResume(entry, store: store) { Button { tracker.resume(entry, store: store) } label: { Label("Resume", systemImage: "play") } }
        Button(action: change) { Label("Change its times", systemImage: "clock") }
        if !entry.running {
            Button(role: .destructive) { tracker.remove(entry, store: store) } label: { Label("Remove", systemImage: "trash") }
        }
    }
}
