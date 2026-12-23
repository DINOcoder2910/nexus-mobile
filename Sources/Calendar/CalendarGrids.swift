import SwiftUI
import NexusCore

/// Day, 3 days and Week: the days side by side on one time grid, midnight to midnight, opened scrolled to the hour before now.
/// All-day events and deadlines sit in a strip above the grid. Things that start close together share the
/// column's width; one that starts later lies over the earlier one, set in a little (DayLayout.stack, the laptop's).
/// Five or more days on a phone-width screen draw narrow: a thin hour gutter, the weekday over the date, smaller blocks without the time.
struct TimeGridView: View {
    let days: [String]
    let today: String
    /// How full each day is, by day (empty: not said).
    let loads: [String: WeekPlan.Day]
    let timed: (String) -> [CalThing]
    let allDay: (String) -> [CalThing]
    let tap: (CalThing) -> Void
    let openDay: (String) -> Void
    let newEvent: (String, Int) -> Void
    let dropTask: (String, String, Int) -> Bool
    /// What he is working on over the days (Stretches.swift); nil: not shown.
    var stretches: StretchBoard?

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var targetDay: String?
    /// The grid's own width: a drawer beside it, or a narrow window, leaves each day less.
    @State private var width: CGFloat = 0

    private var hourHeight: CGFloat { sizeClass == .compact ? 48 : 56 }
    /// The iPhone's Week: seven columns of about 50 points each.
    private var narrow: Bool { sizeClass == .compact && days.count >= 5 }
    private var gutter: CGFloat { narrow ? 30 : 48 }
    /// Room at the right, so the last day's blocks don't run into the screen's edge.
    private var margin: CGFloat { narrow ? 4 : 12 }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let stretches { strip(stretches) }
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: the header and the all-day strip

    private var header: some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let things = allDay(day)
                let room = days.count == 1 ? 6 : narrow ? 3 : 2
                VStack(alignment: .leading, spacing: 4) {
                    // one day alone is named in the page's head already
                    if days.count > 1 { Button { openDay(day) } label: { dayLabel(day) }.buttonStyle(.plain) }
                    load(day).padding(.horizontal, narrow ? 3 : 1).padding(.bottom, 2)
                    ForEach(things.prefix(room)) { th in
                        Button { tap(th) } label: { pill(th) }.buttonStyle(.plain)
                            .accessibilityIdentifier(th.task == nil ? "cal-allday" : "cal-allday-task")
                    }
                    if things.count > room {
                        Button(narrow ? "+\(things.count - room)" : "+\(things.count - room) more") { openDay(day) }
                            .font(.nx(.caption2)).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, narrow ? 1 : 4).padding(.trailing, narrow ? 1 : 6)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(.trailing, margin)
    }

    /// What he is working on, a bar across its days, with + in the hours' column.
    private func strip(_ board: StretchBoard) -> some View {
        HStack(alignment: .top, spacing: 0) {
            StretchAdd(board: board, today: days.contains(today) ? today : days.first ?? today)
                .frame(width: gutter)
            StretchStrip(board: board, days: days, today: today, look: narrow ? .slim : .strip, ruled: false)
        }
        .padding(.trailing, margin)
    }

