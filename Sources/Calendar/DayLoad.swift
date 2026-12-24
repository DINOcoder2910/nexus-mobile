import SwiftUI
import NexusCore

// What the heads of the Planner and the Calendar share (two places, one hand: the laptop's planHead.tsx, Dec 22 2026): each day's
// numbers, read once and the same for both, and how a head says how full its day is.

/// The days as the Planner counts them: planned work against the time free between this device's events.
@MainActor
enum PlanNumbers {
    /// The calendars' events on the days, by day (one read for the whole span); none while the Planner leaves events out (Settings).
    static func events(_ cal: CalendarStore, from first: String, through last: String) -> [String: [CalEvent]] {
        guard cal.eventsOnPlan else { return [:] }
        var out: [String: [CalEvent]] = [:]
        for e in cal.events(from: first, through: last) { for d in e.days where d >= first && d <= last { out[d, default: []].append(e) } }
        return out
    }

    static func week(_ store: NexusStore, start: String, days: Int, events evs: [String: [CalEvent]]) -> WeekPlan.Week {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let spans = { (d: String) -> [TodayPlan.Span] in
            var seen = Set<String>()
            return (evs[d] ?? []).filter { !$0.allDay }.compactMap { e in
                DayLayout.clip(start: e.start, end: e.end, day: d).map { TodayPlan.Span($0.start, max($0.end, $0.start + 15)) }
            }
            .filter { seen.insert("\($0)").inserted }
        }
        return WeekPlan.week(store.planning, start: start, now: now, days: days, events: spans)
    }

    /// The loads of a run of days, by day.
    static func loads(_ store: NexusStore, _ cal: CalendarStore, days: [String]) -> [String: WeekPlan.Day] {
        guard let first = days.first, let last = days.last else { return [:] }
        let w = week(store, start: first, days: days.count, events: events(cal, from: first, through: last))
        return Dictionary(w.days.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
    }
}

extension WeekPlan.Day {
    /// How much of the free time is planned, 0 to 1.
    var fullness: Double { free > 0 ? min(1, Double(load) / Double(free)) : load > 0 ? 1 : 0 }
    var loadWords: String { load > 0 ? TimeWords.dur(load) : "0h" }
    var spoken: String { "\(loadWords) planned of \(TimeWords.about(free)) free" + (over ? ", more than fits" : "") }
}

extension WeekPlan.Week {
    /// What every day's bar here is drawn against, so the days compare at a glance (DayShape).
    var scale: Int { DayShape.scale(days.map { (load: $0.load, free: $0.free) }) }
}

/// The thin bar of a day's planned work, amber when more is planned than fits. With the `scale` of its days (WeekPlan.Week.scale) the
/// track is as long as the day's free time, and what doesn't fit runs on past it in amber; without, the bar is the day's own.
struct LoadBar: View {
    let day: WeekPlan.Day
    var height: CGFloat = 4
    var scale: Int? = nil

    var body: some View {
        if let scale { shared(DayShape.bar(load: day.load, free: day.free, over: day.over, scale: scale)) } else { own }
    }

    private func shared(_ b: DayShape.Bar) -> some View {
        GeometryReader { g in
            let track: CGFloat = g.size.width * CGFloat(b.track)
            let gap: CGFloat = b.extra > 0 && track > 0 ? 2 : 0
            HStack(spacing: gap) {
                if track > 0 {
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Kit.selected)
                        Rectangle().fill(Theme.accent).frame(width: track * CGFloat(b.fill))
                    }
                    .frame(width: track)
                    .clipShape(Capsule())
                }
                if b.extra > 0 { Capsule().fill(Theme.soon).frame(width: max(3, g.size.width * CGFloat(b.extra) - gap)) }
            }
        }
        .frame(height: height)
    }

    private var own: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.selected)
                Capsule().fill(day.over ? Theme.soon : Theme.accent).frame(width: g.size.width * day.fullness)
            }
        }
        .frame(height: height)
    }
}

/// How full a day is: "3h 30m of 6h" over its bar.
struct DayLoad: View {
    enum Words { case full, short }
    let day: WeekPlan.Day
    /// `short`: the planned time alone, where a day is too narrow for both.
    var words: Words = .full
    var size: CGFloat = 11.5
    /// The scale its days share (LoadBar); nil: the bar is the day's own.
    var scale: Int? = nil
    /// The Calendar has the day's ribbon in the bar's place: green there is open time.
    var bar = true

    var body: some View {
        VStack(alignment: .leading, spacing: scale == nil ? 3 : 5) {
            (Text(day.loadWords).fontWeight(.medium).foregroundColor(day.over ? Theme.soon : Kit.ink)
                + Text(words == .full ? " of \(TimeWords.about(day.free))" : ""))
                .font(.nx(size: size)).foregroundStyle(day.over ? Theme.soon : Kit.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            if bar { LoadBar(day: day, height: scale == nil ? 4 : 7, scale: scale) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.spoken)
    }
}

/// A day's name in a head, as on the laptop: its number in large and the weekday beside it, today's in the accent.
struct DayName: View {
    let day: String
    let today: String

    var body: some View {
        let isToday = day == today
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(String(Int(day.suffix(2)) ?? 0)).font(.nx(size: 20, .bold, display: true)).foregroundStyle(isToday ? Theme.accent : day < today ? Kit.muted : Kit.ink)
            Text(TodayView.weekday(day, short: true)).font(.nx(size: 12.5, isToday ? .medium : .regular)).foregroundStyle(isToday ? Theme.accent : Kit.muted)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Days.label(day) + (isToday ? ", today" : ""))
    }
}

/// The Planner's page, as the heads in it measure where they are.
enum PageOfHeads { static let space = "page-of-heads" }

/// A head that stays at the top of the page while what is under it goes by, and leaves with the last of it. The page's scroll view
/// names its space `PageOfHeads.space`. (Not a pinned Section: the days may scroll sideways inside the page, and the head goes with them.)
struct HeadInSight<Head: View, Rest: View>: View {
    var spacing: CGFloat = 0
    /// What is behind the head, reaching `reach` past its sides, so what goes by under it doesn't show.
    let back: AnyView
    var reach: CGFloat = 0
    @ViewBuilder let head: Head
    @ViewBuilder let rest: Rest
    @State private var room: CGFloat = 0

    var body: some View {
        let far = room + spacing
        VStack(alignment: .leading, spacing: spacing) {
            head
                .background { back.padding(.horizontal, -reach) }
                .visualEffect { view, g in view.offset(y: max(0, min(-g.frame(in: .named(PageOfHeads.space)).minY, far))) }
                .zIndex(1)
            VStack(alignment: .leading, spacing: spacing) { rest }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
        }
    }
}
