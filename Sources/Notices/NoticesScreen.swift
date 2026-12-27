import SwiftUI
import UserNotifications
import NexusCore

/// Notifications on the iPad and iPhone, as the laptop's catch-up of Dec 23 2026 (nexus desktop/src/notices/Notices.tsx): what this
/// device told him (NoticeBook: each device keeps its own). On top whether things come through and the focus mode on now, then what
/// still needs a press, today on one line (NoticesDay.swift), and the notices in groups by when they came (NoticeRows.swift). The
/// focus modes are one press away in a sheet (FocusModesView.swift). Claude's brief and what it did are in the Claude place since
/// Dec 21 2026; the row at the foot opens it.
struct NoticesScreen: View {
    @Environment(NexusStore.self) private var store
    @Environment(ReminderCenter.self) private var reminders
    @Environment(\.openURL) private var openURL
    @State private var model = NoticesModel()
    @State private var focus = FocusModel()
    @State private var room: CGFloat = 0
    @State private var modesOpen = false

    private var edge: CGFloat { room < 600 ? 16 : 28 }
    private var width: CGFloat { max(0, min(980, room - 2 * edge)) }
    private var mode: String? { focus.now?.name }

    /// what iOS lets Nexus do here
    private var refused: Bool { NoticeSeed.on ? NoticeSeed.which == "refused" : reminders.allowed == .denied }
    private var allowed: Bool {
        if NoticeSeed.on { return !refused }
        return reminders.allowed == .authorized || reminders.allowed == .provisional || reminders.allowed == .ephemeral
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if width > 0 { page(scroll) }
                }
                .frame(width: width, alignment: .leading)
                // (the iPhone's big title gives its own room; under the iPad's tab row the first line needs some)
                .padding(.top, Device.isPhone ? 4 : 20)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("notices-list")
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .background(Kit.page)
        .navigationTitle("Notifications")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !model.list.isEmpty {
                    Button { Task { await model.clear(store) } } label: { Text("Clear") }
                        .accessibilityLabel("Clear all")
                        .accessibilityIdentifier("notices-clear")
                }
            }
        }
        .sheet(isPresented: $modesOpen) { FocusModesSheet(model: focus) }
        .task(id: store.snapshot.loadedAt) {
            await model.load(store, mode: mode)
            await focus.load(store)
            await ClaudeNow.shared.ensure(store)
        }
        .task {
            // a planned one comes while he looks
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                await model.load(store, mode: mode)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NoticeBook.changed)) { _ in
            Task { await model.load(store, mode: mode) }
        }
        .onChange(of: focus.now?.name) { _, name in model.sort(store, mode: name) }
    }

    @ViewBuilder
    private func page(_ scroll: ScrollViewProxy) -> some View {
        NoticesHead(focus: focus, refused: refused, allowed: allowed, off: !reminders.settings.on && !NoticeSeed.on, modes: { modesOpen = true })
        if !model.needs.isEmpty { NoticeNeeds(list: model.needs, wide: width >= 640, acts: acts) }
        NoticesDay(model: model, width: width) { id in show(id, scroll) }
        if model.loaded {
            if model.list.isEmpty { empty } else { history }
        }
        NoticesFoot(settings: { store.settingsFind = "reminders"; go("nexus://screen/settings") }, claude: openClaude)
    }

    @ViewBuilder
    private var history: some View {
        if model.cameToday == 0 {
            Text("Nothing came in today.").font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("notices-quiet")
        }
        VStack(alignment: .leading, spacing: 20) {
            ForEach(model.groups) { g in
                NoticeGroupView(group: g, wide: width >= 700, fresh: model.fresh, picked: model.picked, acts: acts)
            }
        }
    }

    private var empty: some View {
        EmptyNote(title: "Nothing came in today",
                  detail: "Your reminders, planned times, events and deadlines stay here once this \(Device.name) has told you.", icon: "bell")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("notices-none")
    }

    private var acts: NoticeActs {
        var a = NoticeActs(open: { n in self.open(n) }, done: { n in model.done(n, store) }, snooze: nil, dismiss: { n in model.dismiss(n) })
        // one that iOS wouldn't let through again isn't offered
        if allowed { a.snooze = { n in self.later(n) } }
        return a
    }

    private func later(_ n: NoticeEntry) {
        Task { await model.snooze(n, store) }
    }

    /// Its row, opened if it was folded away.
    private func show(_ id: String, _ scroll: ScrollViewProxy) {
        model.picked = id
        Task { @MainActor in
            // the group opens first
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(Kit.spring) { scroll.scrollTo(id, anchor: .center) }
            try? await Task.sleep(for: .seconds(2))
            if model.picked == id { withAnimation(.easeOut(duration: 0.3)) { model.picked = nil } }
        }
    }

    private func go(_ link: String) { if let u = URL(string: link) { openURL(u) } }

    private func openClaude() {
        ClaudePlaceRoute.shared.tab = .today
        go("nexus://screen/claude")
    }

    private func open(_ n: NoticeEntry) {
        switch n.kind {
        case "event": go("nexus://calendar")
        case "claude", "sweep": openClaude()
        case "timer": go("nexus://screen/time")
        case "live": go("nexus://recordings")
        case "page": if let u = PageAlerts.tap(n.link ?? PageAlerts.listLink) { openURL(u) }
        default:
            if n.tasks.count > 1 { go("nexus://today"); return }
            guard let id = n.tasks.first else { return }
            if store.task(id) != nil { store.openTaskId = id } else { store.toast = .init(message: "That task isn't in Nexus any more.") }
        }
    }
}

