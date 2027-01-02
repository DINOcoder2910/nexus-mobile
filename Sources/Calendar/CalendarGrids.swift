import SwiftUI
import NexusCore

/// Day, 3 days and Week: the days side by side on one time grid, opened scrolled to the hour before now. The hours outside the day
/// fold away at each end until they are opened or something is in them, and the open time between is lit (OpenTime.swift).
/// The days run edge to edge from their heads to the foot with a hairline between them, today's washed in the accent. Each head has the
/// day's ribbon; all-day events and deadlines are two lines under it, then "+1". Things that start close together share the
/// column's width; one that starts later lies over the earlier one, set in a little (DayLayout.stack, the laptop's).
/// Five or more days on a phone-width screen draw narrow: a thin hour gutter, the weekday over the date, smaller blocks without the time.
struct TimeGridView: View {
    let days: [String]
    let today: String
    /// The time now in minutes of `today`, the date by the clock.
    let now: Int
    /// How full each day is, by day (empty: not said).
    let loads: [String: WeekPlan.Day]
    let timed: (String) -> [CalThing]
    let allDay: (String) -> [CalThing]
    let tap: (CalThing) -> Void
    let openDay: (String) -> Void
    let newEvent: (String, Int) -> Void
    let dropTask: (String, String, Int) -> Bool
    /// An event's sheet, asked for from its hold menu.
    let show: (EventSheet) -> Void
    /// Whether the open time is lit.
    var lit = true
    /// What he is working on over the days (Stretches.swift); nil: not shown.
    var stretches: StretchBoard?
    /// The iPhone's: what has no time is two rows of bars that open to all, and the hours run under the tab bar.
    var phone = false
    /// The second time zone's hours, beside his own.
    var other: SecondHours?

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.space) private var space
    @State private var targetDay: String?
    /// The grid's own width: a drawer beside it, or a narrow window, leaves each day less.
    @State private var width: CGFloat = 0
    /// The hours before and after the day, opened by hand.
    @State private var early = false
    @State private var late = false
    /// One day alone shows all of its all-day band (among others, "+1" opens the day).
    @State private var openBand = false
    @State private var bandHeight: CGFloat = 0
    /// The iPhone's bars over the hours are all open.
    @AppStorage(PhonePage.foldKey("calendar", "bars")) private var barsOpen = false
    @ScaledMetric(relativeTo: .caption) private var pillLine: CGFloat = 21

    private var hourHeight: CGFloat { sizeClass == .compact ? space.row - 2 : space.row + 8 }
    /// The iPhone's Week: seven columns of about 50 points each.
    private var narrow: Bool { sizeClass == .compact && days.count >= 5 }
    /// His own hours' column, next to the days.
    private var own: CGFloat { narrow ? 30 : 48 }
    private static let otherWidth: CGFloat = 50
    /// The other place's hours, where they fit: not in the upright iPhone's Week, whose seven days have about 50 points each.
    private var beside: SecondHours? {
        guard narrow else { return other }
        let left: CGFloat = width - own - Self.otherWidth
        return left / CGFloat(max(1, days.count)) >= 64 ? other : nil
    }
    /// Everything before the days: the heads, the bands, the bars and the hours all keep this width.
    private var gutter: CGFloat { beside == nil ? own : own + Self.otherWidth }

    /// One day's width.
    private var each: CGFloat { max(0, (width - gutter) / CGFloat(max(1, days.count))) }
    /// Wide enough for the planned time beside the day's name.
    private var oneLine: Bool { each >= 136 }
    /// The air at the sides of a day's head and its all-day lines.
    private var side: CGFloat { narrow ? 3 : each >= 136 ? 10 : 6 }
    /// Too narrow for "of 6h" and "open".
    private var short: Bool { narrow || (width > 0 && each < 96) }

    private var hours: OpenDay.Hours {
        OpenDay.hours(days.flatMap { timed($0).map(\.seg) }, now: days.contains(today) ? now : nil, early: early, late: late)
    }

    var body: some View {
        let h = hours
        VStack(spacing: 0) {
            if phone {
                // (one day alone is named in the bar and the week strip)
                if days.count > 1 { heads }
                phoneBars
                PlanLine()
            } else {
                VStack(spacing: 0) {
                    heads
                    allDayBand
                    if let stretches { strip(stretches) }
                }
                PlanLine()
            }
            // (the iPhone's one day has no heads for the place's name)
            if phone, days.count == 1, let beside {
                otherName(beside).padding(.top, 5).frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        if h.from > 0 || early {
                            HourFold(words: early ? "Fold the early hours" : "Midnight to \(TimeWords.clockAp(h.from))", opened: early, id: "cal-fold-early") { early.toggle() }
                                .id("fold-early")
                        }
                        HStack(alignment: .top, spacing: 0) {
                            if let beside { otherHours(h, beside) }
                            hourLabels(h)
                            ForEach(days, id: \.self) { day in
                                column(day, h)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: hourHeight * CGFloat(h.to - h.from) / 60)
                        .padding(.vertical, 10)
                        if h.to < 24 * 60 || late {
                            HourFold(words: late ? "Fold the late hours" : "\(TimeWords.clockAp(h.to)) to midnight", opened: late, id: "cal-fold-late") { late.toggle() }
                        }
                    }
                }
                .modifier(PhoneRunsUnder(on: phone))
                .onAppear {
                    let at = min(h.to / 60 - 1, max(h.from / 60, now / 60 % 24 - 1))
                    // a little under the top: right at it, the hour's own label is cut in half
                    proxy.scrollTo("h\(at)", anchor: UnitPoint(x: 0.5, y: 0.03))
                }
                // hours opened above come in over what he looks at: the last few of them show
                .onChange(of: early) { _, on in
                    DispatchQueue.main.async {
                        if on { proxy.scrollTo("h\(max(0, h.foldFrom / 60 - 3))", anchor: .top) } else { proxy.scrollTo("fold-early", anchor: .top) }
                    }
                }
            }
        }
        // (behind the heads and the hours at once, so the lines and today's wash run to the foot whatever the hours come to)
        .background { if phone { ground.ignoresSafeArea(.container, edges: .bottom) } else { ground } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The hairline before each day, and today's wash.
    private var ground: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter)
            ForEach(days, id: \.self) { day in
                Rectangle().fill(day == today && days.count > 1 ? Theme.accent.opacity(0.045) : Color.clear)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) { PlanLine(upright: true) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: the heads and the all-day band

    private var heads: some View {
        HStack(alignment: .top, spacing: 0) {
            if let beside { otherName(beside).padding(.top, 9) } else { Color.clear.frame(width: gutter, height: 1) }
            ForEach(days, id: \.self) { day in
                VStack(alignment: .leading, spacing: 4) {
                    dayHead(day)
                    if !bareHeads { DayRibbon(things: timed(day), now: day == today ? now : nil, past: day < today, height: narrow ? 7 : 8) }
                }
                .padding(.horizontal, side)
                .padding(.top, 7).padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .overlay(alignment: .top) { if day == today && days.count > 1 { Rectangle().fill(Theme.accent).frame(height: 3) } }
            }
        }
    }

    /// The iPhone's 3 days: name and number only, since the week strip over them says how full each is.
    private var bareHeads: Bool { phone && !narrow }

    /// The day's name, and how full it is at the end of the same line where there is room, else under it. One day alone is named in the
    /// page's head already.
    @ViewBuilder
    private func dayHead(_ day: String) -> some View {
        if days.count == 1 {
            load(day)
        } else if bareHeads {
            dayName(day)
        } else if oneLine {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                dayName(day)
                load(day)
            }
        } else {
            dayName(day)
            load(day)
        }
    }

    /// a press opens the day, a hold has its page
    private func dayName(_ day: String) -> some View {
        Button { openDay(day) } label: { dayLabel(day) }.buttonStyle(.plain)
            .contextMenu { Button { PagePushes.ask(.dayPage(day)) } label: { Label("The page of this day", systemImage: "square.and.pencil") } }
    }

    /// The things of the band by their day, and each day's lines: an event keeps one line across its days.
    private var lines: [String: [CalThing?]] {
        var by: [String: [String: CalThing]] = [:]
        var spans: [OpenDay.Span] = []
        for day in days {
            for th in allDay(day) {
                if case .event(let e) = th.kind {
                    by[day, default: [:]]["e|" + e.id] = th
                    let on = e.days
                    spans.append(OpenDay.Span(id: "e|" + e.id, from: on.first ?? day, to: on.last ?? day))
                } else {
                    by[day, default: [:]][th.id] = th
                }
            }
        }
        // (one day alone on the iPhone: what is due before what is on)
        if phone, days.count == 1 { return [days[0]: allDay(days[0]).filter { $0.task != nil } + allDay(days[0]).filter { $0.task == nil }] }
        let band = OpenDay.band(days, events: spans) { day in allDay(day).filter { $0.task != nil }.map(\.id) }
        return band.mapValues { $0 }.reduce(into: [:]) { out, day in
            out[day.key] = day.value.map { id in id.flatMap { by[day.key]?[$0] } }
        }
    }

    @ViewBuilder
    private var allDayBand: some View {
        let all = lines
        if all.values.contains(where: { !$0.isEmpty }) {
            if days.count == 1 && openBand {
                // opened, it scrolls rather than push the hours off the screen
                ScrollView(.vertical) { bandRow(all).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bandHeight = $0 } }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(240, max(60, bandHeight)))
            } else {
                bandRow(all)
            }
        }
    }

    private func bandRow(_ all: [String: [CalThing?]]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(narrow ? "" : "all day").font(.nx(.caption2)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: gutter - 6, height: pillHeight, alignment: .trailing)
                .frame(width: gutter, alignment: .leading)
            ForEach(days, id: \.self) { day in
                bandDay(day, all[day] ?? []).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(.bottom, 5)
    }

    private func bandDay(_ day: String, _ list: [CalThing?]) -> some View {
        let alone = days.count == 1
        let part = alone ? OpenDay.shown(list.map { $0?.id }) : OpenDay.firstLines(list.map { $0?.id })
        let rows: [CalThing?] = alone && openBand ? list : Array(list.prefix(part.lines))
        // "+1" ends the second line; a narrow day has no room beside a name and says it under the two
        let ends: Bool = !alone && part.more > 0 && !short
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, th in
                bandLine(day, th, more: ends && i == rows.count - 1 ? part.more : 0)
            }
            if part.more > 0 && !ends {
                if alone { foldBand(part.more) } else { moreAllDay(day, part.more).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }

    /// One line of a day's band, with how many more wait at its end. An event that goes on to the next day keeps its bar whole under it.
    @ViewBuilder
    private func bandLine(_ day: String, _ th: CalThing?, more: Int) -> some View {
        if more > 0, let th, !goesOn(th, day) {
            HStack(spacing: 0) {
                bandThing(day, th)
                moreAllDay(day, more)
            }
        } else {
            bandThing(day, th).overlay(alignment: .trailing) { if more > 0 { moreAllDay(day, more) } }
        }
    }

    @ViewBuilder
    private func bandThing(_ day: String, _ th: CalThing?, tail: CGFloat = 0) -> some View {
        if let th {
            Button { tap(th) } label: { pill(th, on: day, tail: tail) }.buttonStyle(.plain)
                .calendarMenu(th, show: show)
                .accessibilityIdentifier(th.task == nil ? "cal-allday" : "cal-allday-task")
        } else {
            Color.clear.frame(height: pillHeight)
        }
    }

    private func goesOn(_ th: CalThing, _ day: String) -> Bool {
        guard case .event(let e) = th.kind else { return false }
        return day != days.last && (e.days.last ?? day) > day
    }

    /// "+1": the day by itself, where all of it shows.
    private func moreAllDay(_ day: String, _ n: Int) -> some View {
        Button { openDay(day) } label: {
            Text("+\(n)").font(.nx(size: narrow ? 11 : 12, .medium)).foregroundStyle(Kit.muted)
                .padding(.horizontal, narrow ? 4 : 6)
                .frame(minWidth: 28, minHeight: narrow ? 20 : pillHeight)
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(n) more all day")
        .accessibilityHint("Opens the day")
        .accessibilityIdentifier("cal-allday-more")
    }

    /// One day alone unfolds the rest where it stands.
    private func foldBand(_ n: Int) -> some View {
        Button { withAnimation(.snappy) { openBand.toggle() } } label: {
            Text(openBand ? "Show less" : "\(n) more")
                .font(.nx(.caption2, .medium)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: max(28, space.tap - 8), alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(openBand ? "Show less" : "\(n) more all day")
        .accessibilityIdentifier(openBand ? "cal-allday-less" : "cal-allday-more")
    }

    // MARK: the iPhone's bars

    /// What has no time, over the hours: the all-day things, then what he works on, a bar each. Two rows show, the second with "+3" at its
    /// end; the chevron in the hours' column (and the +3) opens the rest and stays as he left it. Nothing there: no row.
    @ViewBuilder
    private var phoneBars: some View {
        let all = lines
        let laned: [Stretches.Laned] = stretches.map { Stretches.lanes($0.rows(PlannerShow()), from: days.first ?? today, to: days.last ?? today) } ?? []
        let cut = BarCut(lines: all.values.map(\.count).max() ?? 0, lanes: Stretches.depth(laned), open: barsOpen)
        let more: Int = waiting(all, under: cut.lines) + laned.filter { $0.lane >= cut.lanes }.count
        if cut.rows > 0 {
            HStack(alignment: .top, spacing: 0) {
                barsFold(cut.folds, more)
                if cut.rows > 7 {
                    UpTo(most: 7.5 * (pillHeight + 3)) { barRows(all, cut, more) }
                } else {
                    barRows(all, cut, more)
                }
            }
            .padding(.top, days.count == 1 ? 3 : 0).padding(.bottom, 3)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    /// How many all-day things are on none of the first `n` lines.
    private func waiting(_ all: [String: [CalThing?]], under n: Int) -> Int {
        func key(_ th: CalThing) -> String {
            if case .event(let e) = th.kind { return "e|" + e.id }
            return th.id
        }
        var seen = Set<String>(), rest = Set<String>()
        for list in all.values {
            for th in list.prefix(n).compactMap({ $0 }) { seen.insert(key(th)) }
            for th in list.dropFirst(n).compactMap({ $0 }) { rest.insert(key(th)) }
        }
        return rest.subtracting(seen).count
    }

    private func barRows(_ all: [String: [CalThing?]], _ cut: BarCut, _ more: Int) -> some View {
        // (a seventh of the screen has no room for "+3" beside a name: it stands under the chevron)
        let tail: CGFloat = more > 0 && !narrow ? 30 : 0
        return VStack(spacing: 0) {
            if cut.lines > 0 {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        let list: [CalThing?] = all[day] ?? []
                        VStack(spacing: 3) {
                            ForEach(0..<cut.lines, id: \.self) { i in
                                bandThing(day, i < list.count ? list[i] : nil, tail: cut.lanes == 0 && i == cut.lines - 1 && day == days.last ? tail : 0)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 3)
            }
            if cut.lanes > 0, let stretches {
                StretchStrip(board: stretches, days: days, today: today, look: narrow ? .slim : days.count == 1 ? .day : .days, ruled: false,
                             most: cut.lanes, tail: tail)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if tail > 0 {
                Button { withAnimation(.snappy(duration: 0.25)) { barsOpen = true } } label: {
                    Text("+\(more)").font(.nx(size: 13, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                        .frame(minWidth: 30, minHeight: pillHeight, alignment: .trailing)
                        .padding(.trailing, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 3)
                .accessibilityLabel("\(more) more all day")
                .accessibilityHint("Shows all of them")
                .accessibilityIdentifier("cal-allday-more")
            }
        }
    }

    @ViewBuilder
    private func barsFold(_ folds: Bool, _ more: Int) -> some View {
        if folds {
            Button { withAnimation(.snappy(duration: 0.25)) { barsOpen.toggle() } } label: {
                VStack(spacing: 3) {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                        .rotationEffect(.degrees(barsOpen ? 180 : 0))
                        .frame(height: pillHeight)
                    if narrow && more > 0 {
                        Text("+\(more)").font(.nx(size: 11, .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(height: pillHeight)
                    }
                }
                .foregroundStyle(Kit.muted)
                .frame(width: own, height: 2 * pillHeight + 3, alignment: .top)
                .frame(width: gutter, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("All day and working on")
            .accessibilityValue(barsOpen ? "Open" : "Closed")
            .accessibilityIdentifier("cal-bars")
        } else {
            Color.clear.frame(width: gutter, height: 1)
        }
    }

    /// What he is working on, a bar across its days, with + in the hours' column.
    private func strip(_ board: StretchBoard) -> some View {
        HStack(alignment: .top, spacing: 0) {
            StretchAdd(board: board, today: days.contains(today) ? today : days.first ?? today)
                .frame(width: own)
                .frame(width: gutter, alignment: .trailing)
            StretchStrip(board: board, days: days, today: today, look: narrow ? .slim : .strip, ruled: false)
        }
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

    /// How full the day is. A day gone by says nothing, and keeps the room so the ribbon under it stands in line with the others.
    @ViewBuilder
    private func load(_ day: String) -> some View {
        if let d = loads[day] {
            if days.count == 1 {
                if !d.past { DayLoad(day: d, size: 13, bar: false).frame(maxWidth: sizeClass == .compact ? .infinity : 260, alignment: .leading).accessibilityIdentifier("cal-day-load") }
            } else {
                DayLoad(day: d, words: short || oneLine ? .short : .full, size: narrow ? 10 : oneLine ? 12.5 : 11.5, bar: false)
                    .fixedSize(horizontal: oneLine, vertical: false)
                    .opacity(d.past ? 0 : 1)
                    .accessibilityHidden(d.past)
                    .accessibilityIdentifier(d.past ? "cal-day-gone" : "cal-day-load")
            }
        }
    }

    /// A line of the band. On a phone's seventh a name has two short lines.
    private var pillHeight: CGFloat { narrow ? 25 : phone ? StretchLook.day.bar : max(pillLine, space.row / 2) }

    /// An event is filled, one bar over its days: its later days carry on from the day before without its words. A deadline is its
    /// flag and name.
    private func pill(_ th: CalThing, on day: String, tail: CGFloat = 0) -> some View {
        var before = false, after = false
        var until: String?
        if case .event(let e) = th.kind {
            let on = e.days
            before = day != days.first && (on.first ?? day) < day
            after = day != days.last && (on.last ?? day) > day
            if phone, days.count == 1, let last = on.last, last > day { until = "until \(Stretches.day(last))" }
        }
        let isEvent = th.task == nil
        let side: CGFloat = narrow ? 1 : 3
        let round: CGFloat = phone && !narrow ? StretchLook.day.radius : 5
        let shape = UnevenRoundedRectangle(topLeadingRadius: before ? 0 : round, bottomLeadingRadius: before ? 0 : round,
                                           bottomTrailingRadius: after ? 0 : round, topTrailingRadius: after ? 0 : round)
        let font: Font = narrow ? .system(size: 9.5, weight: .medium).width(.condensed)
            : phone ? .nx(size: StretchLook.day.font, isEvent ? .semibold : .medium) : .nx(.caption, isEvent ? .semibold : .medium)
        return HStack(spacing: 4) {
            if !narrow, !isEvent { Image(systemName: "flag").imageScale(.small).foregroundStyle(th.color) }
            Text(th.title).lineLimit(narrow ? 2 : 1).opacity(before ? 0 : 1)
            if let until { Text(until).font(.nx(size: StretchLook.day.font)).lineLimit(1).fixedSize().opacity(0.75) }
        }
        .font(font)
        .padding(.horizontal, narrow ? 2 : phone ? 10 : 7)
        .padding(.trailing, tail)
        .frame(maxWidth: .infinity, minHeight: pillHeight, maxHeight: pillHeight, alignment: .leading)
        .foregroundStyle(isEvent ? CalPaint.words(th.color) : narrow ? th.color : Kit.ink)
        .background { if isEvent { shape.fill(th.color.opacity(0.26)) } }
        .opacity(day < today && isEvent ? 0.6 : 1)
        .padding(.leading, before ? 0 : side).padding(.trailing, after ? 0 : side)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel([th.title, until].compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: the grid

    /// The second place's hours at his, quieter; read aloud as one thing, since each says only what his own beside it does.
    private func otherHours(_ span: OpenDay.Hours, _ other: SecondHours) -> some View {
        let first = span.from / 60, last = span.to / 60
        return VStack(spacing: 0) {
            ForEach(first..<last, id: \.self) { h in
                Text(h == first ? "" : other.text(h))
                    .font(.nx(.caption2)).foregroundStyle(Kit.faint).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: Self.otherWidth - 4, height: hourHeight, alignment: .topTrailing)
                    .offset(y: -7)
            }
        }
        .frame(width: Self.otherWidth, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hours in \(other.name)")
        .accessibilityValue("\(other.text(12)) at noon here")
        .accessibilityIdentifier("cal-second-hours")
    }

    private func otherName(_ other: SecondHours) -> some View {
        Text(other.name).font(.nx(.caption2, .medium)).foregroundStyle(Kit.muted)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.leading, 8)
            .frame(width: gutter, alignment: .leading)
            .accessibilityIdentifier("cal-second-name")
    }

    private func hourLabels(_ span: OpenDay.Hours) -> some View {
        let first = span.from / 60, last = span.to / 60
        let nowShown = days.contains(today) && now < span.to
        return VStack(spacing: 0) {
            ForEach(first..<last, id: \.self) { h in
                Text(h == first || (nowShown && abs(h * 60 - now) < 14) ? "" : hourText(h))
                    .font(.nx(.caption2)).foregroundStyle(Kit.muted).monospacedDigit()
                    .frame(width: own - (narrow ? 3 : 6), height: hourHeight, alignment: .topTrailing)
                    .offset(y: -7)
                    .id("h\(h)")
            }
        }
        .frame(width: own, alignment: .leading)
        .overlay(alignment: .topLeading) {
            if nowShown {
                Text(TimeWords.clock(now)).font(.nx(size: narrow ? 10 : 11, .semibold)).foregroundStyle(Theme.late).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: own - (narrow ? 5 : 7), height: 14, alignment: .trailing)
                    .offset(y: y(now, span) - 7)
                    .accessibilityIdentifier("cal-now")
            }
        }
    }

    private func y(_ minute: Int, _ span: OpenDay.Hours) -> CGFloat { CGFloat(minute - span.from) * (hourHeight / 60) }

    private func hourText(_ h: Int) -> String {
        let d = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
        return narrow ? d.formatted(.dateTime.hour(.defaultDigits(amPM: .narrow))) : d.formatted(.dateTime.hour())
    }

    private func column(_ day: String, _ span: OpenDay.Hours) -> some View {
        let things = timed(day)
        let open: [OpenDay.Open] = day < today || !lit ? [] : OpenDay.open(things.map(\.seg), after: day == today ? now : 0)
        let hh = hourHeight
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach((span.from / 60)..<(span.to / 60), id: \.self) { _ in
                    VStack(spacing: 0) {
                        PlanLine()
                        Spacer(minLength: 0)
                    }
                    .frame(height: hh)
                }
            }
            if targetDay == day { Theme.accent.opacity(0.06) }
            // (by its end: the start of today's first one moves on with the clock)
            ForEach(open, id: \.end) { o in
                OpenStretch(day: day, open: o, short: short, height: CGFloat(o.minutes) * (hh / 60) - 2, phone: phone) { newEvent(day, $0) }
                    .padding(.horizontal, narrow ? 1 : 2)
                    .offset(y: y(o.start, span) + 1)
            }
            GeometryReader { g in blocks(things, day, span, g.size.width) }
        }
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture(count: 2).onEnded { v in newEvent(day, snap(v.location.y, span)) })
        .dropDestination(for: String.self) { ids, location in
            var done = false
            for id in ids where dropTask(id, day, snap(location.y, span)) { done = true }
            targetDay = nil
            return done
        } isTargeted: { on in
            if on { targetDay = day } else if targetDay == day { targetDay = nil }
        }
    }

    /// The day's blocks, a "+n" for those with no room to be read, and the time now.
    private func blocks(_ things: [CalThing], _ day: String, _ span: OpenDay.Hours, _ wide: CGFloat) -> some View {
        let byId = Dictionary(things.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let laid = DayLayout.lay(things.map { DayLayout.Span(id: $0.id, start: $0.start, end: $0.end) },
                                 width: wide > 0 ? Double(wide) : nil, step: narrow ? 5 : 14)
        let nowHere = day == today && now < 24 * 60
        return ZStack(alignment: .topLeading) {
            // the line under the blocks, its dot over them: a block that is on now draws its own piece of the line, behind its words
            if nowHere { nowRule.offset(y: y(now, span) - 0.75).allowsHitTesting(false) }
            ForEach(laid.placed) { pl in
                if let th = byId[pl.id] {
                    placedBlock(th, pl, span, columnWidth: wide)
                }
            }
            ForEach(laid.more) { m in
                moreHere(m, m.ids.compactMap { byId[$0] })
                    .offset(x: wide - CGFloat(DayLayout.moreWidth) + 1, y: y(m.start, span) + 1)
                    .zIndex(900)
            }
            if nowHere {
                Circle().fill(Theme.late).frame(width: 8, height: 8).offset(x: -4, y: y(now, span) - 4).allowsHitTesting(false).zIndex(1000)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// What found no room beside the others: a press lists it.
    private func moreHere(_ m: DayLayout.More, _ list: [CalThing]) -> some View {
        Menu {
            ForEach(list) { th in
                Button { tap(th) } label: { Label("\(th.title), \(TimeWords.clockAp(th.start))", systemImage: th.task == nil ? "calendar" : "circle") }
            }
        } label: {
            Text("+\(list.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.ink)
                .padding(.top, 4)
                .frame(width: CGFloat(DayLayout.moreWidth) - 3, height: max(20, CGFloat(m.end - m.start) * (hourHeight / 60) - 2), alignment: .top)
                .background(Kit.selected, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle().inset(by: -8))
        }
        .accessibilityLabel("\(list.count) more at \(TimeWords.clockAp(m.start))")
        .accessibilityIdentifier("cal-more-here")
    }

    /// A block at its place: from its start to its end, in its share of the column's width, a step in for each block it lies over.
    private func placedBlock(_ th: CalThing, _ pl: DayLayout.Stacked, _ span: OpenDay.Hours, columnWidth: CGFloat) -> some View {
        let inset: CGFloat = CGFloat(pl.depth) * (narrow ? 5 : 14)
        let free: CGFloat = columnWidth - inset - (pl.beside ? CGFloat(DayLayout.moreWidth) : 0)
        let each: CGFloat = free / CGFloat(max(1, pl.columns))
        let w: CGFloat = max(0, each * CGFloat(pl.span) - 2)
        let perMinute: CGFloat = hourHeight / 60
        let height: CGFloat = max(18, CGFloat(pl.end - pl.start) * perMinute - 1)
        let bare: CGFloat = min(height, CGFloat(pl.bare) * perMinute)
        let x: CGFloat = inset + CGFloat(pl.column) * each + 1
        let top: CGFloat = y(pl.start, span)
        let over: Bool = pl.level > 0
        return block(th, tall: pl.end - pl.start >= 45, slim: narrow || w < 72, width: w, room: bare)
            .frame(width: w, height: height)
            // an edge of the page's own tone keeps it apart from what it lies over
            .background { if over { RoundedRectangle(cornerRadius: 6.5).fill(Kit.page).padding(-1.5) } }
            .offset(x: x, y: top)
            .zIndex(Double(pl.level))
    }

    /// A place on the grid to a time, to the quarter hour.
    private func snap(_ y: CGFloat, _ span: OpenDay.Hours) -> Int {
        let m = span.from + Int((y / hourHeight * 60).rounded(.down))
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
                    Text(th.shortWhen).font(.nx(.caption2)).opacity(0.75).lineLimit(1)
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
        let past = isPast(th)
        let slide: CGFloat = CGFloat(th.end - th.start) * (hourHeight / 60) - 40
        let line: CGFloat = slim ? 13 : 15.5
        let lines: Int = tall ? min(slim ? 4 : 3, max(1, Int((room - 6) / line))) : 1
        let base = words(th, tall: tall, slim: slim, lines: lines, width: width)
        .padding(.leading, slim ? 5 : 8)
        .padding(.trailing, slim ? 1 : 3)
        .padding(.vertical, 3)
        // the block's own fill again behind its words: the line of the time now stops at them instead of striking them out
        .background { fill(th).padding(isTask ? 2 : 0) }
        .foregroundStyle(past ? Kit.muted : isTask ? Kit.ink : CalPaint.words(th.color))
        .frame(maxHeight: max(18, room), alignment: .topLeading)
        // something long that began above the screen keeps its name in sight: without this it was a grey band with no words
        .visualEffect { words, g in words.offset(y: max(0, min(-g.frame(in: .scrollView(axis: .vertical)).minY, slide))) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) { back(th) }
        .overlay {
            // what he plans to do is an outline of dashes, where he must be a fill with an edge
            if isTask {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(th.color.opacity(past ? 0.35 : 0.75), style: StrokeStyle(lineWidth: past ? 1 : 1.5, dash: [4, 3]))
            }
        }
        .overlay(alignment: .leading) {
            if !isTask { th.color.opacity(past ? 0.45 : 1).frame(width: 3).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { tap(th) }
        // before the task's drag, as Today's day has them: a hold opens the menu, and a hold that then moves is still the drag
        .calendarMenu(th, show: show)
        if let t = th.task, case .task = th.kind {
            base.draggable(t.id) {
                Text(t.text).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        } else {
            base
        }
    }

    /// Over already: a day gone by, or earlier today.
    private func isPast(_ th: CalThing) -> Bool {
        guard let day = th.day else { return false }
        return day < today || (day == today && th.end <= now)
    }

    /// A block's fill over the page (its colour under it keeps the hour lines from running through the words): where he must be is
    /// filled in its calendar's colour, what he plans to do is the page itself inside an outline.
    private func fill(_ th: CalThing) -> some View {
        th.color.opacity(th.task != nil ? 0 : isPast(th) ? 0.12 : 0.26).background(Kit.page)
    }

    /// The block behind its words: the fill, and the line of the time now when the block is on.
    private func back(_ th: CalThing) -> some View {
        ZStack(alignment: .topLeading) {
            fill(th)
            if th.day == today && now >= th.start && now < th.end {
                nowRule.offset(y: CGFloat(now - th.start) * (hourHeight / 60) - 0.75)
            }
        }
    }

    private var nowRule: some View { Rectangle().fill(Theme.late).frame(height: 1.5) }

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

/// Month: six weeks from the Monday before the 1st, edge to edge with hairlines between the days. Each day has its ribbon and what fits (dots on a phone); tap a day to open it.
struct MonthGridView: View {
    let days: [String]
    let month: String
    let today: String
    let compact: Bool
    let now: Int
    /// How full each day is, by day (empty: not said).
    let loads: [String: WeekPlan.Day]
    let things: (String) -> [CalThing]
    let openDay: (String) -> Void
    /// An event's sheet, asked for from its hold menu.
    let show: (EventSheet) -> Void
    /// What he is working on over the days (Stretches.swift); nil: not shown.
    var stretches: StretchBoard?

    private let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { w in
                    Text(compact ? String(w.prefix(1)) : w)
                        .font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                        .padding(.leading, compact ? 0 : 9)
                        .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                }
            }
            .padding(.vertical, 6)
            PlanLine()
            GeometryReader { g in
                let heights = weekHeights(g.size.height)
                let colW = g.size.width / 7
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { r in
                        let rowH: CGFloat = heights[r]
                        let fit = bars(week(r), rowH)
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { c in
                                let i = r * 7 + c
                                if i < days.count {
                                    cell(days[i], height: rowH, week: week(r), lanes: fit?.lanes).frame(width: colW, height: rowH, alignment: .top)
                                }
                            }
                        }
                        .modifier(StretchWeek(board: stretches, week: week(r), today: today, look: look, most: fit?.lanes, more: fit?.more ?? 0, tapDay: openDay))
                    }
                }
            }
        }
    }

    private var look: StretchLook { compact ? .thin : .month }

    /// What an iPhone's day has besides the bars: its number and ribbon over them, its dots under them.
    private static let bare: CGFloat = 46

    /// The iPhone's weeks have a set height: only the bars that fit are drawn, the rest is a number. nil: all of them (the iPad).
    private func bars(_ week: [String], _ height: CGFloat) -> (lanes: Int, more: Int)? {
        guard compact, Device.isPhone, let stretches else { return nil }
        let all = Stretches.lanes(stretches.rows(PlannerShow()), from: week.first ?? "", to: week.last ?? "")
        return Stretches.fitting(all, room: Double(height - Self.bare), bar: Double(look.bar), gap: Double(look.gap))
    }

    /// Six even weeks; on the iPhone the ones with few bars give some of theirs to the ones with many.
    private func weekHeights(_ total: CGFloat) -> [CGFloat] {
        guard compact, Device.isPhone, let stretches else { return Array(repeating: total / 6, count: 6) }
        let needs: [Double] = (0..<6).map { Double(Self.bare + look.room(StretchRoom.depth(stretches, week($0)))) }
        return Stretches.weekHeights(needs: needs, total: Double(total), least: Double(Self.bare + look.room(1))).map { CGFloat($0) }
    }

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

    private func cell(_ day: String, height: CGFloat, week: [String], lanes: Int?) -> some View {
        let list = things(day)
        let inMonth = day.prefix(7) == month.prefix(7)
        let isToday = day == today
        // the lines that fit under the number; when there is more, the last of them says how many (a day that ran over stood
        // higher than the days beside it)
        let free: CGFloat = height - 38 - barRoom(week)
        let fits = max(0, Int(free / 16.6))
        let room = list.count > fits ? max(0, fits - 1) : fits
        // the planned time stands on the days to come that have some, amber when it is more than fits
        let full: WeekPlan.Day? = loads[day].flatMap { !$0.past && $0.load > 0 ? $0 : nil }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(String(Int(day.suffix(2)) ?? 0))
                    .font(.nx(.footnote, isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? Theme.accent : inMonth ? Kit.ink : Kit.muted)
                    .frame(minWidth: 16, minHeight: 22, alignment: .leading)
                    .padding(.leading, 2)
                Spacer(minLength: 0)
                if let full, !compact {
                    Text(full.loadWords).font(.nx(size: 11, full.over ? .medium : .regular)).foregroundStyle(full.over ? Theme.soon : Kit.faint)
                        .lineLimit(1).padding(.trailing, 3)
                        .accessibilityLabel(full.spoken)
                        .accessibilityIdentifier("cal-month-load")
                }
            }
            ribbon(day, list, full)
            if let stretches { StretchRoom(board: stretches, week: week, look: look, most: lanes) }
            if compact {
                HStack(spacing: 2) {
                    ForEach(list.prefix(4)) { th in mark(th, 5) }
                }
                .padding(.leading, 4)
            } else {
                ForEach(list.prefix(room)) { th in line(th).contentShape(Rectangle()).calendarMenu(th, show: show) }
                if list.count > room && fits > 0 {
                    Text("\(list.count - room) more").font(.nx(.caption2)).foregroundStyle(Kit.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3).padding(.horizontal, compact ? 3 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(!inMonth ? 0.5 : day < today ? 0.65 : 1)
        .background { if isToday { Theme.accent.opacity(0.045) } else if !inMonth { Kit.rests.opacity(0.55) } }
        .background { if isToday { Rectangle().fill(Theme.accent).frame(height: 3).frame(maxHeight: .infinity, alignment: .top) } }
        .background { if let stretches { StretchMark(board: stretches, day: day) } }
        .overlay(alignment: .bottom) { PlanLine() }
        .overlay(alignment: .trailing) { PlanLine(upright: true) }
        .contentShape(Rectangle())
        .onTapGesture { openDay(day) }
    }

    /// The day in one line under its number. A phone's day has no room for the planned time, so the ribbon says it aloud; a day with
    /// nothing at a time keeps the room.
    @ViewBuilder
    private func ribbon(_ day: String, _ list: [CalThing], _ full: WeekPlan.Day?) -> some View {
        let at = list.filter { !$0.allDay }
        let bar = DayRibbon(things: at, now: day == today ? now : nil, past: day < today, height: 5).padding(.horizontal, compact ? 2 : 3)
        if compact, let full {
            bar.accessibilityElement(children: .ignore)
                .accessibilityLabel(full.spoken)
                .accessibilityIdentifier("cal-month-load")
        } else if at.isEmpty {
            Color.clear.frame(height: 5)
        } else {
            bar
        }
    }

    /// An event is a filled square, a task a ring and a deadline a flag.
    @ViewBuilder
    private func mark(_ th: CalThing, _ size: CGFloat) -> some View {
        switch th.kind {
        case .event: RoundedRectangle(cornerRadius: size * 0.3).fill(th.color).frame(width: size, height: size)
        case .task: Circle().strokeBorder(th.color, lineWidth: 1.5).frame(width: size + 1, height: size + 1)
        case .deadline: Image(systemName: "flag.fill").font(.system(size: size + 1)).foregroundStyle(th.color)
        }
    }

    @ViewBuilder
    private func line(_ th: CalThing) -> some View {
        if th.allDay && th.task == nil {
            Text(th.title).font(.nx(.caption2, .semibold)).foregroundStyle(CalPaint.words(th.color)).lineLimit(1)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(th.color.opacity(0.26), in: RoundedRectangle(cornerRadius: 4))
        } else {
            HStack(spacing: 4) {
                mark(th, 7)
                Text(th.title).font(.nx(.caption2)).foregroundStyle(th.task == nil ? Kit.ink : Kit.muted).lineLimit(1)
                if !th.allDay, th.task == nil {
                    Spacer(minLength: 2)
                    Text(TimeWords.clockAp(th.start)).font(.nx(size: 10.5)).foregroundStyle(Kit.faint).lineLimit(1).fixedSize()
                }
            }
        }
    }
}
