import SwiftUI
import NexusCore

// The Planner's parts since the week's shape leads (Dec 23 2026; the laptop's Planner.tsx DayBands and repeat rows): what is fixed
// on a day in one band of at most four lines, a repeat as one line of ticks across the days, and the iPhone's strip of the days.

/// A deadline or an event of a day's band.
enum BandItem: Identifiable {
    case due(NexusTask)
    case event(CalEvent)

    var id: String {
        switch self {
        case .due(let t): return "due-" + t.id
        case .event(let e): return "event-" + e.id
        }
    }

    /// Due first (★ ones lead), then the events: all day, then by their start.
    static func of(_ day: WeekPlan.Day, _ events: [CalEvent]) -> [BandItem] {
        let due = DayBand.keyFirst(day.loneDeadlines) { $0.key }
        let timed = events.sorted { a, b in a.allDay != b.allDay ? a.allDay : !a.allDay && a.start < b.start }
        return due.map { .due($0) } + timed.map { .event($0) }
    }
}

/// What is fixed on a day: deadlines and events under each other, a line each, four at most; a fuller day shows three and ends in
/// "2 more", which opens it in place.
struct DayBandView: View {
    let items: [BandItem]
    let day: String
    let open: Bool
    let toggle: () -> Void
    let openEvent: (EventSheet?) -> Void
    static let words: CGFloat = 12.5

    var body: some View {
        let fits: Int = DayBand.fit(lines: items.map { _ in 1 })
        let shown: Int = open ? items.count : fits
        VStack(alignment: .leading, spacing: 3) {
            ForEach(items.prefix(shown)) { item in
                switch item {
                case .due(let t): BandDeadline(task: t)
                case .event(let e): event(e)
                }
            }
            if fits < items.count {
                Button { withAnimation(Kit.snap) { toggle() } } label: {
                    Text(open ? "Show less" : "\(items.count - fits) more")
                        .font(.nx(size: Self.words)).foregroundStyle(Kit.muted)
                        .padding(.trailing, 14)
                        .frame(minHeight: 22)
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Show less" : "\(items.count - fits) more on \(Days.label(day))")
                .accessibilityIdentifier("plan-band-more")
            }
        }
    }

    private func event(_ e: CalEvent) -> some View {
        Button { openEvent(e.sheet) } label: {
            Text(clock(e) + e.title)
                .font(.nx(size: Self.words)).foregroundStyle(Kit.muted)
                .lineLimit(1)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { EventMenu(event: e) { openEvent($0) } }
        .accessibilityIdentifier("plan-event")
    }

    private func clock(_ e: CalEvent) -> String { e.allDay ? "" : PlannerView.eventClock(e, day) }
}

/// A deadline on its day: a flag in its subject's colour (amber while no time is planned for it, ★ in the key colour for a key date) and
/// its name. A tap opens it; a long press has the task's menu, with its tick.
struct BandDeadline: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask

    var body: some View {
        let planned: Bool = task.plannedDays.contains { $0 >= store.today }
        let flag: Color = planned ? store.color(task) : Theme.soon
        let mark: Text = task.key ? Text("★ ") : Text(Image(systemName: "flag")).font(.nx(size: 10)).foregroundColor(flag) + Text(" ")
        Button { store.open(task) } label: {
            (mark + Text(task.text))
                .font(.nx(size: DayBandView.words)).foregroundStyle(task.key ? Theme.key : Kit.ink)
                .lineLimit(1)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { TaskMenu(task: task) }
        .accessibilityLabel("Deadline: \(task.text)")
        .accessibilityValue(planned ? "" : "no time planned")
    }
}

// MARK: what comes back

/// One repeat's days in a span: what is still to do and what is ticked, by day.
struct RepeatDays: Identifiable {
    let line: RepeatLine
    let task: NexusTask
    var id: String { line.id }

    /// The repeats of `days` (one list of tasks a day), a line each. A day already ticked keeps its (filled) ring on the line.
    static func of(_ rows: [[NexusTask]], days: [String]) -> [RepeatDays] {
        var tasks: [String: NexusTask] = [:]
        for t in rows.joined() where t.isRepeat && tasks[t.id] == nil { tasks[t.id] = t }
        let ids = rows.enumerated().map { i, row -> [String] in
            let open = row.filter(\.isRepeat).map(\.id)
            let ticked = tasks.values.filter { $0.ticked(on: days[i]) && !open.contains($0.id) }.map(\.id).sorted()
            return open + ticked
        }
        return RepeatLine.lines(ids).compactMap { l in tasks[l.id].map { RepeatDays(line: l, task: $0) } }
    }
}

/// A repeat's ring on one day: ticks that day only. A long press has the task's menu; it drags to another day as its card did.
struct RepeatTick: View {
    let task: NexusTask
    let day: String
    var size: CGFloat = 17
    var reach: CGFloat = 12

    var body: some View {
        TickRing(task: task, day: day, size: size, testId: "plan-repeat-tick", said: "\(task.text), \(Days.label(day))", reach: reach)
            .contextMenu { TaskMenu(task: task, day: day) }
            .draggable(task.id) {
                Text(task.text).font(.nx(.subheadline, .medium)).padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: 10))
            }
    }
}

