import SwiftUI
import NexusCore

// Under the timer (redrawn Dec 28 2026, the laptop's desktop/src/time/Overview.tsx): the day as a band, then the week by class and by
// day, the school year so far, today's tasks against their estimates and what took most time, in columns with a hairline between. A
// day's bar or square puts that day in the band; a session in the band opens its times. The arithmetic is NexusCore TimeMap, TimeDial.

struct TimeOverview: View {
    @AppStorage(TimeDayGoal.key) private var ownGoal = 0
    @Environment(NexusStore.self) private var store
    @Binding var week: String?
    @Binding var day: String?
    let columns: Int
    let now: Date
    let change: (TimeLog.Entry) -> Void
    let goals: () -> Void
    private var tracker: TimeTracker { .shared }

    private enum Part: String { case classes, week, year, plan, most }

    var body: some View {
        let today: String = store.today
        let monday: String = week ?? Days.weekStart(today)
        let days: [String] = (0..<7).map { Days.add(monday, $0) }
        let shown: String = TimeView.shown(day, week: week, today: today)
        let all: [TimeLog.Entry] = tracker.entries
        // (the log is years long and every sum reads its times: the week's parts get only this week's and the one before)
        let near: [TimeLog.Entry] = two(all, from: Days.add(monday, -7), to: days[6])
        VStack(spacing: 0) {
            TimeBand(day: shown, today: today, all: all, now: now, goal: dayGoal, streak: streak(all, today), change: change, goals: goals) { pick(today) }
            ForEach(rows(near, days), id: \.first) { row in
                Rectangle().fill(Kit.line).frame(height: 1)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<columns, id: \.self) { i in
                        if i > 0 { Rectangle().fill(Kit.line).frame(width: 1).frame(maxHeight: .infinity) }
                        Group {
                            if i < row.count { part(row[i], all, near, days: days, shown: shown, today: today) } else { Color.clear.frame(height: 1) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if !tracker.problems.isEmpty {
                Rectangle().fill(Kit.line).frame(height: 1)
                TimePart("Not read") {
                    ForEach(tracker.problems, id: \.self) { Text($0).font(.nx(.footnote)).foregroundStyle(Theme.soon).accessibilityIdentifier("time-problem") }
                }
            }
        }
        .padding(.bottom, Device.isPhone ? PhonePlus.room : 24)
    }

    private func two(_ all: [TimeLog.Entry], from: String, to: String) -> [TimeLog.Entry] {
        guard let a = TimeLog.dayRange(from)?.0, let b = TimeLog.dayRange(to)?.1 else { return all }
        return all.filter { TimeLog.overlap($0, a, b, now: now) > 0 }
    }

    /// The parts that have something to say, as many beside each other as fit.
    private func rows(_ all: [TimeLog.Entry], _ days: [String]) -> [[Part]] {
        var parts: [Part] = [.classes, .week, .year]
        if store.planning.todayPlan.contains(where: { (store.planning.estimate($0) ?? 0) > 0 }) { parts.append(.plan) }
        if days.contains(where: { TimeLog.daySeconds(all, $0, now: now) > 0 }) { parts.append(.most) }
        let n: Int = max(1, columns)
        return stride(from: 0, to: parts.count, by: n).map { Array(parts[$0..<min(parts.count, $0 + n)]) }
    }

    @ViewBuilder
    private func part(_ p: Part, _ all: [TimeLog.Entry], _ near: [TimeLog.Entry], days: [String], shown: String, today: String) -> some View {
        switch p {
        case .classes: TimeByClass(all: near, days: days, now: now, goals: goals)
        case .week: weekPart(near, days: days, shown: shown, today: today)
        case .year:
            let first = TimeMap.firstSquare(today)
            TimeYear(squares: TimeMap.squares(all, from: first.day, today: today, goal: dayGoal, now: now), september: first.september, shown: shown, today: today) { pick($0) }
        case .plan: TimeAgainstPlan()
        case .most: TimeMost(all: near, days: days, now: now)
        }
    }

    private func weekPart(_ all: [TimeLog.Entry], days: [String], shown: String, today: String) -> some View {
        let plan = store.planning
        let spent: [TimeInterval] = days.map { TimeLog.daySeconds(all, $0, now: now) }
        let bars: [TimeDial.Bar] = TimeDial.week(days, planned: days.map { TimeDial.planned(plan, on: $0) }, spent: spent)
        return TimeWeekCard(bars: bars, shown: shown, today: today, pick: { pick($0) }, move: { by in
            week = by == 0 ? nil : Days.add(days[0], by * 7)
            day = nil
        }, focuses: TimeMap.focuses(all, days: days, now: now))
    }

    private func pick(_ d: String) {
        let monday: String = Days.weekStart(d)
        week = monday == Days.weekStart(store.today) ? nil : monday
        day = d
    }

    /// The goal for a day, in seconds (TimeDayGoal).
    private var dayGoal: TimeInterval? { TimeDayGoal.seconds(own: ownGoal) }

    /// The Study habit's own (weeks for a few-days-a-week habit), else days with 30 minutes.
    private func streak(_ all: [TimeLog.Entry], _ today: String) -> String {
        TimeLog.streakLine(studyHabit: TimeDayGoal.habit, entries: all, today: today, goal: dayGoal, now: now)
    }
}

/// A part: its name, a quiet line beside it, what it holds.
struct TimePart<Content: View, Trailing: View>: View {
    let title: String
    let say: String
    /// what its fold is kept by on the iPhone, where its name changes
    let id: String
    let content: () -> Content
    let trailing: () -> Trailing
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across

    init(_ title: String, say: String = "", id: String? = nil, @ViewBuilder content: @escaping () -> Content, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.say = say
        self.id = id ?? title
        self.content = content
        self.trailing = trailing
    }

    @ViewBuilder var body: some View {
        if Device.isPhone && across == .compact {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold(title, page: "time", id: id, count: say.isEmpty ? nil : say, trail: trailing) {
                    VStack(alignment: .leading, spacing: 8) { content() }.padding(.bottom, 10)
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            whole
        }
    }

    private var whole: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.nx(.title3, .bold)).foregroundStyle(Kit.ink).fixedSize(horizontal: true, vertical: false)
                    if !say.isEmpty { Text(say).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().minimumScaleFactor(0.8) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                trailing()
            }
            .frame(minHeight: space.tap)
            content()
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, space.partGap * 0.75)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

extension TimePart where Trailing == EmptyView {
    init(_ title: String, say: String = "", id: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title, say: say, id: id, content: content, trailing: { EmptyView() })
    }
}

/// A line of a part: a name in its colour, a bar, what it comes to.
struct TimeLineRow: View {
    let color: Color
    let name: String
    let part: Double
    let words: String
    var done = false
    /// past its estimate
    var over = false
    var strong = false
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if done { Image(systemName: "checkmark").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted) } else { Circle().fill(color).frame(width: 8, height: 8) }
            }
            .frame(width: 12)
            Text(name).font(.nx(.callout)).foregroundStyle(done ? Kit.muted : Kit.ink).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(Kit.selected)
                    .overlay(alignment: .leading) {
                        if part > 0 { Capsule().fill(over ? Theme.soon : color).frame(width: max(5, g.size.width * CGFloat(min(1, part)))) }
                    }
            }
            .frame(minWidth: 40, idealWidth: 90, maxWidth: 110)
            .frame(height: 5)
            Text(words).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(over ? Theme.soon : strong ? Kit.ink : Kit.muted)
                .lineLimit(1).fixedSize()
                .frame(minWidth: 58, alignment: .trailing)
        }
        .frame(minHeight: max(36, space.tap))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: the day

