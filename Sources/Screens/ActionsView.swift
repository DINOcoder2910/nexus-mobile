import SwiftUI
import NexusCore

/// History (Dec 10 2026, his "one history of changes, outside Settings"; was Settings › Actions and Settings › Claude's Duet changes),
/// as on the laptop (nexus desktop/src/screens/Actions.tsx): every change in one list, newest first, a heading for each day: what you
/// did on every device (a tick, a question's Done or Hard, a habit…) and what each Claude did, each with Undo, which puts back just
/// that change, and each Nexus update (the features this device gained, WhatsNew's list from docs/features.json). The list and the
/// undo are the shared backend's (`actions`, `actionUndo`, backend actions.rs). In the iPad sidebar's foot, the iPhone's More, Go anywhere.
struct ActionsView: View {
    @Environment(NexusStore.self) private var store

    struct Item: Identifiable, Equatable {
        let id: String
        let t: String
        let device: String
        let words: String
        let claude: Bool
        let task: String
        let undone: Bool
        let canUndo: Bool
        /// a Nexus update: a feature this device gained that day (no Undo, no time)
        var update = false
        /// what sync put right by itself when a file changed on two devices at once (undone on the laptop, whose trash has both versions)
        var sync = false
    }
    enum Show: String, CaseIterable { case all = "All", you = "You", claude = "Claude", nexus = "Nexus updates" }
    struct Day: Identifiable {
        let id: String
        var rows: [Item]
    }

    /// the kind to show first (Settings › Claude's What Claude did opens on Claude)
    var start: Show = .all
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's days, kept as he left them
    private let folds = PhoneFolds("history")
    @State private var about = false
    @State private var items: [Item]?
    @State private var fixes: [Item] = []
    @State private var total = 0
    @State private var limit = 100
    @State private var show: Show?
    @State private var busy = false
    @State private var note: String?

    private var phone: Bool { Device.isPhonePage(across) }
    private static let explains = "What you did on any device, what Claude did, what sync put right by itself, and each Nexus update. Undo puts back just that one change; if you changed the same thing again since, it says so and leaves it. Sync's own fixes are undone on the laptop."

