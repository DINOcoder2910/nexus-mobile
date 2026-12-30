import SwiftUI
import UIKit
import NexusCore

/// The Second screen on the iPad or iPhone (Dec 16 2026, his "iPad second screen… I'll use it while I'm not using the iPad. And
/// iPhone as well"): the laptop's calm page (nexus `desktop/src/second/SecondScreen.tsx`) for a device propped beside the laptop,
/// from the synced folder. It is made of Today's own parts with all they do (a tick, the task's sheet on a tap, its menu, Start on
/// Next up), never copies:
/// - the day: the time, the class on now or next (ClassCard), tasks done of today, time studied, the finals, Next up, today's list
///   with Add, the day's hours (DayCard), Slipped and Tomorrow;
/// - while a timer runs (on any device) the timer is the page (Dec 21): a big ring in the middle that fills as the time goes, the clock
///   counting up inside it, the task (a tap opens it) and Stop under it; the next few on the list below.
/// The screen stays awake while it shows. Go anywhere › Second screen, or the link nexus://screen/second.
/// Since Dec 24 2026 a print that runs or just ended stands beside them (`printCard`, the printer page's own PrinterLive), and the
/// list can be any saved view of Tasks instead of Today's (`viewList`, NexusCore TaskViewRows).
struct SecondScreenView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @State private var eventSheet: EventSheet?
    /// two columns fit (the print stands beside the list under a timer)
    @State private var columns = false
    /// the saved Tasks view the list shows, by name, on this device; "" is Today's list
    @AppStorage("secondTasksView") private var chosen = ""
    /// the folder's saved views; nil until they are read
    @State private var views: [TaskView]?
    /// the list's tasks whose subtasks are open, and the one being given another (as on Tasks)
    @State private var open: Set<String> = []
    @State private var adding: String?
    /// the printer as the laptop last told, the last print that ended, and whether problems are watched for
    @State private var report: Printer.Now?
    @State private var ended: Printer.Ended?
    @State private var spot = false
    /// the ended print he closed
    @AppStorage("secondPrintClosed") private var closedPrint = ""
    private var tracker: TimeTracker { .shared }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            GeometryReader { geo in
                let wide = geo.size.width > 820
                let v = day(at: tl.date)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        head(tl.date, wide: wide)
                        if let run = tracker.current {
                            timer(run, v, size: geo.size)
                        } else {
                            dayPart(v, wide: wide)
                        }
                    }
                    .padding(.horizontal, wide ? 32 : 16)
                    .padding(.top, 8)
                    .padding(.bottom, Device.isPhone ? PhonePlus.room : 60)
                    .frame(maxWidth: 1400)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { store.reload() }
                .onChange(of: wide, initial: true) { _, w in columns = w }
                .task(id: store.today) { await DayLibrary.shared.load(store) }
                // the class card's minute: Next class turns into In class now by itself (as on Today)
                .task(id: Int(tl.date.timeIntervalSince1970 / 60)) { await DayLibrary.shared.refreshSchool(store) }
            }
        }
        .background(Kit.page)
        .navigationTitle("Second screen")
        .phoneName("Second screen", taken: 60)
        .navigationBarTitleDisplayMode(.inline)
        .eventSheet($eventSheet, store: cal)
        // the saved views again whenever the folder changes (one changed or forgotten on the laptop)
        .task(id: store.snapshot.loadedAt) {
            views = await TaskViewsMenu.saved(store.folder)
        }
        .task {
            while !Task.isCancelled {
                await readPrinter()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        // a screen propped beside the laptop doesn't go dark
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            WalletModel.shared.closeFor(.secondScreen)
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// The day's sums at `date`, as Today has them (NexusCore TodayPlan, the device's calendars for the events).
    private func day(at date: Date) -> TodayPlan.Day {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let spans = { (d: String) in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } }
        return TodayPlan.day(store.planning, now: now, events: spans)
    }

    // MARK: the head: the date, the time, Capture

    private func head(_ date: Date, wide: Bool) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.dateWords(date)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(Self.clock(date)).font(.nx(size: wide ? 64 : 44, .bold, display: true)).monospacedDigit().foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("s2-time")
            }
            Spacer(minLength: 8)
            if store.snapshot.isDataFolder {
                Button { store.capture = .init(workstream: nil, parent: nil, plan: store.today) } label: { Label("Capture", systemImage: "plus") }
                    .buttonStyle(.kitPrimary)
                    .disabled(store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("s2-capture")
            }
        }
    }

    static func dateWords(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    // MARK: the day

    @ViewBuilder
    private func dayPart(_ v: TodayPlan.Day, wide: Bool) -> some View {
        ClassCard()
        tiles(v)
        if !DayLibrary.shared.finals.isEmpty || !DayLibrary.shared.asks.isEmpty { FinalsStrip(go: go) }
        if let n = v.next { NextUpCard(task: n, v: v) }
        if wide {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 22) {
                    list(v, max: nil)
                    SlippedCard(v: v)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 22) {
                    if let g = glance { printCard(g, camera: true) }
                    DayCard(v: v, eventSheet: $eventSheet)
                    TomorrowCard(v: v)
                }
                .frame(width: 400)
            }
        } else {
            if let g = glance { printCard(g, camera: true) }
            list(v, max: nil)
            DayCard(v: v, eventSheet: $eventSheet)
            SlippedCard(v: v)
            TomorrowCard(v: v)
        }
    }

    /// Tasks done of today and the time studied today (on every device), as the laptop's tiles.
    private func tiles(_ v: TodayPlan.Day) -> some View {
        let done = v.done.count
        let all = done + v.list.count
        let studied = TimeLog.daySeconds(tracker.entries, store.today)
        return HStack(spacing: 14) {
            tile("Tasks today", "\(done) of \(all)", share: all > 0 ? Double(done) / Double(all) : 0)
                .accessibilityIdentifier("s2-tasks")
            tile("Studied today", Self.hm(studied), share: nil)
        }
    }

    static func hm(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m >= 60 ? "\(m / 60)h \(String(format: "%02d", m % 60))m" : "\(m)m"
    }

    private func tile(_ label: String, _ value: String, share: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            Text(value).font(.nx(size: 28, .bold, display: true)).monospacedDigit().foregroundStyle(Kit.ink)
            if let share {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Kit.line)
                        Capsule().fill(Theme.accent).frame(width: g.size.width * share)
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.rests, radius: 16)
        .accessibilityElement(children: .combine)
    }

    // MARK: the print

    /// The print to show now, if any (NexusCore PrinterGlance: running, or ended until it is closed or old).
    private var glance: Printer.Glance? { Printer.glance(report, ended: ended, closed: closedPrint, at: Date()) }

    /// The laptop writes about once a minute while it prints; read off the main thread, as this page stays up all day.
    private func readPrinter() async {
        let root = store.folder, today = String(TimeLog.stamp(Date()).prefix(10))
        let got = await Task.detached(priority: .utility) {
            let settings = try? Data(contentsOf: root.appendingPathComponent("printer/settings.json"))
            return (now: Printer.now(root: root), ended: Printer.lastEnded(root: root, today: today), spot: Printer.spotOn(settings.map { String(decoding: $0, as: UTF8.self) }))
        }.value
        if got.now != report { report = got.now }
        if got.ended != ended { ended = got.ended }
        if got.spot != spot { spot = got.spot }
    }

    /// The printer's own live view; a tap goes to the printer. `camera`: on by itself where this device has it set up.
    @ViewBuilder
    private func printCard(_ g: Printer.Glance, camera: Bool) -> some View {
        switch g {
        case .running(let n):
            PrinterLive(now: n, spot: spot, auto: camera, open: { go(.printer) })
                .onTapGesture { go(.printer) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("s2-print")
        case .ended(let e):
            PrintEndedCard(print: e, today: store.today, open: { go(.printer) }, close: { withAnimation(Kit.snap) { closedPrint = e.key } })
        }
    }

    // MARK: the list: Today's, or a saved view of Tasks

    /// The saved view he keeps here; one forgotten since is Today's list again.
    private var view: TaskView? { TaskView.chosen(chosen, in: views ?? []) }

    @ViewBuilder
    private func list(_ v: TodayPlan.Day, max: Int?) -> some View {
        if let view {
            viewList(view, max: max)
        } else if views == nil && !chosen.isEmpty {
            // the views are being read: not Today's list for a moment first
            listHead(chosen, "")
        } else {
            todaysList(v, max: max)
        }
    }

    /// The list's title, a menu of what it can show, and how many.
    private func listHead(_ title: String, _ count: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Menu {
                Picker("Show", selection: Binding(get: { view?.name ?? "" }, set: { chosen = $0 })) {
                    Text("Today's list").tag("")
                    ForEach(views ?? []) { t in Text(t.name).tag(t.name) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Button { go(.tasks) } label: { Label("Make a view in Tasks", systemImage: "bookmark") }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.nx(size: 20, .bold, display: true)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityHint("Choose the list shown here")
            .accessibilityIdentifier("s2-view")
            Text(count).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("s2-count")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    /// A saved view's tasks as Tasks shows them (NexusCore TaskViewRows) in Tasks' own rows; without the task on the clock, as
    /// Today's list under a timer.
    private func viewList(_ view: TaskView, max: Int?) -> some View {
        let p = store.planning
        let every = view.rows(p)
        let rows = every.filter { $0.id != tracker.current?.task }
        let all = TaskView.sections(rows, group: view.group, p, name: { store.workstreamName($0) })
        let shown = max.map { TaskView.cut(all, max: $0) } ?? all
        let more = rows.count - shown.reduce(0) { $0 + $1.rows.count }
        return VStack(alignment: .leading, spacing: 0) {
            listHead(view.name, view.lens == .done ? "\(rows.count) done" : rows.count == 1 ? "1 task" : "\(rows.count) tasks")
            if rows.isEmpty {
                Text(TaskLenses.rows(p, view.lens).isEmpty ? TasksView.empty(view.lens) : "Nothing in this view now.")
                    .font(.nx(.callout)).foregroundStyle(Kit.faint).padding(12)
                    .accessibilityIdentifier("s2-view-empty")
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { s in
                    if !s.name.isEmpty {
                        TaskSectionHead(name: s.name, count: s.rows.count, key: s.key, workstream: s.workstream, tone: s.when.map(TaskSectionHead.tone))
                            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 8)
                    }
                    ForEach(s.rows) { t in
                        Rectangle().fill(Kit.line).frame(height: 1)
                        TaskListRow(task: t, lens: view.lens, open: $open, adding: $adding).padding(.horizontal, 6)
                    }
                }
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            if more > 0 {
                Button { go(.tasks) } label: {
                    Text("\(more) more in Tasks").font(.nx(.footnote)).foregroundStyle(Kit.faint).padding(12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                addTask(.init(workstream: view.ws.count == 1 && view.ws[0] != "inbox" ? view.ws[0] : nil, parent: nil, plan: nil))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("s2-list")
    }

    /// Today's list as Today has it: each row ticks, opens its task on a tap and has the task's menu; Add a task under it.
    private func todaysList(_ v: TodayPlan.Day, max: Int?) -> some View {
        let sugg = Dictionary(v.suggestions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = max.map { Array(v.list.prefix($0)) } ?? v.list
        return VStack(alignment: .leading, spacing: 0) {
            listHead("Today's list", "\(v.list.count) left")
            ForEach(rows) { t in
                Rectangle().fill(Kit.line).frame(height: 1)
                TodayRow(task: t, v: v, suggestion: sugg[t.id], repeating: t.every != nil)
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            if let max, v.list.count > max {
                Text("\(v.list.count - max) more on Today").font(.nx(.footnote)).foregroundStyle(Kit.faint).padding(12)
            } else {
                addTask(.init(workstream: nil, parent: nil, plan: store.today))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("s2-list")
    }

    @ViewBuilder
    private func addTask(_ start: NexusStore.CaptureStart) -> some View {
        if store.snapshot.isDataFolder {
            Button { store.capture = start } label: {
                Label("Add a task", systemImage: "plus").font(.nx(.callout)).foregroundStyle(Kit.faint)
                    .padding(.horizontal, 12).frame(minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("s2-add")
        }
    }

    /// Under the timer: the next few of the list and the print, whose camera waits until he turns it on.
    @ViewBuilder
    private func underTimer(_ v: TodayPlan.Day) -> some View {
        if let g = glance {
            if columns {
                HStack(alignment: .top, spacing: 24) {
                    list(v, max: 4).frame(maxWidth: .infinity, alignment: .leading)
                    printCard(g, camera: false).frame(width: 400)
                }
            } else {
                printCard(g, camera: false)
                list(v, max: 4)
            }
        } else {
            list(v, max: 4)
        }
    }

    // MARK: the timer

    /// Under the clock: when it started and the focus the ring fills toward ("since 8:40 AM · of 50m").
    static func since(_ run: TimeLog.Entry) -> String {
        var words: [String] = []
        if let a = run.startDate { words.append("since " + clock(a)) }
        if let g = run.goal, g > 0 { words.append("of " + hm(TimeInterval(g * 60))) }
        return words.joined(separator: " · ")
    }

    /// The ring's side on this screen: as big as the page lets it be, leaving room for the task and Stop under it.
    static func ringSide(_ size: CGSize) -> CGFloat {
        let byWidth: CGFloat = size.width - 64
        let byHeight: CGFloat = size.height * 0.5
        return max(200, min(byWidth, byHeight, 520))
    }

    /// The timer in focus (Dec 21, his "the study timer in focus"): the timer is the page, a big ring in the middle with the clock
    /// inside it, the task and Stop under it, filling the first screen; the rest of today's list waits below.
    @ViewBuilder
    private func timer(_ run: TimeLog.Entry, _ v: TodayPlan.Day, size: CGSize) -> some View {
        let color = store.task(run.task).map { store.color($0) } ?? Theme.accent
        let side = Self.ringSide(size)
        let clockSize: CGFloat = side * 0.2
        VStack(spacing: 18) {
            ZStack {
                TimerRing(entry: run, color: color, lineWidth: side > 300 ? 14 : 10)
                VStack(spacing: 6) {
                    Text(run.goal != nil ? "Focus" : "On the clock").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    // (Dec 21, his "the timer is count up": the clock counts up from the start, whatever focus was set)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(TimeLog.clock(run.seconds(now: ctx.date))).monospacedDigit()
                    }
                    .font(.nx(size: clockSize, .bold, display: true)).foregroundStyle(Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityIdentifier("s2-clock")
                    Text(Self.since(run)).font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
                .padding(side * 0.14)
            }
            .frame(width: side, height: side)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("s2-ring")
            Button { if store.task(run.task) != nil { store.openTaskId = run.task } } label: {
                Text(tracker.title(run, in: store.snapshot)).font(.nx(size: side > 300 ? 28 : 22, .semibold, display: true)).foregroundStyle(Kit.ink)
                    .multilineTextAlignment(.center)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("s2-timer-task")
            Button { tracker.stop(store: store) } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("s2-stop")
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: size.height * 0.78)
        .accessibilityElement(children: .contain)
        underTimer(TodayPlan.Day.without(run.task, from: v))
    }
}

/// The print that ended: Finished or Failed, what it was and when. A tap opens the printer; the cross closes it.
private struct PrintEndedCard: View {
    let print: Printer.Ended
    let today: String
    let open: () -> Void
    let close: () -> Void

    private var words: String {
        let day = String(print.end.prefix(10)), time = AppsResults.clockAp(String(print.end.suffix(5)))
        var w = day == today ? "at \(time)" : "\(TimeWords.dayName(day, today: today)) at \(time)"
        if let m = print.min, m > 0 { w += ", after \(SecondScreenView.hm(TimeInterval(m * 60)))" }
        return w
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: print.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.nx(.title3)).foregroundStyle(print.failed ? Theme.late : Theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(print.failed ? "Print failed" : "Print finished").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                        Text(print.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        Text(words).font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the 3D printer")
            .accessibilityIdentifier("s2-print-ended")
            Button(action: close) {
                Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, -10).padding(.trailing, -10)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("s2-print-close")
        }
        .padding(16)
        .kitSurface(print.failed ? Kit.lateWash : Kit.hover)
        .accessibilityElement(children: .contain)
    }
}

/// The time spent as a ring that fills (toward the focus, else a lap an hour), in the task's colour.
private struct TimerRing: View {
    let entry: TimeLog.Entry
    let color: Color
    var lineWidth: CGFloat = 12

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            ZStack {
                Circle().stroke(Kit.line, lineWidth: lineWidth)
                Circle().trim(from: 0, to: share(ctx.date)).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
            }
        }
        .accessibilityHidden(true)
    }

    /// The ring fills as the time goes (Dec 21, the clock counts up): toward the focus, else one lap an hour.
    private func share(_ now: Date) -> CGFloat {
        let spent: Double = entry.seconds(now: now)
        guard let end = entry.goalEnd, let start = entry.startDate else { return CGFloat(spent.truncatingRemainder(dividingBy: 3600) / 3600) }
        let whole: Double = max(1, end.timeIntervalSince(start))
        return CGFloat(min(1, max(0, spent / whole)))
    }
}

extension TodayPlan.Day {
    /// The day with one task off its list (the one on the clock, shown big above the list).
    static func without(_ id: String, from v: TodayPlan.Day) -> TodayPlan.Day {
        var d = v
        d.list = v.list.filter { $0.id != id }
        return d
    }
}