/// The shown day as a band: what was tracked, filled; what was planned at a time, an outline; a line at now.
private struct TimeBand: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let day: String
    let today: String
    let all: [TimeLog.Entry]
    let now: Date
    let goal: TimeInterval?
    let streak: String
    let change: (TimeLog.Entry) -> Void
    let goals: () -> Void
    let toToday: () -> Void

    @State private var width: CGFloat = 0
    private var isToday: Bool { day == today }

    var body: some View {
        let line: [TimeMap.Stretch] = TimeMap.line(all, day: day, now: now)
        let planned: [TimeMap.Outline] = TimeMap.outlines(store.planning, on: day)
        let band: TimeMap.Band = TimeMap.band(line, planned)
        let figures: TimeDial.Figures = TimeDial.figures(all, day: day, now: now)
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title
                    words(figures).fixedSize()
                    if isToday { streakLine.fixedSize() }
                    action
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) { title; Spacer(minLength: 0); action }
                    words(figures)
                    if isToday { streakLine }
                }
            }
            strip(line, planned, band)
            hours(band)
            subjects(line)
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, space.partGap * 0.85)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("time-band")
    }

    private var title: some View {
        Text(isToday ? "Today" : Days.label(day)).font(.nx(.title3, .bold)).foregroundStyle(Kit.ink).lineLimit(1)
            .accessibilityIdentifier("time-band-day")
    }

    private func words(_ f: TimeDial.Figures) -> some View {
        let met: Bool = isToday && (goal.map { f.today >= $0 } ?? false)
        return Text(TimeDial.dayWords(f, goal: goal, today: isToday)).font(.nx(.subheadline)).foregroundStyle(met ? Theme.accent : Kit.muted)
            .accessibilityIdentifier("time-hero")
    }

    private var streakLine: some View {
        Text(streak).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("time-streak")
    }

    @ViewBuilder
    private var action: some View {
        if !isToday {
            Button("Back to today", action: toToday).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize().accessibilityIdentifier("time-band-today")
        } else if goal == nil {
            Button("Set a daily goal", action: goals).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize().accessibilityIdentifier("time-set-goal")
        }
    }

    private func strip(_ line: [TimeMap.Stretch], _ planned: [TimeMap.Outline], _ band: TimeMap.Band) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.rests)
            ForEach(planned) { p in
                let hue: Color = TimeLook.color(p.workstream, store)
                shape.fill(hue.opacity(0.12)).overlay { shape.strokeBorder(hue.opacity(0.6), lineWidth: 1.5) }
                    .frame(width: long(band.place(p.from), band.place(p.to)))
                    .offset(x: width * CGFloat(band.place(p.from)))
                    .accessibilityElement()
                    .accessibilityLabel("Planned: \(p.title), \(clock(p.from)) to \(clock(p.to))")
                    .accessibilityIdentifier("time-band-planned")
            }
            ForEach(line) { s in
                let from: Double = band.place(s.from * 1440)
                shape.fill(TimeLook.color(TimeLook.place(s.entry, store), store))
                    .frame(width: long(from, band.place(s.to * 1440)))
                    .offset(x: width * CGFloat(from))
                    .accessibilityElement()
                    .accessibilityLabel(words(s.entry))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { change(s.entry) }
                    .accessibilityIdentifier("time-band-session")
            }
            if let at = TimeMap.place(now, day: day), at * 1440 >= band.from, at * 1440 <= band.to {
                Rectangle().fill(Kit.ink).frame(width: 2).offset(x: width * CGFloat(band.place(at * 1440)) - 1).accessibilityHidden(true)
            }
        }
        .frame(height: space.compact ? 40 : 48)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        // one tap for the whole band: a few minutes are a sliver no finger hits, so the nearest within reach is meant
        .onTapGesture(coordinateSpace: .local) { p in
            guard width > 0 else { return }
            let x: Double = Double(p.x / width)
            if let s = TimeMap.touched(x, line, band, slack: 0) {
                change(s.entry)
            } else if let o = planned.first(where: { band.place($0.from) <= x && x <= band.place($0.to) }) {
                store.openTaskId = o.id
            } else if let s = TimeMap.touched(x, line, band, slack: Double(18 / width)) {
                change(s.entry)
            }
        }
    }

    private func long(_ from: Double, _ to: Double) -> CGFloat { max(3, width * CGFloat(to - from)) }

    private func hours(_ band: TimeMap.Band) -> some View {
        let said = TimeMap.hours(band, most: max(3, Int(width / 46)))
        return ZStack {
            ForEach(said.indices, id: \.self) { i in
                Text(said[i].words).font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize()
                    .position(x: width * CGFloat(said[i].at), y: 8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    // whose colours they are, the longest first

    private struct Subject: Identifiable {
        let id: String
        let name: String
        let color: Color
        var seconds: TimeInterval
    }

    @ViewBuilder
    private func subjects(_ line: [TimeMap.Stretch]) -> some View {
        let list: [Subject] = that(line)
        if !list.isEmpty {
            FlowRow(spacing: 14) {
                ForEach(list) { s in
                    HStack(spacing: 6) {
                        Circle().fill(s.color).frame(width: 7, height: 7)
                        Text("\(s.name) \(TimeLog.spentShort(s.seconds))").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("time-band-subjects")
        }
    }

    private func that(_ line: [TimeMap.Stretch]) -> [Subject] {
        var out: [Subject] = []
        for s in line {
            let place: String? = TimeLook.place(s.entry, store)
            let w: Workstream? = place.flatMap { store.workstream($0) }
            if let i = out.firstIndex(where: { $0.id == w?.id ?? "" }) {
                out[i].seconds += s.seconds
            } else {
                out.append(Subject(id: w?.id ?? "", name: w?.name ?? "No class", color: TimeLook.color(place, store), seconds: s.seconds))
            }
        }
        return out.sorted { $0.seconds > $1.seconds }
    }

    private func clock(_ minute: Double) -> String {
        guard let (a, _) = TimeLog.dayRange(day) else { return "" }
        return TimeDial.clockAp(a.addingTimeInterval(minute * 60))
    }

    private func words(_ e: TimeLog.Entry) -> String {
        let from: String = e.startDate.map { TimeDial.clockAp($0) } ?? ""
        let to: String = e.endDate.map { TimeDial.clockAp($0) } ?? "now"
        return "\(TimeTracker.shared.title(e, in: store.snapshot)), \(from) to \(to)"
    }
}

// MARK: the week by class

private struct TimeByClass: View {
    @Environment(NexusStore.self) private var store
    let all: [TimeLog.Entry]
    let days: [String]
    let now: Date
    let goals: () -> Void
    @State private var everyOne = false
    private static let most = 6

    private struct Line: Identifiable {
        /// a class or project, "" the Inbox, "__gone" tasks no longer there
        let id: String
        let seconds: TimeInterval
        let before: TimeInterval
        let goal: TimeInterval?
        let w: Workstream?
        var name: String { id == "__gone" ? "Tasks no longer there" : id.isEmpty ? "Inbox" : (w?.name ?? id) }
    }

    var body: some View {
        let thisWeek: Bool = days.contains(store.today)
        let lines: [Line] = lines(thisWeek)
        let top: TimeInterval = max(1, lines.map(\.seconds).max() ?? 1)
        let before: TimeInterval = days.reduce(0) { $0 + TimeLog.daySeconds(all, Days.add($1, -7), now: now) }
        let shown = everyOne ? lines : Array(lines.prefix(Self.most))
        TimePart("By class", say: before > 0 ? "\(TimeLog.spentShort(before)) the week before" : "") {
            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Text(thisWeek ? "Nothing tracked this week yet." : "Nothing tracked that week.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                ForEach(shown) { l in row(l, top: top) }
                if lines.count > Self.most {
                    quiet(everyOne ? "Fewer" : "\(lines.count - Self.most) more", "time-ws-more") { everyOne.toggle() }
                }
                if let words = TimeMap.goalsLine(lines.compactMap { l in l.goal.map { (l.name, l.seconds, $0) } }) {
                    quiet(words, "time-goals-sum", goals)
                }
            }
        }
    }

    private func quiet(_ words: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading)
                .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    /// With a goal the bar fills toward it, else it is against the busiest class. Held: the week before, and a goal to pick.
    private func row(_ l: Line, top: TimeInterval) -> some View {
        let words: String = TimeLog.spentOrZero(l.seconds) + (l.goal.map { " / \(TimeLog.spent($0))" } ?? "")
        return TimeLineRow(color: l.id == "__gone" ? Kit.muted : store.color(workstream: l.id.isEmpty ? nil : l.id), name: l.name,
                           part: l.seconds / (l.goal ?? top), words: words, strong: l.goal.map { l.seconds >= $0 } ?? false)
            .accessibilityIdentifier(l.goal == nil ? "time-ws-spent" : "time-ws-goal")
            .contextMenu {
                Section(l.before > 0 ? "\(TimeLog.spent(l.before)) the week before" : "Nothing the week before") {
                    if let w = l.w { GoalChoices(w: w) }
                }
            }
    }

    /// What time went to, then (this week) each class with a goal that has no time yet, as on the laptop.
    private func lines(_ thisWeek: Bool) -> [Line] {
        let s = store.snapshot
        let key: (TimeLog.Entry) -> String = { TimeTracker.place($0, in: s) }
        let spent = TimeLog.grouped(all, days: days, now: now, key: key)
        let last = Dictionary(TimeLog.grouped(all, days: days.map { Days.add($0, -7) }, now: now, key: key).map { ($0.key, $0.seconds) }, uniquingKeysWith: +)
        func line(_ id: String, _ seconds: TimeInterval) -> Line {
            let w: Workstream? = id.isEmpty || id == "__gone" ? nil : store.workstream(id)
            return Line(id: id, seconds: seconds, before: last[id] ?? 0, goal: thisWeek ? w?.weekGoal.map { TimeInterval($0 * 60) } : nil, w: w)
        }
        var out: [Line] = spent.map { line($0.key, $0.seconds) }
        guard thisWeek else { return out }
        let have = Set(out.map(\.id))
        let idle: [Workstream] = s.workstreams.values.filter { $0.weekGoal != nil && !$0.parked && !$0.finished && !have.contains($0.id) }
        for w in idle.sorted(by: { $0.name < $1.name }) { out.append(line(w.id, 0)) }
        return out
    }
}

// MARK: the school year

/// A square a day since the week of 1 September, a column a week, darker the more was tracked; a tap shows that day. The squares keep a
/// size a finger hits, so a long year is scrolled sideways, from its end.
private struct TimeYear: View {
    let squares: [TimeMap.Square]
    let september: Bool
    let shown: String
    let today: String
    let pick: (String) -> Void
    private let side: CGFloat = 26
    private let gap: CGFloat = 4

    var body: some View {
        let total: TimeInterval = squares.reduce(0) { $0 + $1.seconds }
        let hours: Int = Int(total / 3600)
        TimePart(september ? "Since September" : "Last five weeks", say: hours > 0 ? "\(hours) hour\(hours == 1 ? "" : "s")" : TimeLog.spentShort(total), id: "year") {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<(squares.count / 7), id: \.self) { w in
                            VStack(spacing: 0) { ForEach(squares[(w * 7)..<(w * 7 + 7)]) { s in square(s) } }
                        }
                    }
                }
                .defaultScrollAnchor(.trailing)
                .frame(height: (side + gap) * 7)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("time-year")
                Text(foot).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().accessibilityIdentifier("time-month")
            }
        }
    }

    /// The month so far, or the day that was picked.
    private var foot: String {
        if shown != today, let s = squares.first(where: { $0.day == shown }) { return said(s) }
        let month: TimeInterval = squares.filter { $0.day.prefix(7) == today.prefix(7) }.reduce(0) { $0 + $1.seconds }
        return month > 0 ? "\(TimeLog.spentShort(month)) this month" : "Nothing yet this month"
    }

    private func said(_ s: TimeMap.Square) -> String {
        "\(s.day == today ? "Today" : Days.label(s.day)): \(s.seconds > 0 ? TimeLog.spent(s.seconds) : "nothing tracked")\(s.met ? ", goal met" : "")"
    }

    @ViewBuilder
    private func square(_ s: TimeMap.Square) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        if s.ahead {
            Color.clear.frame(width: side + gap, height: side + gap).accessibilityHidden(true)
        } else {
            Button { pick(s.day) } label: {
                shape.fill(s.seconds > 0 ? Theme.accent.opacity(0.18 + 0.72 * s.shade) : Kit.hover)
                    .overlay { if s.day == shown { shape.strokeBorder(Kit.ink, lineWidth: 2) } }
                    .frame(width: side, height: side)
                    .frame(width: side + gap, height: side + gap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(said(s))
            .accessibilityAddTraits(s.day == shown ? .isSelected : [])
            .accessibilityIdentifier("time-square-\(s.day)")
        }
    }
}

// MARK: tasks

/// Today's planned tasks with an estimate and the time spent on each, so estimates get truer.
private struct TimeAgainstPlan: View {
    @Environment(NexusStore.self) private var store

    private struct Line: Identifiable {
        let task: NexusTask
        let estimate: TimeInterval
        let spent: TimeInterval
        var id: String { task.id }
    }

    var body: some View {
        let lines: [Line] = lines
        let spent: TimeInterval = lines.reduce(0) { $0 + $1.spent }
        let estimate: TimeInterval = lines.reduce(0) { $0 + $1.estimate }
        TimePart("Against the plan", say: "\(TimeLog.spentOrZero(spent)) of \(TimeLog.spent(estimate))") {
            VStack(spacing: 0) { ForEach(lines) { l in row(l) } }
        }
    }

    private func row(_ l: Line) -> some View {
        let words: String = (l.spent > 0 ? TimeLog.spentShort(l.spent) + " / " : "") + TimeLog.spent(l.estimate)
        return Button { store.openTaskId = l.id } label: {
            TimeLineRow(color: store.color(l.task), name: l.task.text, part: l.spent / l.estimate, words: words, done: l.task.done, over: l.spent > l.estimate)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("time-plan-row")
    }

    private var lines: [Line] {
        store.planning.todayPlan.compactMap { t in
            guard let hours = store.planning.estimate(t), hours > 0 else { return nil }
            return Line(task: t, estimate: hours * 3600, spent: TimeTracker.shared.seconds(t.id, in: store.snapshot))
        }
    }
}

/// The week's tasks with the most time.
private struct TimeMost: View {
    @Environment(NexusStore.self) private var store
    let all: [TimeLog.Entry]
    let days: [String]
    let now: Date

    var body: some View {
        let list = Array(TimeLog.grouped(all, days: days, now: now, key: { $0.task + "\n" + ($0.task.hasPrefix(TimeTracker.study) ? $0.title : "") }).prefix(6))
        let top: TimeInterval = max(1, list.first?.seconds ?? 1)
        TimePart("Most time", say: days.contains(store.today) ? "by task, this week" : "by task, that week") {
            VStack(spacing: 0) {
                ForEach(list, id: \.key) { g in
                    let id: String = String(g.key.prefix { $0 != "\n" })
                    if let e = all.last(where: { $0.task == id && (!id.hasPrefix(TimeTracker.study) || g.key.hasSuffix("\n" + $0.title)) }) { row(e, g.seconds / top, g.seconds) }
                }
            }
        }
    }

    private func row(_ e: TimeLog.Entry, _ part: Double, _ seconds: TimeInterval) -> some View {
        Button { if store.task(e.task) != nil { store.openTaskId = e.task } } label: {
            TimeLineRow(color: TimeLook.color(TimeLook.place(e, store), store), name: TimeTracker.shared.title(e, in: store.snapshot), part: part, words: TimeLog.spentShort(seconds))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("time-most-row")
    }
}
