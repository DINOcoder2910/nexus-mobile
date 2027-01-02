import SwiftUI
import NexusCore

/// Go: the iPhone's launch grid, his "simple view on the phone to launch features" (Dec 10 2026). Big buttons do a thing at once
/// (capture, a task, say it, the one box where a feature's name and Tab does it), the timer or Start studying under them, then a
/// tile for every place More listed, in three groups. Hold a tile to hide it; the foot shows them again. NexusCore `Launcher`
/// keeps the order, the hidden tiles and the widget's links. It knows nothing of the tab bar: `open` shows a screen.
///
/// Place tiles carry the sidebar's ids ("sidebar-Study", "sidebar-mail") so the phone tests that tapped More's rows find them here;
/// the big buttons are "launch-…". No id on the scroll view or the grid's stacks: a container's id would be taken by every tile.
struct PhoneLauncher: View {
    let open: (Screen) -> Void

    var body: some View {
        ScrollView {
            PhoneLauncherGrid(open: open)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 96) // clear of the floating buttons
        }
        .background(Kit.page)
        .navigationTitle("Go")
    }
}

/// The tiles only (no scroll view, no title), for a tab root that puts its own things above or below them.
struct PhoneLauncherGrid: View {
    let open: (Screen) -> Void
    /// places the tab root already shows elsewhere (the iPhone's Today, Calendar and Study tabs): left out, and not "hidden"
    var skip: Set<String> = []
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @State private var timer = TimeTracker.shared
    @AppStorage("launcherHidden") private var hiddenRaw = ""