    var body: some View {
        let showing = Binding(get: { show ?? start }, set: { show = $0 })
        let list = rows(showing.wrappedValue)
        List(plain: phone) {
            if phone {
                PhoneSwitch(items: Show.allCases.map { PhoneSwitch<Show>.Item(value: $0, title: $0.rawValue, id: "actions-show-\($0)") }, selection: showing, id: "actions-show")
                    .flatRow(true, line: false, top: 0, bottom: 0, edge: 0)
            } else {
                Section {
                    Picker("Show", selection: showing) { ForEach(Show.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("actions-show")
                } footer: {
                    Text(Self.explains)
                }
            }
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(.secondary).flatRow(phone, line: false) }
            if items == nil {
                LoadingNote(what: "Reading what changed").flatRow(phone, line: false)
            } else if list.isEmpty {
                Text(showing.wrappedValue == .nexus ? "No Nexus updates in the last \(WhatsNew.days) days."
                     : "Nothing yet. When you tick a task, mark a question Done or Hard, or log a habit, or a Claude changes something, it shows here with Undo.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("actions-none")
                    .flatRow(phone, line: false)
            }
            ForEach(days(list)) { day in
                if phone {
                    FoldHead(day.id, count: "\(day.rows.count)", held: folds(day.id)).flatRow(true, line: false)
                    if folds(day.id).wrappedValue { ForEach(day.rows) { row($0).flatRow(true, top: 7, bottom: 7) } }
                } else {
                    Section(day.id) { ForEach(day.rows) { row($0) } }
                }
            }
            if total > (items?.count ?? 0) && showing.wrappedValue != .nexus {
                Button("Show more") { limit += 200; Task { await load() } }.accessibilityIdentifier("actions-more").flatRow(phone, line: false)
            }
        }
        .flatOnPhone(phone)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(phone ? .inline : .automatic)
        .phoneName("History", taken: 60)
        .toolbar {
            if phone {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { about = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("About History")
                        .accessibilityIdentifier("history-about")
                        .popover(isPresented: $about) {
                            Text(Self.explains).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(width: 280, alignment: .leading).padding(16)
                                .presentationCompactAdaptation(.popover)
                        }
                }
            }
        }
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    /// what one kind shows: the actions, the Nexus updates, or both by time
    private func rows(_ s: Show) -> [Item] {
        let acts = (items ?? []).filter { s == .all || (s == .claude) == $0.claude }
        let ups = s == .all || s == .nexus ? Self.updates(today: store.today) : []
        if s == .nexus { return ups }
        if s != .all { return acts }
        // beside the actions: the updates in the same stretch of days (all of the last month when every action is shown)
        let oldest = total > (items?.count ?? 0) ? acts.last?.t ?? "" : ""
        let since: Date = oldest.isEmpty ? .distantPast : Self.date(oldest)
        return (acts + ups.filter { $0.t >= oldest } + fixes.filter { Self.date($0.t) >= since }).sorted { Self.date($0.t) > Self.date($1.t) }
    }

    /// the features this device gained in the last month, each a row on the day it shipped
    @MainActor static func updates(today: String) -> [Item] {
        let from = Days.add(today, -WhatsNew.days)
        return WhatsNew.mine.filter { $0.added >= from && $0.added <= today }.sorted { $0.added > $1.added }.map {
            Item(id: "update-" + $0.id, t: noon($0.added), device: "Nexus update", words: $0.name, claude: false, task: "", undone: false, canUndo: false, update: true)
        }
    }
    private static func noon(_ day: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        guard let d = f.date(from: day + " 12:00") else { return day }
        return ISO8601DateFormatter().string(from: d)
    }
    private static func date(_ iso: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) ?? .distantPast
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
        Group {
            // the time and who over the words on the iPhone: in one line the words had a column a word wide
            if Device.isPhone && r.update {
                // (an update's whole row opens What's new: its own button left the name half a row, beside the row's arrow)
                NavigationLink { WhatsNewView() } label: {
                    VStack(alignment: .leading, spacing: 3) { who(r); words(r) }
                }
                .accessibilityIdentifier("history-update-open")
            } else if Device.isPhone {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) { if !r.update { time(r) }; who(r) }
                        words(r)
                    }
                    Spacer(minLength: 6)
                    act(r)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    time(r).frame(minWidth: 38, alignment: .leading)
                    who(r).frame(minWidth: 70, alignment: .leading)
                    words(r)
                    Spacer(minLength: 6)
                    act(r)
                }
            }
        }
        .font(.nx(.callout))
        .foregroundStyle(r.undone ? .secondary : .primary)
    }

    private func time(_ r: Item) -> some View {
        Text(r.update ? "" : String(DuetChangesSection.when(r.t, today: store.today).suffix(5)))
            .font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
    }

    private func who(_ r: Item) -> some View {
        Label { Text(r.device) } icon: {
            if r.claude { Image(systemName: "sparkles") } else if r.update { Image(systemName: "paperplane") } else if r.sync { Image(systemName: "arrow.triangle.2.circlepath") }
        }
        .labelStyle(.titleAndIcon)
        .font(.nx(.caption)).foregroundStyle(r.claude ? Color.accentColor : .secondary)
        .accessibilityIdentifier("action-who")
    }

    @ViewBuilder
    private func words(_ r: Item) -> some View {
        if !r.task.isEmpty, let t = store.task(r.task) {
            Button { store.open(t) } label: { Text(r.words).strikethrough(r.undone).multilineTextAlignment(.leading) }
                .buttonStyle(.borderless)
        } else {
            Text(r.words).strikethrough(r.undone).multilineTextAlignment(.leading)
        }
    }

    /// Undo, or the update's What's new
    @ViewBuilder
    private func act(_ r: Item) -> some View {
        if r.update {
            NavigationLink { WhatsNewView() } label: { Label("What's new", systemImage: "sparkles") }
                .softButton().controlSize(.small)
                .accessibilityIdentifier("history-update-open")
        } else if r.undone {
            Text("Undone").font(.nx(.caption)).foregroundStyle(.secondary)
        } else if r.canUndo && phone {
            Button { Task { await undo(r) } } label: {
                Text("Undo").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    .padding(.leading, 10).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(busy || store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("action-undo-\(r.id)")
        } else if r.canUndo {
            Button { Task { await undo(r) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .softButton().controlSize(.small)
                .disabled(busy || store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("action-undo-\(r.id)")
        }
    }

    private static let devices = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone", "android": "Android"]
    private static func who(_ by: String) -> String {
        switch by { case "claude-duet": return "Duet"; case "panel": return "Claude here"; case "nexus-claude": return "Claude on the G14"; case "claude-code": return "Claude Code"; default: return "Claude" }
    }

    /// the newest `limit` actions, and how many are kept (Claude › What it did reads them here too)
    static func read(_ folder: URL, limit: Int) async throws -> (items: [Item], total: Int) {
        let v = try await Task.detached(priority: .userInitiated) {
            try SharedBackend.shared.call("actions", [("limit", .number(Double(limit)))], folder: folder)
        }.value
        var out: [Item] = []
        for a in v["actions"]?.array ?? [] {
            guard let id = a["id"]?.string else { continue }
            let claude = a["who"]?.string == "claude"
            let dev = a["device"]?.string ?? ""
            out.append(Item(id: id, t: a["t"]?.string ?? "", device: claude ? who(a["by"]?.string ?? "") : devices[dev] ?? dev,
                            words: a["words"]?.string ?? "", claude: claude, task: a["task"]?.string ?? "",
                            undone: a["undone"]?.bool ?? false, canUndo: a["canUndo"]?.bool ?? false))
        }
        return (out, Int(v["total"]?.number ?? 0))
    }

    /// why they couldn't be read (a core older than Actions answers "unknown command")
    static func problem(_ error: Error) -> String {
        "\(error)".hasPrefix("unknown command") ? "History needs the newer Nexus core: reinstall Nexus on this \(Device.name)." : "Couldn't read History: \(error)"
    }

    private func load() async {
        guard store.snapshot.isDataFolder else { items = []; return }
        // (sync's own fixes, under All: Settings › Sync's Fixed by itself)
        fixes = await SyncFixesSection.load(folder: store.folder, limit: 30).map {
            Item(id: "fix:" + $0.id, t: $0.at, device: "Sync", words: $0.words, claude: false, task: "", undone: $0.undone, canUndo: false, sync: true)
        }
        do {
            let r = try await Self.read(store.folder, limit: limit)
            items = r.items
            total = r.total
            note = nil
        } catch {
            items = []
            note = Self.problem(error)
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
