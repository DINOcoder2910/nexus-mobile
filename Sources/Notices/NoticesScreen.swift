import SwiftUI
import UserNotifications
import NexusCore

/// Notifications on the iPad and iPhone, in the laptop's layout of Dec 28 2026 (nexus desktop/src/notices/Notices.tsx): what this device
/// told him (NoticeBook: each device keeps its own). One bar (Today, Yesterday, Earlier), the day as a band across the top
/// (NoticesDay.swift), what still needs a press at the left with Claude's brief under it (NoticesBrief.swift), what came in at the right
/// in groups (NoticeRows.swift). On the iPhone, a narrow iPad and with very large text all of it is one scroll, in that order. It isn't
/// `Panes`: nothing here opens at the side, and Panes would put a column that has no room in a sheet.
struct NoticesScreen: View {
    @Environment(NexusStore.self) private var store
    @Environment(ReminderCenter.self) private var reminders
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.dynamicTypeSize) private var type
    @State private var model = NoticesModel()
    @State private var focus = FocusModel()
    @State private var width: CGFloat = 0
    @State private var modesOpen = false
    @State private var tab = NoticeGroups.Tab.today
    /// the one of Needs you with its buttons out
    @State private var pick: String?

    private var mode: String? { focus.now?.name }
    private var slim: Bool { Device.isPhone || across == .compact }
    /// the iPhone's own page: the day in the bar, sections that fold
    private var phone: Bool { Device.isPhone && across == .compact }
    private var twoColumns: Bool { !slim && width >= PanesPlan.wide && !type.isAccessibilitySize }
    private var leftWidth: CGFloat { min(480, max(340, (width * 0.36).rounded())) }

    /// what iOS lets Nexus do here
    private var refused: Bool { NoticeSeed.on ? NoticeSeed.which == "refused" : reminders.allowed == .denied }
    private var allowed: Bool {
        if NoticeSeed.on { return !refused }
        return reminders.allowed == .authorized || reminders.allowed == .provisional || reminders.allowed == .ephemeral
    }

    var body: some View {
        ScrollViewReader { scroll in
            Group {
                if width > 0 {
                    if twoColumns && !model.list.isEmpty { columns(scroll) } else { onePage(scroll) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(NoticesHead(phone: phone, title: headTitle, some: !model.list.isEmpty, choice: choice))
        .toolbar { bar }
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

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !model.list.isEmpty && !phone {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    if width >= 1000 { Text("Notifications").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 && !slim { tabs.frame(width: 320) } else { tabMenu }
                }
            }
        }
        if !slim && !model.list.isEmpty {
            if width >= 1200 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("What notifies you", action: settings).accessibilityIdentifier("notices-settings")
                }
            }
            ToolbarItem(placement: .topBarTrailing) { clear }
        }
        if store.snapshot.isDataFolder {
            ToolbarItem(placement: .topBarTrailing) { dnd }
            if !slim {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { modesOpen = true } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Focus modes")
                        .accessibilityIdentifier("notices-focus")
                }
            }
        }
        // what the bar has no room for
        if slim || width < 1200 || model.list.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { more }
        }
    }

    private var clear: some View {
        Button { Task { await model.clear(store) } } label: { Text("Clear") }
            .accessibilityLabel("Clear all")
            .accessibilityIdentifier("notices-clear")
    }

    private var dnd: some View {
        let on: Bool = focus.now?.modeId == "dnd"
        return Button {
            Task { await focus.set(store, on ? "focusOff" : "focusOn", on ? [] : [("id", .string("dnd"))]) }
        } label: { Image(systemName: on ? "moon.fill" : "moon") }
            .tint(on ? Theme.accent : nil)
            .accessibilityLabel("Do not disturb")
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityIdentifier("notices-dnd")
    }

    private var more: some View {
        Menu {
            if slim && store.snapshot.isDataFolder {
                Button { modesOpen = true } label: { Label("Focus modes", systemImage: "moon") }.accessibilityIdentifier("notices-focus")
            }
            Button(action: settings) { Label("What notifies you", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("notices-settings")
            if slim && !model.list.isEmpty {
                Button { Task { await model.clear(store) } } label: { Label("Clear all", systemImage: "trash") }.accessibilityIdentifier("notices-clear")
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("notices-more-menu")
    }

    /// "Today 15"
    private var headTitle: String { model.list.isEmpty ? "Notifications" : name(tab) }

    private func name(_ t: NoticeGroups.Tab) -> String { t == .today && model.cameToday > 0 ? "Today \(model.cameToday)" : t.name }

    private var choice: some View {
        Picker("Which day", selection: $tab) { ForEach(NoticeGroups.Tab.allCases, id: \.self) { Text(name($0)).tag($0) } }
    }

    private var tabs: some View { choice.pickerStyle(.segmented).accessibilityIdentifier("notices-tabs") }

    /// where the three don't fit: the open one, the others in its menu, and on an iPhone what page this is over it
    private var tabMenu: some View {
        Menu { choice } label: {
            VStack(spacing: 0) {
                if slim { Text("Notifications").font(.nx(.caption2)).foregroundStyle(Kit.muted) }
                HStack(spacing: 5) {
                    Text(name(tab)).font(.nx(.headline, .semibold))
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
                .foregroundStyle(Kit.ink)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Which day: \(name(tab))")
        .accessibilityIdentifier("notices-tabs")
    }

    // MARK: the page

    private func columns(_ scroll: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            state
            NoticesDay(model: model, tab: tab, width: width) { id in show(id, scroll) }
            HStack(spacing: 0) {
                ScrollView { left.padding(.vertical, space.partGap) }
                    .frame(width: leftWidth)
                    .accessibilityIdentifier("notices-left")
                Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
                ScrollView { cameIn(width - leftWidth - 1).padding(.vertical, space.partGap) }
                    .accessibilityIdentifier("notices-list")
            }
        }
    }

    private func onePage(_ scroll: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                state
                if !model.list.isEmpty {
                    NoticesDay(model: model, tab: tab, width: width) { id in show(id, scroll) }
                    if phone {
                        VStack(alignment: .leading, spacing: 6) {
                            left
                            cameIn(width)
                        }
                        .padding(.top, 6)
                        .padding(.bottom, PhonePlus.room)
                    } else {
                        VStack(alignment: .leading, spacing: space.partGap) {
                            left
                            Rectangle().fill(Kit.line).frame(height: 1)
                            cameIn(width)
                        }
                        .padding(.vertical, space.partGap)
                    }
                } else if model.loaded {
                    empty
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .accessibilityIdentifier("notices-list")
    }

    private var state: some View {
        NoticesState(focus: focus, refused: refused, off: !reminders.settings.on && !NoticeSeed.on)
    }

    private var left: some View {
        VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
            NoticeNeeds(list: model.needs, fresh: model.fresh, pick: $pick, shown: model.picked, acts: acts)
            if store.snapshot.isDataFolder { NoticesBrief(open: openClaude) }
        }
    }

    private func cameIn(_ room: CGFloat) -> some View {
        let shown: [NoticeGroups.Group] = model.groups.filter { NoticeGroups.tabOf($0.on, now: model.now) == tab }
        let wide: Bool = room - 2 * space.colPad >= 560 && !type.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 0) {
            if !phone { SectionTitle(title: "Came in").accessibilityAddTraits(.isHeader).accessibilityIdentifier("notices-came") }
            ForEach(shown) { g in
                if g.id != shown.first?.id && !phone { Rectangle().fill(Kit.line).frame(height: 1) }
                NoticeGroupView(group: g, wide: wide, dated: tab == .earlier, fresh: model.fresh, picked: model.picked, acts: acts)
            }
            if shown.isEmpty {
                Text(nothing).font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.top, 8).accessibilityIdentifier("notices-quiet")
            }
        }
        .padding(.horizontal, space.colPad)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nothing: String {
        if !NoticeGroups.came(model.list, in: tab, now: model.now).isEmpty { return "Everything that came in is under Needs you." }
        switch tab {
        case .today: return "Nothing has come in today."
        case .yesterday: return "Nothing came in yesterday."
        case .earlier: return "Nothing older is kept."
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: space.partGap) {
            EmptyNote(title: "Nothing has come in yet",
                      detail: "Your reminders, planned times, events and deadlines stay here once this \(Device.name) has told you.", icon: "bell")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("notices-none")
            Button("Choose what notifies you", action: settings).buttonStyle(NoticeButton(main: true))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("notices-choose")
            if store.snapshot.isDataFolder { NoticesBrief(open: openClaude) }
        }
        .padding(.vertical, space.partGap)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    // MARK: what a press does

    private var acts: NoticeActs {
        var a = NoticeActs(open: { n in self.open(n) }, done: { n in model.done(n, store) }, snooze: nil, dismiss: { n in model.dismiss(n) },
                           settings: { self.settings() })
        // one that iOS wouldn't let through again isn't offered
        if allowed { a.snooze = { n in self.later(n) } }
        return a
    }

    private func settings() {
        store.settingsFind = "reminders"
        go("nexus://screen/settings")
    }

    private func later(_ n: NoticeEntry) {
        Task { await model.snooze(n, store) }
    }

    /// A press on the band: its row, with its buttons if it needs him, out of its fold if it was in one.
    private func show(_ id: String, _ scroll: ScrollViewProxy) {
        if model.needs.contains(where: { $0.id == id }) {
            pick = id
        } else if let g = model.groups.first(where: { g in g.rows.contains { $0.id == id } || g.over.contains { $0.id == id } }) {
            // (a focus that ran over midnight is read on the day it ended)
            tab = NoticeGroups.tabOf(g.on, now: model.now)
        }
        model.picked = id
        Task { @MainActor in
            // the group opens first
            try? await Task.sleep(for: .milliseconds(120))
            // (its row's own word: its mark on the band, which scrolls with the page on an iPhone, has the bare id)
            withAnimation(Kit.spring) { scroll.scrollTo("row " + id, anchor: .center) }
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
        case "paying": go("nexus://paying")
        case "date": if let l = n.link { go(l) }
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

/// Over the band, only when there is something to say: iOS or Nexus lets nothing through, or a focus mode is on, with what it lets
/// through and Turn off.
struct NoticesState: View {
    let focus: FocusModel
    let refused: Bool
    /// Reminders are off in Nexus's own Settings
    let off: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across

    private var now: FocusModesView.Mode? { store.snapshot.isDataFolder ? focus.now : nil }
    private var note: String? { store.snapshot.isDataFolder ? focus.note : nil }

    var body: some View {
        if refused || off || now != nil || note != nil {
            VStack(alignment: .leading, spacing: 8) {
                if refused {
                    ProblemNote(what: "Notifications for Nexus are off in iOS Settings, so nothing comes on this \(Device.name).",
                                actionLabel: "Open Settings", id: "notices-refused") {
                        if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
                    }
                } else if off {
                    Text("Reminders are off in Nexus on this \(Device.name).").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("notices-state")
                }
                if let now { on(now) }
                if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Theme.late).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, space.colPad)
            .padding(.vertical, phone ? 4 : 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var phone: Bool { Device.isPhone && across == .compact }

    /// On the iPhone two lines: what comes through is said by VoiceOver and in the modes behind the moon.
    private func on(_ now: FocusModesView.Mode) -> some View {
        let why: String = focus.why.prefix(1).uppercased() + focus.why.dropFirst()
        let all: String = why + ". " + focus.through
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "moon.fill").font(.nx(.callout)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(now.name) is on").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                Text(phone ? why : all)
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .lineLimit(phone ? 1 : nil)
                    .accessibilityLabel(all)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("notices-focus-on")
            Button("Turn off") { Task { await focus.set(store, "focusOff", []) } }
                .buttonStyle(NoticeButton(main: true))
                .fixedSize()
                .accessibilityIdentifier("notices-focus-off")
        }
    }
}

/// The iPhone's bar: the day shown, its menu the other days.
private struct NoticesHead<Choice: View>: ViewModifier {
    let phone: Bool
    let title: String
    /// there are notices, so there are days to pick from
    let some: Bool
    let choice: Choice

    @ViewBuilder
    func body(content: Content) -> some View {
        if !phone {
            content
        } else if some {
            content.phoneHead(title, id: "notices-tabs", hint: "Which day") { choice }
        } else {
            content.phoneHead(title)
        }
    }
}