    /// about four across on the iPhone, more on the iPad
    private let columns = [GridItem(.adaptive(minimum: 72, maximum: 120), spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if canWrite { actions }
            nowRow
            ForEach(Launcher.groups) { g in
                let tiles = g.ids.compactMap(place).filter { !hidden.contains($0.id) && !skip.contains($0.id) }
                if !tiles.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(g.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(tiles) { t in tile(t) }
                        }
                    }
                }
            }
            if !hidden.isEmpty { hiddenFoot }
        }
        .task(id: store.snapshot.loadedAt) { await ClientsLibrary.shared.load(store.folder) }
    }

    private var hidden: Set<String> { Launcher.hidden(hiddenRaw) }
    private var canWrite: Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    // MARK: the big buttons

    private var actions: some View {
        HStack(spacing: 10) {
            // one Capture box (Dec 10 2026): a task, an idea, a photo, a project's note; Claude sorts it. Photo opens it on the camera.
            big("Capture", "plus", id: "launch-capture") { store.capture = .init(workstream: nil, parent: nil, plan: nil) }
            big("Photo", "camera", id: "launch-photo") { store.capture = .init(workstream: nil, parent: nil, plan: nil, camera: true) }
            big("Say it", "mic", id: "launch-sayit") { store.sayIt = true }
            big("Find", "magnifyingglass", id: "launch-search") { store.goAnywhere = true }
        }
    }

    private func big(_ title: String, _ icon: String, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.nx(.title3, .semibold))
                Text(title).font(.nx(.caption, .semibold)).lineLimit(1)
            }
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    // MARK: the timer, or Start studying

    @ViewBuilder private var nowRow: some View {
        if let c = timer.current {
            HStack(spacing: 12) {
                TimerDot()
                VStack(alignment: .leading, spacing: 2) {
                    Text(timer.title(c, in: store.snapshot)).font(.nx(.body, .semibold)).lineLimit(1)
                    TimerClock(entry: c).font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button { timer.stop(store: store) } label: {
                    Label("Stop", systemImage: "stop.fill").font(.nx(.subheadline, .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("launch-timer-stop")
            }
            .padding(12)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("launch-timer")
        } else if canWrite && StudyLibrary.shared.hasStudy {
            NavigationLink { StudyBlockView(workstreamId: nil, start: true) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle.fill").font(.nx(.title2)).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start studying").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                        Text("Nexus picks the subject and starts the timer").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                }
                .padding(12)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("launch-study")
        }
    }

    // MARK: the places

    struct Tile: Identifiable {
        let id: String
        let title: String
        let icon: String
        var count: Int? = nil
        /// the sidebar row's id when it isn't "sidebar-<title>"
        var ax: String? = nil
        var screen: Screen? = nil
    }

    /// A place's tile, or nil where the place isn't on this phone (no study, no applications, sample data).
    private func place(_ id: String) -> Tile? {
        let s = store.snapshot
        let p = store.planning
        let data = s.isDataFolder
        switch id {
        case "today": return Tile(id: id, title: "Today", icon: "sun.max", count: p.todayPlan.count, screen: .today)
        case "tasks": return Tile(id: id, title: "Tasks", icon: "checklist", screen: .tasks)
        case "calendar": return Tile(id: id, title: "Calendar", icon: "calendar", screen: .calendar)
        case "inbox": return data ? Tile(id: id, title: "Inbox", icon: "tray", count: p.openCount(nil), screen: .inbox) : nil
        case "planner": return Tile(id: id, title: "Planner", icon: "rectangle.split.3x1", screen: .planner)
        case "habits": return data ? Tile(id: id, title: "Habits", icon: "leaf", ax: "sidebar-habits", screen: .habits) : nil
        case "stickies": return data ? Tile(id: id, title: "Sticky notes", icon: "note.text", ax: "sidebar-stickies", screen: .stickyNotes) : nil
        case "printer": return data ? Tile(id: id, title: "3D printer", icon: "printer", ax: "sidebar-printer", screen: .printer) : nil
        case "wallet": return data ? Tile(id: id, title: "Wallet", icon: "wallet.pass", ax: "sidebar-wallet", screen: .wallet) : nil
        case "travel": return Tile(id: id, title: "Travel", icon: "airplane", ax: "sidebar-travel", screen: .travel)
        case "smarthome": return data ? Tile(id: id, title: "Smart home", icon: "lightbulb.2", ax: "sidebar-smarthome", screen: .smartHome) : nil
        case "workshop": return data ? Tile(id: id, title: "Workshop", icon: "cube", ax: "sidebar-workshop", screen: .workshop("")) : nil
        case "time": return data ? Tile(id: id, title: "Time", icon: "timer", screen: .time) : nil
        case "someday": return data ? Tile(id: id, title: "Someday", icon: "moon.zzz", screen: .someday) : nil
        case "study": return data && StudyLibrary.shared.hasStudy ? Tile(id: id, title: "Study", icon: "rectangle.on.rectangle.angled", count: StudyLibrary.shared.dueTotal, screen: .study) : nil
        case "learn": return learnable.isEmpty ? nil : Tile(id: id, title: "Learn", icon: "graduationcap", ax: "launch-learn")
        case IntroCourse.id: return s.introCourse ? Tile(id: id, title: IntroCourse.name, icon: "atom", ax: "sidebar-physics10", screen: .learn(id, "")) : nil
        case "exams": return data ? Tile(id: id, title: "Exams", icon: "calendar.badge.clock", screen: .exams) : nil
        case "studywalk": return data && StudyLibrary.shared.hasStudy ? Tile(id: id, title: "Study walk", icon: "figure.walk", screen: .studyWalk("")) : nil
        case "courses": return data && StudyLibrary.shared.hasStudy ? Tile(id: id, title: "Courses", icon: "building.columns", screen: .courses) : nil
        case "recordings": return data ? Tile(id: id, title: "Recordings", icon: "waveform", count: RecordingsCount.review(store), ax: "sidebar-recordings", screen: .recordings) : nil
        case "applications":
            return data && s.workstreams.values.contains(where: { $0.kind == "school" }) ? Tile(id: id, title: "Applications", icon: "graduationcap.fill", screen: .applications) : nil
        case "drop": return data ? Tile(id: id, title: "Drop", icon: "paperplane", count: DropCount.new(store, version: sync.dropVersion), ax: "sidebar-drop", screen: .drop) : nil
        case "mail":
            let unread = MailService.shared.status.unread
            return data ? Tile(id: id, title: "Mail", icon: "envelope", count: unread > 0 ? unread : nil, ax: "sidebar-mail", screen: .mail) : nil
        case "messages":
            let unread = MessagesService.shared.unread
            return data ? Tile(id: id, title: "Messages", icon: "bubble.left.and.bubble.right", count: unread > 0 ? unread : nil, ax: "sidebar-messages", screen: .messages) : nil
        case "claude":
            // the Claude place (Dec 21 2026): what today's brief says needs you, else a chat's answer waiting
            let needs = ClaudeNow.shared.needsToday(store.today).count
            return data ? Tile(id: id, title: "Claude", icon: "sparkles", count: needs > 0 ? needs : ClaudeChatSession.shared.conversation("main").pendingCount, ax: "sidebar-claude", screen: .claude) : nil
        // (these three were on More's list and left out when Go took its place: nothing on the iPhone opened them)
        case "notices": return data ? Tile(id: id, title: "Notifications", icon: "bell", ax: "sidebar-notices", screen: .notices) : nil
        case "money": return data ? Tile(id: id, title: "Money", icon: "indianrupeesign.circle", ax: "sidebar-money", screen: .money) : nil
        case "spending": return data ? Tile(id: id, title: "Spending", icon: "yensign.circle", ax: "sidebar-spending", screen: .spending) : nil
        case "paying": return data ? Tile(id: id, title: "Subscriptions", icon: "creditcard", ax: "sidebar-paying", screen: .paying) : nil
        case "invoices": return data ? Tile(id: id, title: "Invoices", icon: "doc.text", ax: "sidebar-invoices", screen: .invoices) : nil
        case "budget": return data ? Tile(id: id, title: "Budget", icon: "chart.pie", ax: "sidebar-budget", screen: .budget) : nil
        case "books": return data ? Tile(id: id, title: "Books", icon: "books.vertical", ax: "sidebar-books", screen: .books) : nil
        case "mytools": return data ? Tile(id: id, title: "Your tools", icon: "square.grid.2x2", ax: "sidebar-mytools", screen: .mytools("")) : nil
        case "reports": return data ? Tile(id: id, title: "Reports", icon: "chart.bar.xaxis", ax: "sidebar-reports", screen: .reports) : nil
        case "clients":
            guard data, !ClientsLibrary.shared.clients.isEmpty else { return nil }
            return Tile(id: id, title: "Clients", icon: "briefcase", count: ClientsLibrary.shared.badge, ax: "sidebar-clients", screen: .clients)
        case "studio": return data ? Tile(id: id, title: "Studio", icon: "film", ax: "sidebar-studio", screen: .studio("")) : nil
        case "history": return data ? Tile(id: id, title: "History", icon: "clock.arrow.circlepath", ax: "sidebar-history", screen: .history) : nil
        case "ideas": return Tile(id: id, title: "Roadmap", icon: "lightbulb", ax: "sidebar-Ideas", screen: .ideas)
        case "browser": return data ? Tile(id: id, title: "Browser", icon: "globe", ax: "sidebar-browser", screen: .browser) : nil
        case "youtube": return Tile(id: id, title: "YouTube", icon: "play.rectangle", ax: "sidebar-youtube", screen: .youtube)
        case "files": return data ? Tile(id: id, title: "Files", icon: "folder", screen: .files("")) : nil
        case "home": return Tile(id: id, title: "Home", icon: "house", screen: .home)
        case "settings": return Tile(id: id, title: "Settings", icon: "gearshape", screen: .settings)
        case "guide": return Tile(id: id, title: "How Nexus works", icon: "questionmark.circle", screen: .guide)
        default: return nil
        }
    }

    /// The subjects with a Learn course, by name.
    private var learnable: [Workstream] {
        store.snapshot.workstreams.values.filter { LearnMap.learnable($0) && !SubjectPage.isOff($0.id, .study) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    @ViewBuilder private func tile(_ t: Tile) -> some View {
        Group {
            if t.id == "learn" {
                // Learn needs a subject: one opens at once, more ask which
                if learnable.count == 1, let w = learnable.first {
                    Button { open(.learn(w.id, "")) } label: { tileFace(t) }
                } else {
                    Menu {
                        ForEach(learnable, id: \.id) { w in Button(w.name) { open(.learn(w.id, "")) } }
                    } label: { tileFace(t) }
                }
            } else {
                Button { if let s = t.screen { open(s) } } label: { tileFace(t) }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { hiddenRaw = Launcher.toggled(hiddenRaw, t.id) } label: { Label("Hide from Go", systemImage: "eye.slash") }
        }
        .accessibilityLabel(t.count.map { $0 > 0 ? "\(t.title), \($0)" : t.title } ?? t.title)
        .accessibilityIdentifier(t.ax ?? "sidebar-" + t.title)
    }

    private func tileFace(_ t: Tile) -> some View {
        VStack(spacing: 6) {
            Image(systemName: t.icon)
                .font(.nx(.title3))
                .foregroundStyle(Kit.ink)
                .frame(width: 56, height: 56)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if let n = t.count, n > 0 {
                        Text(n > 99 ? "99+" : "\(n)")
                            .font(.nx(.caption2, .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Theme.accent, in: Capsule())
                            .offset(x: 6, y: -6)
                    }
                }
            Text(t.title)
                .font(.nx(.caption))
                .foregroundStyle(Kit.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    // MARK: hidden tiles

    private var hiddenFoot: some View {
        let names = hidden.compactMap { id in place(id)?.title }.sorted()
        return Button { hiddenRaw = "" } label: {
            HStack(spacing: 6) {
                Image(systemName: "eye")
                Text(names.isEmpty ? "Show hidden tiles" : "Show \(names.joined(separator: ", "))")
                    .lineLimit(2)
            }
            .font(.nx(.footnote))
            .foregroundStyle(Kit.muted)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("launch-show-hidden")
    }

    /// A place id's screen (the widget's links, App Shortcuts; `Launcher.link`).
    static func screen(_ id: String) -> Screen? {
        switch id {
        case "today": return .today
        case "tasks": return .tasks
        case "calendar": return .calendar
        case "inbox": return .inbox
        case "planner": return .planner
        case "habits": return .habits
        case "stickies": return .stickyNotes
        case "printer": return .printer
        case "smarthome": return .smartHome
        case "wallet": return .wallet
        case "travel": return .travel
        case "workshop": return .workshop("")
        case "time": return .time
        case "someday": return .someday
        case "study": return .study
        case IntroCourse.id: return .learn(id, "")
        case "exams": return .exams
        case "studywalk": return .studyWalk("")
        case "courses": return .courses
        case "recordings": return .recordings
        case "applications": return .applications
        case "drop": return .drop
        case "mail": return .mail
        case "messages": return .messages
        case "clients": return .clients
        case "claude": return .claude
        case "ideas": return .ideas
        case "studio": return .studio("")
        case "browser": return .browser
        case "youtube": return .youtube
        case "paying": return .paying
        case "spending": return .spending
        case "files": return .files("")
        case "invoices": return .invoices
        case "budget": return .budget
        case "books": return .books
        case "mytools": return .mytools("")
        case "home": return .home
        case "settings": return .settings
        case "guide": return .guide
        default: return nil
        }
    }
}
