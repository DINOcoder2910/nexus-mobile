import SwiftUI
import NexusCore

// The day (Dec 28 2026, the laptop's TodayDay.tsx): the hours at the side of Today, over it as a sheet where there is no room, and a card
// on Second screen. The scale is NexusCore DayScale's.

/// Today's side column: the day with its hours fitted to the column, so 8am to 10pm (and whatever stands outside them) reads without
/// scrolling; the night to 4 am is below. As a sheet it brings what has no time yet too, to drag onto the hours: the list is under it.
struct TodayDayColumn: View {
    @Environment(\.space) private var space
    let v: TodayPlan.Day
    @Binding var eventSheet: EventSheet?
    @Binding var showEvents: Bool
    var sheet = false
    @Environment(CalendarStore.self) private var cal
    /// as a sheet it opens an event over itself: the page's own can't come up under it
    @State private var opened: EventSheet?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat?
    @State private var head: CGFloat = 60

    /// a task opens where he chose; the sheet goes first, or nothing could come up over it
    private func open(_ t: NexusTask) {
        guard sheet else { store.open(t); return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.open(t) }
    }

    var body: some View {
        ScrollView {
            DayCard(v: v, eventSheet: sheet ? $opened : $eventSheet, column: .init(events: $showEvents, room: height.map { $0 - head - space.colPad - 8 }, loose: sheet, head: $head, open: open))
                .padding(.leading, space.colPad).padding(.trailing, space.colPad - 4)
                .padding(.top, space.colPad - 6)
                .padding(.bottom, 90)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .eventSheet($opened, store: cal)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-side")
    }
}

/// The day's hours: events, timed tasks in their subject's wash, the free stretches, Claude's suggested times (Accept), and the line for
/// now. Drop a task on an hour to give it that time.
struct DayCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.space) private var space
    let v: TodayPlan.Day
    @Binding var eventSheet: EventSheet?
    /// in Today's side column, on the page's tone, rather than a card on a surface
    var column: Column? = nil
    @State private var eventsHere = true
    @State private var dropAt: Int?
    @State private var dragging: String?

    struct Column {
        let events: Binding<Bool>
        /// the height its hours have
        let room: CGFloat?
        /// what has no time yet stands over the hours
        let loose: Bool
        /// how tall all that is over the hours
        let head: Binding<CGFloat>
        let open: (NexusTask) -> Void
    }

    /// The hours of Tomorrow's strip: 8 am to the end of the app's day as hours past midnight (Days.dayStartHour, 4 am: 28).
    static let h0 = 8
    static var h1: Int { 24 + Days.dayStartHour }
    private static let labels: CGFloat = 46
    /// under this a block says its name on one line; two lines need more
    private static let oneLine: CGFloat = 40

    private struct Block { var id: String; var start: Int; var end: Int; var kind: Kind }
    private enum Kind { case event(CalEvent), task(NexusTask), suggestion(TodayPlan.Suggestion) }

    private func open(_ t: NexusTask) { if let column { column.open(t) } else { store.open(t) } }
    private var events: Binding<Bool> { column?.events ?? $eventsHere }

    var body: some View {
        let allEvents = TodayEvents.spans(cal, v.today, past: Days.dayStartHour * 60)
        let shown = events.wrappedValue ? allEvents : []
        let timed: [Block] = (v.list + v.done).compactMap { t in
            guard let s = TodayPlan.clock(v.time(t)) else { return nil }
            let m = TodayPlan.minutes(t)
            return Block(id: "t" + t.id, start: s, end: s + (m > 0 ? m : TodayPlan.defaultBlock), kind: .task(t))
        }
        let blocks: [Block] = shown.enumerated().map { Block(id: "e\($0.offset)", start: $0.element.start, end: $0.element.end, kind: .event($0.element.event)) }
            + timed + v.suggestions.map { Block(id: "s" + $0.id, start: $0.span.start, end: $0.span.end, kind: .suggestion($0)) }
        // free time still to come: a stretch he is in starts now, one that is over says nothing (the laptop's)
        let free = v.gaps.map { TodayPlan.Span(max($0.start, (v.now + 14) / 15 * 15), $0.end) }.filter { g in
            g.minutes >= 30 && !blocks.contains { b in
                if case .task(let t) = b.kind, t.done { return false }
                return g.start < b.end && b.start < g.end
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                head(events: allEvents.count, timed: timed.count)
                allDay
                if column?.loose == true { loose }
            }
            .padding(.leading, column == nil ? 8 : 0)
            .padding(.bottom, 6)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                if let head = column?.head, head.wrappedValue != h { head.wrappedValue = h }
            }
            hours(blocks, free)
        }
        .padding(.vertical, column == nil ? 12 : 0).padding(.leading, column == nil ? 6 : 0).padding(.trailing, column == nil ? 10 : 0)
        .kitSurface(column == nil ? Kit.rests : .clear, radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("day-card")
    }

    // MARK: over the hours

    private func head(events n: Int, timed: Int) -> some View {
        HStack(spacing: 8) {
            Text("The day").font(.nx(size: 17, .semibold, display: true)).foregroundStyle(Kit.ink).fixedSize()
                .accessibilityAddTraits(.isHeader)
            Text(v.freeLeft > 0 ? "\(TimeWords.dur(v.freeLeft)) free" : "no free time left").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                .accessibilityHint("\(n) event\(n == 1 ? "" : "s"), \(timed) timed task\(timed == 1 ? "" : "s")")
                .accessibilityIdentifier("day-free-sum")
            Spacer(minLength: 0)
            if !v.suggestions.isEmpty {
                let k = v.suggestions.count
                Button { withAnimation(Kit.spring) { for s in v.suggestions { store.take(s, v) } } } label: {
                    Label(k == 1 ? "Accept" : k == 2 ? "Accept both" : "Accept all \(k)", systemImage: "sparkles")
                }
                .buttonStyle(KitButtonStyle(kind: .claude, small: true))
                .accessibilityIdentifier("use-times")
            }
            if n > 0 {
                let on = events.wrappedValue
                Button { withAnimation(Kit.snap) { events.wrappedValue.toggle() } } label: {
                    Image(systemName: "calendar").font(.system(size: 14)).foregroundStyle(on ? Kit.ink : Kit.faint)
                        .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Events")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("day-events")
            }
        }
        .frame(minHeight: max(36, space.tap))
    }

    @ViewBuilder
    private var allDay: some View {
        let all = TodayEvents.allDay(cal, v.today)
        if !all.isEmpty {
            FlowRow {
                ForEach(all) { e in
                    Button { eventSheet = e.sheet } label: {
                        Text(e.title).font(.nx(.caption, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(e.color.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { EventMenu(event: e) { eventSheet = $0 } }
                }
            }
        }
    }

    /// what has no time yet; one with a time dropped here loses it
    @ViewBuilder
    private var loose: some View {
        let rows = v.list.filter { v.time($0) == nil && store.canEdit($0) }
        VStack(alignment: .leading, spacing: 6) {
            Text(rows.isEmpty ? "Everything has a time. Drop one here to take it off." : "No time yet: hold one and drag it onto the hours").font(.nx(.footnote)).foregroundStyle(Kit.faint)
            FlowRow(spacing: 8) {
                ForEach(rows) { t in
                    Button { open(t) } label: {
                        HStack(spacing: 7) { SubjectDot(color: store.color(t)); Text(t.text).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1) }
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                            .frame(minHeight: space.tap)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { TaskMenu(task: t, day: v.today) }
                    .draggable(t.id) { ghost(t, store.color(t)) }
                    .accessibilityIdentifier("day-loose")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            guard let t = store.task(ids.first), store.canEdit(t), t.time(on: v.today) != nil else { return false }
            dragging = nil
            withAnimation(Kit.spring) { store.setTime(t, on: v.today, nil) }
            return true
        }
    }

    // MARK: the hours

    private func hours(_ blocks: [Block], _ free: [TodayPlan.Span]) -> some View {
        let placed = Dictionary(uniqueKeysWithValues: DayLayout.place(blocks.map { DayLayout.Span(id: $0.id, start: $0.start, end: $0.end) }).map { ($0.id, $0) })
        // after midnight the app's day is still yesterday's (until 4 am): the line sits below 12am
        let now = v.now < Days.dayStartHour * 60 && v.today != Days.iso(Date()) ? v.now + 24 * 60 : v.now
        let scale = DayScale(blocks.map { TodayPlan.Span($0.start, $0.end) }, now: now, night: Self.h1, height: column?.room.map(Double.init))
        let last = scale.last * 60
        let y = { (m: Int) in CGFloat(scale.y(m)) }
        let tall = { (a: Int, b: Int) in CGFloat(scale.tall(b - a)) }
        return GeometryReader { g in
            let left = Self.labels + 6, width = g.size.width - left - 2
            ZStack(alignment: .topLeading) {
                ForEach(scale.first...scale.last, id: \.self) { h in
                    Text(TimeWords.clockAp(h * 60)).font(.nx(size: 12)).foregroundStyle(Kit.faint)
                        .offset(x: column == nil ? 6 : 0, y: y(h * 60) - 8)
                    Rectangle().fill(Kit.line).frame(width: g.size.width - Self.labels, height: 1)
                        .offset(x: Self.labels, y: y(h * 60))
                }
                ForEach(free, id: \.start) { s in
                    Text(TimeWords.about(s.minutes) + " free").font(.nx(size: 12.5)).foregroundStyle(Kit.faint)
                        .padding(.leading, 11)
                        .frame(width: width, height: tall(s.start, s.end), alignment: .leading)
                        .offset(x: left, y: y(s.start) + 1)
                        .accessibilityIdentifier("day-free")
                }
                ForEach(blocks, id: \.id) { b in
                    let p = placed[b.id]
                    let cols = CGFloat(max(p?.columns ?? 1, 1)), col = CGFloat(p?.column ?? 0)
                    let w = (width - (cols - 1) * 4) / cols, h = tall(b.start, min(b.end, last))
                    block(b, h).frame(width: w, height: h, alignment: .topLeading)
                        .offset(x: left + col * (w + 4), y: y(b.start) + 1)
                }
                if let m = dropAt { landing(m).frame(width: width, height: tall(m, m + length(dragging))).offset(x: left, y: y(m) + 1).allowsHitTesting(false) }
                if now >= scale.first * 60 && now <= last {
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Theme.accent).frame(height: 2)
                        Circle().fill(Theme.accent).frame(width: 8, height: 8).offset(x: -4)
                    }
                    .frame(width: g.size.width - 44, height: 8)
                    .offset(x: 44, y: y(now) - 4)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: g.size.width, height: CGFloat(scale.height), alignment: .topLeading)
            .contentShape(Rectangle())
            .onDrop(of: [.plainText, .utf8PlainText, .text], delegate: HourDrop(at: $dropAt, dragging: $dragging, scale: scale) { id, m in place(id, at: m) })
        }
        .frame(height: CGFloat(scale.height))
        .animation(Kit.snap, value: dropAt)
    }

    private func length(_ id: String?) -> Int { max(store.task(id).map(TodayPlan.minutes) ?? 0, TodayPlan.defaultBlock) }

    /// where the dragged one would land
    private func landing(_ m: Int) -> some View {
        HStack(spacing: 7) {
            if let t = store.task(dragging) { SubjectDot(color: store.color(t)); Text(t.text).lineLimit(1) } else { Text("Drop here").lineLimit(1) }
            Spacer(minLength: 4)
            Text(TimeWords.clockAp(m)).font(.nx(size: 12, .semibold)).foregroundStyle(Theme.accent)
        }
        .font(.nx(size: 13, .medium)).foregroundStyle(Kit.ink).padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    @ViewBuilder
    private func block(_ b: Block, _ h: CGFloat) -> some View {
        let two = h >= Self.oneLine
        switch b.kind {
        case .event(let e):
            words(e.title, two ? e.location ?? "\(TimeWords.clockAp(b.start)) – \(TimeWords.clockAp(b.end))" : nil, h)
                .background(column == nil ? Kit.page : Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(b.end <= v.now ? 0.5 : 1)
                .contentShape(Rectangle())
                .onTapGesture { eventSheet = e.sheet }
                .contextMenu { EventMenu(event: e) { eventSheet = $0 } }
                .accessibilityIdentifier("day-event")
        case .task(let t):
            let color = store.color(t), m = TodayPlan.minutes(t)
            words(t.text, two ? TimeWords.clockAp(b.start) + (m > 0 ? ", " + TimeWords.dur(m) : "") : nil, h, struck: t.done)
                .background(color.opacity(0.16))
                .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(t.done ? 0.5 : dragging == t.id ? 0.35 : 1)
                .contentShape(Rectangle())
                .onTapGesture { open(t) }
                .contextMenu { TaskMenu(task: t, day: v.today) }
                .draggable(t.id) { ghost(t, color).onAppear { dragging = t.id } }
                .accessibilityIdentifier("day-task")
        case .suggestion(let s):
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                Text(s.title).font(.nx(size: 13, .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Button { withAnimation(Kit.spring) { store.take(s, v) } } label: {
                    Text("Accept").font(.nx(size: 12.5, .semibold)).padding(.horizontal, 9).frame(maxHeight: .infinity)
                        .background(Theme.claude.opacity(0.14))
                        // a short stretch is lower than a finger: the press counts a little over and under it
                        .contentShape(Rectangle().inset(by: min(0, (h - space.tap) / 2)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day-accept")
            }
            .foregroundStyle(Theme.claude)
            .padding(.leading, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.claude.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.claude.opacity(0.7)))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("day-sugg")
        }
    }

    private func words(_ title: String, _ sub: String?, _ h: CGFloat, struck: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.nx(size: 13, .medium)).foregroundStyle(Kit.ink).lineLimit(1).strikethrough(struck, color: Kit.muted)
            if let sub { Text(sub).font(.nx(size: 12)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
        .padding(.leading, 11).padding(.trailing, 8).padding(.vertical, h < 24 ? 0 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: h < Self.oneLine ? .leading : .topLeading)
    }

    private func ghost(_ t: NexusTask, _ color: Color) -> some View {
        HStack(spacing: 7) { SubjectDot(color: color); Text(t.text).font(.nx(.subheadline, .medium)) }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 10))
    }

    /// A task dropped on an hour: planned today at that time (moved from the day it slipped from, or tomorrow).
    private func place(_ id: String, at m: Int) {
        dragging = nil
        guard let t = store.task(id), store.canEdit(t) else { return }
        withAnimation(Kit.spring) { store.planToday(t, at: TimeWords.hm(m)) }
    }
}

extension NexusStore {
    /// A time Claude suggests is the task's now (Accept, on the day and in the list).
    func take(_ s: TodayPlan.Suggestion, _ v: TodayPlan.Day) {
        guard let t = task(s.id), canEdit(t) else { return }
        setTime(t, on: v.today, TimeWords.hm(s.span.start))
    }

    /// Spread them out: each slipped task on its roomiest day before its deadline, with one Undo.
    @MainActor func spreadSlipped(_ slips: [TodayPlan.Slip], calendar: CalendarStore) {
        let rows = slips.filter { canEdit($0.task) && !$0.task.done && $0.task.every == nil }
        let span = WeekPlan.evenHorizon + 1
        let evs = PlanNumbers.events(calendar, from: today, through: Days.add(today, span - 1))
        let w = PlanNumbers.week(self, start: today, days: span, events: evs)
        let was = Dictionary(rows.map { ($0.task.id, $0.late ? nil : $0.was) }, uniquingKeysWith: { a, _ in a })
        let plans = WeekPlan.spread(rows.map(\.task), days: w.days, off: snapshot.daysOff, today: today).map { m in
            (task: m.task, plan: m.task.plan.filter { $0.day != m.to && $0.day != (was[m.task.id] ?? nil) } + [PlanEntry(day: m.to, time: nil)])
        }
        setPlans(plans, message: "Spread \(plans.count) slipped tasks over the days with room")
    }
}

/// The day's drop: where the finger is, as a quarter hour, and the dropped task's id.
private struct HourDrop: DropDelegate {
    @Binding var at: Int?
    @Binding var dragging: String?
    let scale: DayScale
    var drop: (String, Int) -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        at = scale.minute(at: info.location.y)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { at = nil }
    func performDrop(info: DropInfo) -> Bool {
        let m = scale.minute(at: info.location.y)
        at = nil
        guard let p = info.itemProviders(for: [.plainText, .utf8PlainText, .text]).first else { dragging = nil; return false }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String else { return }
            DispatchQueue.main.async { drop(s, m) }
        }
        return true
    }
}
