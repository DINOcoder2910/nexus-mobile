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
struct SecondScreenView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @State private var eventSheet: EventSheet?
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
                    .padding(.bottom, 60)
                    .frame(maxWidth: 1400)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { store.reload() }
                .task(id: store.today) { await DayLibrary.shared.load(store) }
                // the class card's minute: Next class turns into In class now by itself (as on Today)
                .task(id: Int(tl.date.timeIntervalSince1970 / 60)) { await DayLibrary.shared.refreshSchool(store) }
            }
        }
        .background(Kit.page)
        .navigationTitle("Second screen")
        .navigationBarTitleDisplayMode(.inline)
        .eventSheet($eventSheet, store: cal)
        // a screen propped beside the laptop doesn't go dark
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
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
                    DayCard(v: v, eventSheet: $eventSheet)
                    TomorrowCard(v: v)
                }
                .frame(width: 400)
            }
        } else {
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
            Text(label.uppercased()).font(.nx(.caption, .semibold)).tracking(0.6).foregroundStyle(Kit.muted)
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

    /// Today's list as Today has it: each row ticks, opens its task on a tap and has the task's menu; Add a task under it.
    private func list(_ v: TodayPlan.Day, max: Int?) -> some View {
        let sugg = Dictionary(v.suggestions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = max.map { Array(v.list.prefix($0)) } ?? v.list
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Today's list").font(.nx(size: 20, .bold, display: true)).foregroundStyle(Kit.ink)
                Text("\(v.list.count) left").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            ForEach(rows) { t in
                Rectangle().fill(Kit.line).frame(height: 1)
                TodayRow(task: t, v: v, suggestion: sugg[t.id], repeating: t.every != nil)
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            if let max, v.list.count > max {
                Text("\(v.list.count - max) more on Today").font(.nx(.footnote)).foregroundStyle(Kit.faint).padding(12)
            } else if store.snapshot.isDataFolder {
                Button { store.capture = .init(workstream: nil, parent: nil, plan: store.today) } label: {
                    Label("Add a task", systemImage: "plus").font(.nx(.callout)).foregroundStyle(Kit.faint)
                        .padding(.horizontal, 12).frame(minHeight: 46)
                }
                .buttonStyle(.plain)
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("s2-add")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("s2-list")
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
                    HStack(spacing: 5) {
                        Image(systemName: "clock")
                        Text(run.goal != nil ? "FOCUS" : "ON THE CLOCK").tracking(0.6)
                    }
                    .font(.nx(.caption, .semibold)).foregroundStyle(color)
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
        list(TodayPlan.Day.without(run.task, from: v), max: 4)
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
