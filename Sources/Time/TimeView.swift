import SwiftUI
import NexusCore

// Time (redrawn Dec 28 2026, the laptop's screens/Time.tsx): three tabs in the bar. Timer is the stage and the day under it
// (TimeTimerTab.swift, TimeOverview.swift), Sessions the table of all of them (SessionsView.swift), Goals the week's (TimeGoals.swift).

struct TimeView: View {
    enum Tab: String, CaseIterable {
        case timer, sessions, goals
        var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    /// The pages it opens. Hung on the screen itself: a link inside the stage goes when the timer it starts takes the stage, and takes
    /// its page with it.
    enum Page: String, Identifiable { case study, settings; var id: String { rawValue } }

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.space) private var space
    @State private var tab = Tab.timer
    /// the day the Timer tab shows, and the Monday of its week; nil: today's
    @State private var week: String?
    @State private var day: String?
    @State private var pickTask = false
    @State private var sheet: SessionSheet.Mode?
    @State private var page: Page?
    @State private var quiet = TimeQuiet()
    /// the study page starts a block when none ran as it was opened
    @State private var starts = true
    @State private var width: CGFloat = 0

    private var slim: Bool { Device.isPhone || size == .compact }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Kit.page)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .safeAreaInset(edge: .top, spacing: 0) {
                if slim { tabs.padding(.horizontal, space.colPad).padding(.vertical, 6).background(Kit.page) }
            }
            .navigationTitle("Time")
            .navigationBarTitleDisplayMode(.inline)
            .barKeepsTheme()
            .phoneName("Time", taken: TimeTracker.shared.current != nil || !quiet.id.isEmpty ? 160 : 112)
            .toolbar { bar }
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
            // the habits (for the Study habit's goal and streak), read again when the folder changes
            .task(id: "time-habits-\(store.snapshot.loadedAt.timeIntervalSince1970)") { await TodayHabitsLibrary.shared.load(store) }
            .task(id: (TimeTracker.shared.current?.start ?? "") + "|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await quiet.set(nil, [], store: store) }
            .sheet(isPresented: $pickTask) {
                TaskPickSheet(day: shown) { id in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sheet = .add(id, day: shown) } }
            }
            .sheet(item: $sheet) { m in SessionSheet(mode: m) }
            .navigationDestination(item: $page) { p in
                switch p {
                case .study: StudyBlockView(workstreamId: nil, start: starts)
                case .settings: FocusSetupView()
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .timer:
            TimeTimerTab(week: $week, day: $day, change: { sheet = .change($0) }, study: study, goals: { tab = .goals })
        case .sessions: SessionsView()
        case .goals: TimeGoals()
        }
    }

    /// The day an hour is added to: the one shown.
    private var shown: String { Self.shown(day, week: week, today: store.today) }

    static func shown(_ day: String?, week: String?, today: String) -> String {
        let monday: String = week ?? Days.weekStart(today)
        if let day, Days.weekStart(day) == monday { return day }
        return Days.weekStart(today) == monday ? today : monday
    }

    private func study() {
        starts = StudyBlockView.running(nil) == nil
        page = .study
    }

    // MARK: the bar

    private var tabs: some View {
        Picker("Show", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { t in Text(t.name).tag(t) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("time-tabs")
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    // (Sessions has Find and View in the bar too; the sidebar says where he is)
                    if tab != .sessions || width >= 1000 { Text("Time").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    tabs.frame(width: 270)
                }
            }
        }
        if TimeTracker.shared.current != nil || !quiet.id.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { TimeQuietButton(slim: slim, quiet: quiet) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { pickTask = true } label: { Label("Add time", systemImage: "plus") }
                .accessibilityIdentifier("time-add")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { page = .settings } label: { Label("Timer settings", systemImage: "moon.circle") }
                    .accessibilityIdentifier("focus-setup-link")
                Button { tab = .goals } label: { Label("Daily goal", systemImage: "target") }
                    .accessibilityIdentifier("time-daily-goal")
            } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More")
                .accessibilityIdentifier("time-more")
        }
    }

    /// Under a running timer: its task's class, or for study time (Start studying, a group's session) the class it counts toward.
    static func placeWords(_ c: TimeLog.Entry, _ store: NexusStore) -> String {
        if let t = store.task(c.task) { return store.workstreamName(t) }
        guard c.task.hasPrefix(TimeTracker.study) else { return "not in the folder any more" }
        let id = String(c.task.dropFirst(TimeTracker.study.count))
        guard !id.isEmpty else { return "study time" }
        return store.snapshot.workstreams[id]?.name ?? "study time"
    }
}