/// The hairline between a repeat's rings.
struct RepeatRule: View {
    let color: Color
    var body: some View { Rectangle().fill(color.opacity(0.45)).frame(height: 1).frame(maxWidth: .infinity).accessibilityHidden(true) }
}

// MARK: the iPhone's strip

/// The days side by side over the iPhone's stacked days: each day's name, number and load bar on one scale (tap one to go to it, drop
/// a task on one to plan it there), then what he works on over some of them, and what comes back as a line of ticks. The parts under
/// the days are there only when there is something in them.
struct PlannerStrip: View {
    @Environment(NexusStore.self) private var store
    let week: WeekPlan.Week
    let show: PlannerShow
    let stretches: StretchBoard
    @Binding var hot: String?
    let jump: (String) -> Void
    let drop: ([String], String) -> Bool
    @State private var allRepeats = false
    /// so many repeats before "n more": the days' own work starts high
    static let few = 2

    var body: some View {
        let dates: [String] = week.days.map(\.date)
        let repeats: [RepeatDays] = RepeatDays.of(week.days.map(\.planned), days: dates)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) { ForEach(week.days, id: \.date) { d in day(d) } }
            if stretches.shown(dates, show) {
                StretchStrip(board: stretches, days: dates, today: week.today, show: show, look: dates.count > 3 ? .slim : .strip)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("stretch-card")
            }
            ForEach(allRepeats ? repeats : Array(repeats.prefix(Self.few))) { r in line(r, dates) }
            if repeats.count > Self.few {
                Button { withAnimation(Kit.snap) { allRepeats.toggle() } } label: {
                    Text(allRepeats ? "Show less" : "\(repeats.count - Self.few) more that come back")
                        .font(.nx(size: 12)).foregroundStyle(Kit.muted)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .contentShape(Rectangle())
                        // (taller to a finger than it looks, and no wider: at the screen's left edge that stuck out of it)
                        .padding(.vertical, -8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("plan-repeats-more")
            }
        }
        .padding(.bottom, 8)
        .overlay(alignment: .top) { PlanLine() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-strip")
    }

    private func day(_ d: WeekPlan.Day) -> some View {
        let isToday: Bool = d.date == week.today
        let wash: Color = hot == d.date ? Theme.accent.opacity(0.18) : isToday ? Kit.accentWash.opacity(0.7) : Color.clear
        return Button { jump(d.date) } label: {
            VStack(spacing: 2) {
                Text(TodayView.weekday(d.date, short: true)).font(.nx(size: 11.5, isToday ? .semibold : .regular))
                    .foregroundStyle(isToday ? Theme.accent : Kit.muted)
                Text("\(Int(d.date.suffix(2)) ?? 0)").font(.nx(size: 18, .bold, display: true))
                    .foregroundStyle(isToday ? Theme.accent : d.past ? Kit.muted : Kit.ink)
                LoadBar(day: d, height: 6, scale: week.scale).padding(.top, 2)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 5).padding(.top, 8).padding(.bottom, 7)
            .frame(maxWidth: .infinity)
            .background(wash)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in drop(ids, d.date) })
        .accessibilityLabel("\(Days.label(d.date)), \(d.spoken)")
        .accessibilityHint("Goes to that day")
        .accessibilityIdentifier("plan-strip-day")
    }

    /// Its name, then a ring under each day it falls on.
    private func line(_ r: RepeatDays, _ dates: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            RepeatName(task: r.task)
            HStack(spacing: 0) {
                ForEach(dates.indices, id: \.self) { i in
                    ZStack {
                        if r.line.days[i] {
                            HStack(spacing: 26) {
                                half(r.line.runs(after: i - 1), r)
                                half(r.line.runs(after: i), r)
                            }
                            RepeatTick(task: r.task, day: dates[i])
                        } else {
                            half(r.line.runs(after: i), r)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 24)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-repeat")
    }

    @ViewBuilder
    private func half(_ on: Bool, _ r: RepeatDays) -> some View {
        if on { RepeatRule(color: store.color(r.task)) } else { Color.clear.frame(height: 1).frame(maxWidth: .infinity) }
    }
}

/// A repeat's name over its rings: tap opens the task.
private struct RepeatName: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask

    var body: some View {
        Button { store.open(task) } label: {
            Text(task.text).font(.nx(size: 12.5)).foregroundStyle(Kit.muted).lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { TaskMenu(task: task) }
    }
}

extension StretchBoard {
    /// Something is planned over these days, or being planned: the row stands only then.
    func shown(_ days: [String], _ show: PlannerShow) -> Bool {
        show.shows(.st) && (mark != nil || StretchRoom.depth(self, days, show) > 0)
    }
}
