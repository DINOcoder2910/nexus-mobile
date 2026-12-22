import SwiftUI
import NexusCore

/// Day, 3 days and Week: the days side by side on one time grid, midnight to midnight, opened scrolled to the hour before now.
/// All-day events and deadlines sit in a strip above the grid. Overlapping things share the column's width.
/// Five or more days on a phone-width screen draw narrow: a thin hour gutter, the weekday over the date, smaller blocks without the time.
struct TimeGridView: View {
    let days: [String]
    let today: String
    let timed: (String) -> [CalThing]
    let allDay: (String) -> [CalThing]
    let tap: (CalThing) -> Void
    let openDay: (String) -> Void
    let newEvent: (String, Int) -> Void
    let dropTask: (String, String, Int) -> Bool

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var targetDay: String?

    private var hourHeight: CGFloat { sizeClass == .compact ? 48 : 56 }
    /// The iPhone's Week: seven columns of about 50 points each.
    private var narrow: Bool { sizeClass == .compact && days.count >= 5 }
    private var gutter: CGFloat { narrow ? 30 : 48 }
    /// Room at the right, so the last day's blocks don't run into the screen's edge.
    private var margin: CGFloat { narrow ? 4 : 12 }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        ForEach(days, id: \.self) { day in
                            column(day)
                                .frame(maxWidth: .infinity)
                                .overlay(alignment: .leading) { Rectangle().fill(Color(uiColor: .separator)).frame(width: 0.5) }
                        }
                    }
                    .frame(height: hourHeight * 24)
                    .padding(.trailing, margin)
                    .padding(.vertical, 10)
                }
                .onAppear {
                    let h = Calendar.current.component(.hour, from: Date())
                    // a little under the top: right at it, the hour's own label is cut in half
                    proxy.scrollTo("h\(max(0, h - 1))", anchor: UnitPoint(x: 0.5, y: 0.03))
                }
            }
        }
    }

    // MARK: the header and the all-day strip

    private var header: some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let things = allDay(day)
                let room = days.count == 1 ? 6 : narrow ? 3 : 2
                VStack(spacing: 4) {
                    // one day alone is named in the page's head already
                    if days.count > 1 { Button { openDay(day) } label: { dayLabel(day) }.buttonStyle(.plain) }
                    ForEach(things.prefix(room)) { th in
                        Button { tap(th) } label: { pill(th) }.buttonStyle(.plain)
                            .accessibilityIdentifier(th.task == nil ? "cal-allday" : "cal-allday-task")
                    }
                    if things.count > room {
                        Button(narrow ? "+\(things.count - room)" : "+\(things.count - room) more") { openDay(day) }
                            .font(.nx(.caption2)).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, narrow ? 1 : 2)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .padding(.trailing, margin)
    }

    private func dayLabel(_ day: String) -> some View {
        let parts = Days.label(day).split(separator: " ")
        let isToday = day == today
        let weekday = parts.first.map { String($0) } ?? ""
        let date = Text(parts.count > 1 ? String(parts[1]) : "")
            .font(.nx(.subheadline, .semibold))
            .foregroundStyle(isToday ? Color.white : .primary)
            .frame(minWidth: 26, minHeight: 26)
            .background(isToday ? Theme.accent : Color.clear, in: Circle())
        return Group {
            if narrow {
                // the weekday over the date: a seventh of a phone has no room for both on one line
                VStack(spacing: 2) {
                    Text(String(weekday.prefix(1))).font(.nx(.caption2, .semibold)).foregroundStyle(isToday ? Theme.accent : .secondary)
                    date
                }
            } else {
                HStack(spacing: 5) {
                    Text(weekday).font(.nx(.caption, .semibold)).foregroundStyle(isToday ? Theme.accent : .secondary)
                    date
                }
            }
        }
    }

    private func pill(_ th: CalThing) -> some View {
        HStack(spacing: 3) {
            if !narrow, case .deadline = th.kind { Image(systemName: "flag.fill").imageScale(.small) }
            Text(th.title).lineLimit(narrow ? 2 : 1)
        }
        .font(narrow ? .system(size: 9.5, weight: .medium).width(.condensed) : .caption2.weight(.medium))
        .padding(.horizontal, narrow ? 2 : 5)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(th.task == nil ? Color.primary : th.color)
        .background(th.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
    }

    // MARK: the grid

    private var hourLabels: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                Text(h == 0 ? "" : hourText(h))
                    .font(.nx(.caption2)).foregroundStyle(.secondary).monospacedDigit()
                    .frame(width: gutter - (narrow ? 3 : 6), height: hourHeight, alignment: .topTrailing)
                    .offset(y: -7)
                    .id("h\(h)")
            }
        }
        .frame(width: gutter, alignment: .leading)
    }

    private func hourText(_ h: Int) -> String {
        let d = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
        return narrow ? d.formatted(.dateTime.hour(.defaultDigits(amPM: .narrow))) : d.formatted(.dateTime.hour())
    }

    private func column(_ day: String) -> some View {
        let things = timed(day)
        let placed = DayLayout.place(things.map { DayLayout.Span(id: $0.id, start: $0.start, end: $0.end) })
        let byId = Dictionary(things.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hh = hourHeight
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    VStack(spacing: 0) {
                        Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5)
                        Spacer(minLength: 0)
                    }
                    .frame(height: hh)
                }
            }
            if day == today && days.count > 1 { Theme.accent.opacity(0.05) }
            if targetDay == day { Theme.accent.opacity(0.06) }
            GeometryReader { g in
                // the line under the blocks, its dot over them: a block that is on now draws its own piece of the line, behind its words
                if day == today { atNow { m in nowRule.offset(y: CGFloat(m) * (hh / 60) - 0.75) } }
                ForEach(placed) { pl in
                    if let th = byId[pl.id] { placedBlock(th, pl, columnWidth: g.size.width) }
                }
                if day == today {
                    atNow { m in Circle().fill(Theme.late).frame(width: 8, height: 8).offset(x: -4, y: CGFloat(m) * (hh / 60) - 4) }
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture(count: 2).onEnded { v in newEvent(day, snap(v.location.y)) })
        .dropDestination(for: String.self) { ids, location in
            var done = false
            for id in ids where dropTask(id, day, snap(location.y)) { done = true }
            targetDay = nil
            return done
        } isTargeted: { on in
            if on { targetDay = day } else if targetDay == day { targetDay = nil }
        }
    }

    /// A block at its place: its share of the column's width, from its start to its end.
    private func placedBlock(_ th: CalThing, _ pl: DayLayout.Placed, columnWidth: CGFloat) -> some View {
        let cols: CGFloat = CGFloat(max(1, pl.columns))
        let w: CGFloat = columnWidth / cols
        let perMinute: CGFloat = hourHeight / 60
        let length: CGFloat = CGFloat(pl.end - pl.start) * perMinute
        let x: CGFloat = CGFloat(pl.column) * w + 1
        let y: CGFloat = CGFloat(pl.start) * perMinute
        return block(th, tall: pl.end - pl.start >= 45, width: w - 2)
            .frame(width: max(0, w - 2), height: max(18, length - 1))
            .offset(x: x, y: y)
    }

    /// A place on the grid to a time, to the quarter hour.
    private func snap(_ y: CGFloat) -> Int {
        let m = Int((y / hourHeight * 60).rounded(.down))
        return max(0, min(23 * 60 + 45, m / 15 * 15))
    }

    /// The name with its ring and due flag, and the time under it when there is room.
    private func words(_ th: CalThing, tall: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // a task's ring ticks it (for the day it is drawn on), as on the laptop
                if let t = th.task, !narrow {
                    TickRing(task: t, day: th.day, size: 13).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 2 }
                }
                Text(th.title)
                    .font(narrow ? narrowFont(th.title, width: width - 6) : .caption.weight(.semibold))
                    .lineLimit(tall ? (narrow ? 4 : 3) : 1)
                // due the day it is planned: the all-day strip leaves its deadline out, so the block carries the flag
                if case .task(let t) = th.kind, let d = th.day, t.due == d {
                    Image(systemName: "flag.fill").font(.system(size: narrow ? 7 : 9)).foregroundStyle(d < today ? Theme.late : Theme.soon)
                        .accessibilityLabel("Due this day")
                        .accessibilityIdentifier("cal-due-here")
                }
            }
            if tall && !narrow {
                Text(th.timeText).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func block(_ th: CalThing, tall: Bool, width: CGFloat) -> some View {
        let isTask = th.task != nil
        let room: CGFloat = CGFloat(th.end - th.start) * (hourHeight / 60) - 40
        let base = words(th, tall: tall, width: width)
        .padding(.leading, narrow ? 5 : 8)
        .padding(.trailing, narrow ? 1 : 3)
        .padding(.vertical, 3)
        // the block's own fill again behind its words: the line of the time now stops at them instead of striking them out
        .background { fill(th).padding(.leading, 5) }
        // something long that began above the screen keeps its name in sight: without this it was a grey band with no words
        .visualEffect { words, g in words.offset(y: max(0, min(-g.frame(in: .scrollView(axis: .vertical)).minY, room))) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) { back(th) }
        .overlay(alignment: .leading) { Capsule().fill(th.color).frame(width: 2.5).padding(.vertical, 3).padding(.leading, 2) }
        .overlay {
            if isTask {
                RoundedRectangle(cornerRadius: 5).strokeBorder(th.color.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture { tap(th) }
        if let t = th.task, case .task = th.kind {
            base.draggable(t.id) {
                Text(t.text).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        } else {
            base
        }
    }

    /// A block's fill over the page: the page's colour under it keeps the hour lines from running through its words.
    private func fill(_ th: CalThing) -> some View {
        th.color.opacity(th.task != nil ? 0.08 : 0.14).background(Kit.page)
    }

    /// The block behind its words: the fill, and the line of the time now when the block is on.
    private func back(_ th: CalThing) -> some View {
        ZStack(alignment: .topLeading) {
            fill(th)
            if th.day == today {
                atNow { m in
                    if m >= th.start && m < th.end { nowRule.offset(y: CGFloat(m - th.start) * (hourHeight / 60) - 0.75) }
                }
            }
        }
    }

    private var nowRule: some View { Rectangle().fill(Theme.late).frame(height: 1.5) }

    /// Something placed by the time now, in minutes from midnight, moved on each minute.
    private func atNow<V: View>(@ViewBuilder _ content: @escaping (Int) -> V) -> some View {
        TimelineView(.everyMinute) { ctx in
            let c = Calendar.current
            content(c.component(.hour, from: ctx.date) * 60 + c.component(.minute, from: ctx.date))
        }
        .allowsHitTesting(false)
    }

    /// The iPhone's Week: the largest size at which the name's longest word fits its column. A word that doesn't fit is broken in
    /// the middle ("Economi / cs").
    private func narrowFont(_ title: String, width: CGFloat) -> Font {
        let words = title.split(separator: " ").map(String.init)
        let sizes: [CGFloat] = [11, 10.5, 10, 9.5, 9, 8.5]
        let fits = sizes.first { size in
            let font = UIFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
            return words.allSatisfy { ($0 as NSString).size(withAttributes: [.font: font]).width <= width }
        }
        return .system(size: fits ?? 8.5, weight: .semibold).width(.condensed)
    }
}

/// Month: six weeks from the Monday before the 1st. Each day shows what fits (dots on a phone); tap a day to open it.
struct MonthGridView: View {
    let days: [String]
    let month: String
    let today: String
    let compact: Bool
    let things: (String) -> [CalThing]
    let openDay: (String) -> Void

    private let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { w in
                    Text(compact ? String(w.prefix(1)) : w)
                        .font(.nx(.caption, .semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            Divider()
            GeometryReader { g in
                let rowH = g.size.height / 6
                let colW = g.size.width / 7
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { c in
                                let i = r * 7 + c
                                if i < days.count {
                                    cell(days[i], height: rowH).frame(width: colW, height: rowH)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func cell(_ day: String, height: CGFloat) -> some View {
        let list = things(day)
        let inMonth = day.prefix(7) == month.prefix(7)
        let isToday = day == today
        let room = max(0, Int((height - 30) / 16))
        return VStack(alignment: .leading, spacing: 2) {
            Text(String(Int(day.suffix(2)) ?? 0))
                .font(.nx(.caption, isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.white : inMonth ? .primary : .secondary)
                .frame(minWidth: 22, minHeight: 22)
                .background(isToday ? Theme.accent : Color.clear, in: Circle())
            if compact {
                HStack(spacing: 2) {
                    ForEach(list.prefix(4)) { th in Circle().fill(th.color).frame(width: 5, height: 5) }
                }
                .padding(.leading, 4)
            } else {
                ForEach(list.prefix(room)) { th in
                    HStack(spacing: 3) {
                        Circle().fill(th.color).frame(width: 6, height: 6)
                        Text(th.title).font(.nx(.caption2)).lineLimit(1)
                    }
                }
                if list.count > room && room > 0 {
                    Text("+\(list.count - room)").font(.nx(.caption2)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(inMonth ? 1 : 0.55)
        .overlay(alignment: .top) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5) }
        .overlay(alignment: .leading) { Rectangle().fill(Color(uiColor: .separator)).frame(width: 0.5) }
        .contentShape(Rectangle())
        .onTapGesture { openDay(day) }
    }
}
