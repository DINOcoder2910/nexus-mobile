import SwiftUI
import NexusCore

/// The Planner's All: every open task in one list (NexusCore `PlanAll`), under a week of days that stays at the top while the list
/// goes by, so any task drags onto a day. The laptop's PlanAll.tsx. What Show hides from the days is still in it.
struct PlannerAll: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    let week: WeekPlan.Week
    @Binding var hot: String?
    @State private var open: Set<String> = []
    @State private var adding: String?
    /// How many rows are drawn: more as the page is scrolled down to them, as the task bank does.
    @State private var drawn = PlannerAll.step
    static let step = 40

    var body: some View {
        let p = store.planning
        let all = PlanAll.sections(p)
        let total = all.reduce(0) { $0 + $1.rows.count }
        VStack(alignment: .leading, spacing: 14) {
            sum(all, PlanAll.count(p), parked: p.tasks(.someday).count)
            HeadInSight(spacing: 12, back: AnyView(Kit.page), reach: 8) {
                strip
            } rest: {
                if total == 0 {
                    Text("Nothing left to do. A task you add shows here until it is done.").font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.vertical, 12)
                }
                ForEach(first(drawn, of: all)) { s in section(s, count: all.first { $0.id == s.id }?.rows.count ?? 0) }
                if total > drawn {
                    // two screens before its end the list grows; a new sign each time, so it asks again
                    Color.clear.frame(height: 1)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .named(PageOfHeads.space)).minY < 2400 } action: { near in
                            if near { drawn += Self.step }
                        }
                        .id(drawn)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-all")
    }

    private func sum(_ all: [PlanAll.Section], _ count: String, parked: Int) -> some View {
        let late = all.first { $0.id == "late" }?.rows.count ?? 0
        let none = all.first { $0.id == "none" }?.rows.count ?? 0
        let repeats = all.first { $0.id == "repeats" }?.rows.count ?? 0
        return (Text(count).fontWeight(.medium).foregroundColor(Kit.ink)
            + Text(late > 0 ? ", " : "") + Text(late > 0 ? "\(late) late" : "").fontWeight(.medium).foregroundColor(Theme.late)
            + Text(none > 0 ? ", \(none) with no day" : "")
            + Text(repeats > 0 ? ", \(repeats) \(repeats == 1 ? "repeats" : "repeat")" : "") + Text(". Drag any of them onto a day.")
            + Text(parked > 0 ? " \(parked) parked for someday \(parked == 1 ? "is" : "are") in Tasks." : "").foregroundColor(Kit.faint))
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("plan-all-sum")
    }

    /// The days to drop on: the iPhone's are narrow, so each says its weekday, its number and how full it is by the bar alone.
    private var strip: some View {
        let narrow = sizeClass == .compact
        return HStack(spacing: narrow ? 3 : 6) {
            ForEach(week.days, id: \.date) { d in
                let isToday = d.date == week.today
                VStack(alignment: narrow ? .center : .leading, spacing: 3) {
                    if narrow {
                        Text(TodayView.weekday(d.date, short: true)).font(.nx(size: 11)).foregroundStyle(isToday ? Theme.accent : Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(Int(d.date.suffix(2)) ?? 0)").font(.nx(size: 17, .bold, display: true)).foregroundStyle(isToday ? Theme.accent : Kit.ink)
                        LoadBar(day: d, height: 4, scale: week.scale)
                    } else {
                        DayName(day: d.date, today: week.today)
                        DayLoad(day: d, scale: week.scale)
                    }
                }
                .padding(.horizontal, narrow ? 5 : 9).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: narrow ? .center : .leading)
                .background(hot == d.date ? Theme.accent.opacity(0.18) : isToday ? Kit.accentWash.opacity(0.8) : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hot == d.date ? Theme.accent : .clear, lineWidth: 1.5))
                .contentShape(Rectangle())
                .modifier(DayDrop(enabled: true, day: d.date, hot: $hot) { ids in drop(ids, on: d.date) })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Days.label(d.date)), \(d.spoken)")
                .accessibilityIdentifier("plan-all-day-\(d.date)")
            }
        }
        .padding(.vertical, 6)
    }

    private func section(_ s: PlanAll.Section, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(s.label).font(.nx(size: 15, .semibold, display: true)).foregroundStyle(s.id == "late" ? Theme.late : s.id == "today" ? Theme.accent : Kit.ink)
                Text("\(count)").font(.nx(size: 12.5)).foregroundStyle(Kit.faint)
            }
            .padding(.top, 6).padding(.bottom, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("plan-all-head-\(s.id)")
            ForEach(s.rows) { t in
                // on the iPhone a hold is the drag to a day; the task's page has what the menu had
                TaskListRow(task: t, lens: .all, open: $open, adding: $adding, menu: !Device.isPhone)
                Rectangle().fill(Kit.line).frame(height: 1)
            }
        }
    }

    private func first(_ n: Int, of all: [PlanAll.Section]) -> [PlanAll.Section] {
        var left = n, out: [PlanAll.Section] = []
        for var s in all where left > 0 {
            s.rows = Array(s.rows.prefix(left))
            left -= s.rows.count
            out.append(s)
        }
        return out
    }

    /// A task dropped on a day moves there from its next day (or the one it slipped from), or is planned there.
    private func drop(_ ids: [String], on day: String) -> Bool {
        hot = nil
        var done = false
        for id in ids {
            guard let t = store.task(id), store.canEdit(t), !t.plannedDays.contains(day) else { continue }
            withAnimation(Kit.spring) { store.move(t, from: PlanAll.movesFrom(t, today: store.today), to: day) }
            done = true
        }
        return done
    }
}