/// The page's first line: whether things come through, or the mode on now with what it lets through, and the two presses for it.
struct NoticesHead: View {
    let focus: FocusModel
    let refused: Bool
    let allowed: Bool
    /// Reminders are off in Nexus's own Settings
    let off: Bool
    let modes: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if refused {
                ProblemNote(what: "Notifications for Nexus are off in iOS Settings, so nothing comes on this \(Device.name).",
                            actionLabel: "Open Settings", id: "notices-refused") {
                    if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
                }
            }
            if store.snapshot.isDataFolder {
                if let now = focus.now { on(now) } else { free }
                if let note = focus.note { Text(note).font(.nx(.footnote)).foregroundStyle(Theme.late) }
            }
        }
    }

    private func on(_ now: FocusModesView.Mode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "moon.fill").font(.system(size: 17)).foregroundStyle(Theme.accent).frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(now.name) is on").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    Text(focus.why.prefix(1).uppercased() + focus.why.dropFirst() + ". " + focus.through)
                        .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("notices-focus-on")
            }
            FlowRow(spacing: 8) {
                Button("Turn off") { set("focusOff", []) }.buttonStyle(NoticeButton(main: true)).accessibilityIdentifier("notices-focus-off")
                modesButton
            }
            .padding(.leading, 36)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.accentWash)
    }

    private var free: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let words {
                Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notices-state")
            }
            FlowRow(spacing: 8) {
                Button { set("focusOn", [("id", .string("dnd"))]) } label: { Label("Do not disturb", systemImage: "moon") }
                    .buttonStyle(NoticeButton(main: true))
                    .accessibilityIdentifier("notices-dnd")
                modesButton
            }
        }
    }

    /// nothing is said until it is known
    private var words: String? {
        if refused || !focus.loaded { return nil }
        if off { return "Reminders are off in Nexus on this \(Device.name)." }
        return allowed ? "Everything comes through as it happens." : nil
    }

    private var modesButton: some View {
        Button("Focus modes", action: modes).buttonStyle(NoticeButton()).accessibilityIdentifier("notices-focus")
    }

    private func set(_ cmd: String, _ args: [(String, JSONValue)]) {
        Task { await focus.set(store, cmd, args) }
    }
}

/// The foot: what notifies him, and the way to what Claude did.
struct NoticesFoot: View {
    let settings: () -> Void
    let claude: () -> Void
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Rectangle().fill(Kit.line).frame(height: 1)
            if store.snapshot.isDataFolder {
                row("Claude’s brief and what it did", line, "sparkles", Theme.claude, claude).accessibilityIdentifier("notices-claude")
            }
            row("Choose what notifies you", "In Settings, Reminders", "slider.horizontal.3", Kit.muted, settings).accessibilityIdentifier("notices-settings")
        }
    }

    private func row(_ title: String, _ detail: String, _ icon: String, _ tint: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body)).foregroundStyle(Kit.ink)
                    Text(detail).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "2 need you · 3 done for you today", or where they are
    private var line: String {
        let needs = now.needsToday(store.today).count
        let did = now.doneToday(store.today)
        var parts: [String] = []
        if needs > 0 { parts.append("\(needs) need\(needs == 1 ? "s" : "") you") }
        if did > 0 { parts.append("\(did) done for you today") }
        return parts.isEmpty ? "In Claude: the brief, what it did with Undo, what runs on its own" : parts.joined(separator: " · ")
    }
}