    /// A day's name: its number and weekday as in the Planner's heads; a seventh of a phone has the weekday's letter over the date.
    @ViewBuilder
    private func dayLabel(_ day: String) -> some View {
        if narrow {
            let isToday = day == today
            VStack(spacing: 2) {
                Text(String(TodayView.weekday(day, short: true).prefix(1))).font(.nx(.caption2, .semibold)).foregroundStyle(isToday ? Theme.accent : .secondary)
                Text(String(Int(day.suffix(2)) ?? 0))
                    .font(.nx(.subheadline, .semibold))
                    .foregroundStyle(isToday ? Color.white : .primary)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(isToday ? Theme.accent : Color.clear, in: Circle())
            }
            .frame(maxWidth: .infinity)
        } else {
            DayName(day: day, today: today).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
    }

    /// How full the day is. A day gone by says nothing, and keeps the room so the strip under it stands in line with the others.
    @ViewBuilder
    private func load(_ day: String) -> some View {
        if let d = loads[day] {
            if days.count == 1 {
                if !d.past { DayLoad(day: d, size: 13).frame(maxWidth: sizeClass == .compact ? .infinity : 260, alignment: .leading).accessibilityIdentifier("cal-day-load") }
            } else {
                let each: CGFloat = (width - gutter - margin) / CGFloat(max(1, days.count))
                DayLoad(day: d, words: narrow || (width > 0 && each < 96) ? .short : .full, size: narrow ? 10 : 11.5)
                    .opacity(d.past ? 0 : 1)
                    .accessibilityHidden(d.past)
                    .accessibilityIdentifier(d.past ? "cal-day-gone" : "cal-day-load")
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
        let placed = DayLayout.stack(things.map { DayLayout.Span(id: $0.id, start: $0.start, end: $0.end) })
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
                ZStack(alignment: .topLeading) {
                    // the line under the blocks, its dot over them: a block that is on now draws its own piece of the line, behind its words
                    if day == today { atNow { m in nowRule.offset(y: CGFloat(m) * (hh / 60) - 0.75) } }
                    ForEach(placed) { pl in
                        if let th = byId[pl.id] { placedBlock(th, pl, columnWidth: g.size.width) }
                    }
                    if day == today {
                        atNow { m in Circle().fill(Theme.late).frame(width: 8, height: 8).offset(x: -4, y: CGFloat(m) * (hh / 60) - 4) }
                            .zIndex(1000)
                    }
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

    /// A block at its place: from its start to its end, in its share of the column's width, a step in for each block it lies over.
    private func placedBlock(_ th: CalThing, _ pl: DayLayout.Stacked, columnWidth: CGFloat) -> some View {
        let inset: CGFloat = CGFloat(pl.depth) * (narrow ? 5 : 14)
        let each: CGFloat = (columnWidth - inset) / CGFloat(max(1, pl.columns))
        let w: CGFloat = max(0, each * CGFloat(pl.span) - 2)
        let perMinute: CGFloat = hourHeight / 60
        let height: CGFloat = max(18, CGFloat(pl.end - pl.start) * perMinute - 1)
        let bare: CGFloat = min(height, CGFloat(pl.bare) * perMinute)
        let x: CGFloat = inset + CGFloat(pl.column) * each + 1
        let y: CGFloat = CGFloat(pl.start) * perMinute
        let over: Bool = pl.level > 0
        return block(th, tall: pl.end - pl.start >= 45, slim: narrow || w < 72, width: w, room: bare)
            .frame(width: w, height: height)
            // an edge of the page's own tone keeps it apart from what it lies over
            .background { if over { RoundedRectangle(cornerRadius: 6.5).fill(Kit.page).padding(-1.5) } }
            .offset(x: x, y: y)
            .zIndex(Double(pl.level))
    }

    /// A place on the grid to a time, to the quarter hour.
    private func snap(_ y: CGFloat) -> Int {
        let m = Int((y / hourHeight * 60).rounded(.down))
        return max(0, min(23 * 60 + 45, m / 15 * 15))
    }

    /// The name with its ring and due flag. `slim`: a narrow block's smaller words, with no ring.
    private func name(_ th: CalThing, slim: Bool, lines: Int, width: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            // a task's ring ticks it (for the day it is drawn on), as on the laptop
            if let t = th.task, !slim {
                TickRing(task: t, day: th.day, size: 13).alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 2 }
            }
            let narrow = slim ? narrowName(th.title, width: width - 6) : nil
            Text(narrow?.words ?? th.title)
                .font(narrow?.font ?? .caption.weight(.semibold))
                .lineLimit(lines)
                .accessibilityLabel(th.title)
            // due the day it is planned: the all-day strip leaves its deadline out, so the block carries the flag
            if case .task(let t) = th.kind, let d = th.day, t.due == d {
                Image(systemName: "flag.fill").font(.system(size: slim ? 7 : 9)).foregroundStyle(d < today ? Theme.late : Theme.soon)
                    .accessibilityLabel("Due this day")
                    .accessibilityIdentifier("cal-due-here")
            }
        }
    }

    /// The name, and the time under it where both fit above what lies over the block.
    @ViewBuilder
    private func words(_ th: CalThing, tall: Bool, slim: Bool, lines: Int, width: CGFloat) -> some View {
        if tall && !slim {
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 1) {
                    name(th, slim: slim, lines: lines, width: width)
                    Text(th.timeText).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(1)
                }
                name(th, slim: slim, lines: lines, width: width)
            }
        } else {
            name(th, slim: slim, lines: lines, width: width)
        }
    }

    /// `room`: the height its words have before another block covers it.
    @ViewBuilder
    private func block(_ th: CalThing, tall: Bool, slim: Bool, width: CGFloat, room: CGFloat) -> some View {
        let isTask = th.task != nil
        let slide: CGFloat = CGFloat(th.end - th.start) * (hourHeight / 60) - 40
        let line: CGFloat = slim ? 13 : 15.5
        let lines: Int = tall ? min(slim ? 4 : 3, max(1, Int((room - 6) / line))) : 1
        let base = words(th, tall: tall, slim: slim, lines: lines, width: width)
        .padding(.leading, slim ? 5 : 8)
        .padding(.trailing, slim ? 1 : 3)
        .padding(.vertical, 3)
        // the block's own fill again behind its words: the line of the time now stops at them instead of striking them out
        .background { fill(th).padding(.leading, 5) }
        .frame(maxHeight: max(18, room), alignment: .topLeading)
        // something long that began above the screen keeps its name in sight: without this it was a grey band with no words
        .visualEffect { words, g in words.offset(y: max(0, min(-g.frame(in: .scrollView(axis: .vertical)).minY, slide))) }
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

    /// The iPhone's Week: the name at the largest size at which its longest word fits its column. A word that doesn't fit was broken
    /// anywhere ("Economi / cs"). One too long for even the smallest size ("calculations" in a block set in over another) breaks
    /// between syllables, with a hyphen.
    private func narrowName(_ title: String, width: CGFloat) -> (words: String, font: Font) {
        let words = title.split(separator: " ").map(String.init)
        let sizes: [CGFloat] = [11, 10.5, 10, 9.5, 9]
        func fits(_ word: String, _ size: CGFloat) -> Bool {
            let font = UIFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
            return (word as NSString).size(withAttributes: [.font: font]).width <= width
        }
        func font(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold).width(.condensed) }
        if let size = sizes.first(where: { size in words.allSatisfy { fits($0, size) } }) { return (title, font(size)) }
        return (words.map { fits($0, 9) ? $0 : Self.syllables($0) }.joined(separator: " "), font(9))
    }

    /// A word with a soft hyphen at each place it may break; it shows only where a line does break there.
    private static func syllables(_ word: String) -> String {
        let whole = word as NSString
        let out = NSMutableString(string: word)
        let locale = Locale(identifier: "en_US") as CFLocale
        var at: CFIndex = whole.length
        while at > 0 {
            at = CFStringGetHyphenationLocationBeforeIndex(whole as CFString, at, CFRange(location: 0, length: whole.length), 0, locale, nil)
            if at == kCFNotFound || at <= 0 { break }
            out.insert("\u{00AD}", at: at)
        }
        return out as String
    }
}

/// Month: six weeks from the Monday before the 1st. Each day shows what fits (dots on a phone); tap a day to open it.
struct MonthGridView: View {
    let days: [String]
    let month: String
    let today: String
    let compact: Bool
    /// How full each day is, by day (empty: not said).
    let loads: [String: WeekPlan.Day]
    let things: (String) -> [CalThing]
    let openDay: (String) -> Void
    /// What he is working on over the days (Stretches.swift); nil: not shown.
    var stretches: StretchBoard?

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
                                    cell(days[i], height: rowH, week: week(r)).frame(width: colW, height: rowH, alignment: .top)
                                }
                            }
                        }
                        .modifier(StretchWeek(board: stretches, week: week(r), today: today, look: look, tapDay: openDay))
                    }
                }
            }
        }
    }

    private var look: StretchLook { compact ? .thin : .month }

    private func week(_ r: Int) -> [String] {
        let first = r * 7
        guard first < days.count else { return [] }
        return Array(days[first..<min(first + 7, days.count)])
    }

    /// The room the week's bars take under the number, with the gap after it.
    private func barRoom(_ week: [String]) -> CGFloat {
        guard let stretches else { return 0 }
        let depth: Int = StretchRoom.depth(stretches, week)
        return depth == 0 ? 0 : look.room(depth) - look.gap + 2
    }

    private func cell(_ day: String, height: CGFloat, week: [String]) -> some View {
        let list = things(day)
        let inMonth = day.prefix(7) == month.prefix(7)
        let isToday = day == today
        // the lines that fit under the number; when there is more, the last of them says how many (a day that ran over stood
        // higher than the days beside it)
        let free: CGFloat = height - 29 - barRoom(week)
        let fits = max(0, Int(free / 16.6))
        let room = list.count > fits ? max(0, fits - 1) : fits
        // the planned time stands on the days to come that have some, amber when it is more than fits
        let full: WeekPlan.Day? = loads[day].flatMap { !$0.past && $0.load > 0 ? $0 : nil }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(String(Int(day.suffix(2)) ?? 0))
                    .font(.nx(.caption, isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? Color.white : inMonth ? .primary : .secondary)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(isToday ? Theme.accent : Color.clear, in: Circle())
                Spacer(minLength: 0)
                if let full, !compact {
                    Text(full.loadWords).font(.nx(size: 11, full.over ? .medium : .regular)).foregroundStyle(full.over ? Theme.soon : Kit.faint)
                        .lineLimit(1).padding(.trailing, 3)
                        .accessibilityLabel(full.spoken)
                        .accessibilityIdentifier("cal-month-load")
                }
            }
            if compact {
                // a phone's day has no room for the words: the bar alone
                if let full {
                    LoadBar(day: full, height: 3).padding(.horizontal, 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(full.spoken)
                        .accessibilityIdentifier("cal-month-load")
                } else {
                    Color.clear.frame(height: 3)
                }
                if let stretches { StretchRoom(board: stretches, week: week, look: look) }
                HStack(spacing: 2) {
                    ForEach(list.prefix(4)) { th in Circle().fill(th.color).frame(width: 5, height: 5) }
                }
                .padding(.leading, 4)
            } else {
                if let stretches { StretchRoom(board: stretches, week: week, look: look) }
                ForEach(list.prefix(room)) { th in
                    HStack(spacing: 3) {
                        Circle().fill(th.color).frame(width: 6, height: 6)
                        Text(th.title).font(.nx(.caption2)).lineLimit(1)
                    }
                }
                if list.count > room && fits > 0 {
                    Text("+\(list.count - room)").font(.nx(.caption2)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(inMonth ? 1 : 0.55)
        .background { if let stretches { StretchMark(board: stretches, day: day) } }
        .overlay(alignment: .top) { Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5) }
        .overlay(alignment: .leading) { Rectangle().fill(Color(uiColor: .separator)).frame(width: 0.5) }
        .contentShape(Rectangle())
        .onTapGesture { openDay(day) }
    }
}
