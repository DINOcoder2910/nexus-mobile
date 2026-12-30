import SwiftUI
import NexusCore

/// Placing an exam, in Exams' side (the laptop's screens/exams/Placing.tsx): pick a paper and press its day in the calendar; the next
/// subject with no day is picked at once, so a whole timetable goes in one press each. A paper that has its day is moved the same way.
/// Which paper goes where is NexusCore's ExamRoad; ExamsModel saves it and offers the Undo.
struct ExamPlacing: View {
    /// What the calendar remembers while the page is open: the side is drawn anew as he looks at something else.
    struct Look: Equatable {
        var pick: ExamRoad.Pick?
        /// the month shown (counted as ExamRoad.monthOf); nil until something set it
        var at: Int?
    }

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let model: ExamsModel
    @Binding var look: Look
    /// a day was pressed (nil: the calendar stays for the next one), or the last one has its day: which exam it is
    let placed: (String?) -> Void
    let close: () -> Void
    @State private var short = false

    private var subjects: [ExamRoad.Subject] { model.subjects.map { ExamsPage.road($0, today: store.today) } }

    var body: some View {
        let all = subjects
        let now = ExamRoad.ready(look.pick, all)
        side(now, all)
            // (measured without the keyboard, which would swap the page under the field he types in)
            .background {
                Color.clear.ignoresSafeArea(.keyboard)
                    .onGeometryChange(for: Bool.self) { !Device.isPhone && $0.size.height < 640 } action: { short = $0 }
            }
    }

    /// The calendar stands at the foot. Where the side is short (an iPad on its side, under the road) it scrolls with the papers.
    @ViewBuilder private func side(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> some View {
        if short {
            Detail(title(now, all), id: "place", onClose: close) {
                papers(now, all)
                calendar(now, all)
                note
            } head: { lead }
        } else {
            Detail(title(now, all), id: "place", onClose: close) {
                papers(now, all)
                note
            } head: { lead } foot: { calendar(now, all) }
        }
    }

    private func papers(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows(now, all)) { r in
                ExamPickRow(subject: r.subject, paper: r.paper, picked: picked(r, now), color: store.color(workstream: r.subject.id),
                            pick: $look.pick) { open(r) }
            }
        }
        .padding(.horizontal, -10)
    }

    private var note: some View {
        Text("Each exam is a starred task in its subject. It counts down on Home and Today, and shows on its day in the Planner and Calendar.")
            .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }

    private var lead: some View {
        Text("Pick a paper, then press its day").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
    }

    private func calendar(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> some View {
        ExamCalendar(placed: ExamRoad.placed(all), at: month(all), picked: now?.subject, hint: hint(now, all), press: { press($0, now) })
    }

    private func title(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> String {
        guard let now, now.id != nil, let s = all.first(where: { $0.id == now.subject }) else { return "Place an exam" }
        return "Move \(s.name) \(now.paper)"
    }

    private func month(_ all: [ExamRoad.Subject]) -> Binding<Int> {
        let today = store.today
        return Binding(get: { ExamRoad.clamp(look.at ?? ExamRoad.start(all, today: today), today: today) },
                       set: { look.at = ExamRoad.clamp($0, today: today) })
    }

    // MARK: the papers

    private struct Row: Identifiable {
        var subject: ExamRoad.Subject
        var paper: ExamRoad.Paper?
        var id: String { paper?.id ?? subject.id + "/new" }
    }

    /// What waits for its day first, so the paper about to be placed is always in sight; then the ones that have theirs.
    private func rows(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> [Row] {
        var out: [Row] = []
        for s in all {
            let adding: Bool = now?.subject == s.id && now?.id == nil
            if adding && !s.papers.isEmpty { out.insert(Row(subject: s, paper: nil), at: 0) }
            if s.papers.isEmpty { out.append(Row(subject: s, paper: nil)) }
        }
        for p in ExamRoad.placed(all) {
            if let s = all.first(where: { $0.id == p.subject }) { out.append(Row(subject: s, paper: p)) }
        }
        return out
    }

    /// The pick as it stands, when it is this row's.
    private func picked(_ r: Row, _ now: ExamRoad.Pick?) -> ExamRoad.Pick? {
        guard let now, now.subject == r.subject.id, now.id == r.paper?.id else { return nil }
        return now
    }

    private func open(_ r: Row) {
        guard let p = r.paper else { look.pick = ExamRoad.fresh(r.subject); return }
        look.pick = ExamRoad.Pick(p)
        look.at = ExamRoad.monthOf(p.date)
    }

    // MARK: a day

    /// What a press on a day does, for VoiceOver.
    private func hint(_ now: ExamRoad.Pick?, _ all: [ExamRoad.Subject]) -> String {
        guard let now, let s = all.first(where: { $0.id == now.subject }) else { return "" }
        return "Puts \(s.name) \(now.paper) on this day"
    }

    private func press(_ day: String, _ now: ExamRoad.Pick?) {
        guard let now else { return }
        // (the month stays, whatever the first exam is afterwards)
        look.at = ExamRoad.monthOf(day)
        placed(nil)
        model.place(now, on: day, today: store.today) { next, exam in
            look.pick = next
            if let exam { placed(exam) }
        }
    }
}

/// One paper to place or move: its subject and day, and while it is picked its name, its time and + Paper.
private struct ExamPickRow: View {
    let subject: ExamRoad.Subject
    let paper: ExamRoad.Paper?
    let picked: ExamRoad.Pick?
    let color: Color
    @Binding var pick: ExamRoad.Pick?
    let open: () -> Void
    @Environment(\.space) private var space

    private var state: String {
        if let paper { return "\(paper.paper), \(Days.label(paper.date))" }
        return picked != nil ? "press its day" : "no day yet"
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: open) { name }
                .buttonStyle(.plain)
                .accessibilityLabel("\(subject.name), \(state)")
                .accessibilityAddTraits(picked != nil ? .isSelected : [])
                .accessibilityIdentifier("road-paper")
            if let picked { fields(picked) }
        }
        .background(picked != nil ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private var name: some View {
        HStack(spacing: 10) {
            SubjectDot(color: color, size: 8)
            Text(subject.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 6)
            Text(state).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: max(40, space.tap))
        .contentShape(Rectangle())
    }

    private func fields(_ now: ExamRoad.Pick) -> some View {
        HStack(spacing: 8) {
            TextField("Paper", text: Binding(get: { now.paper }, set: { v in change(now) { $0.paper = v } }))
                .textFieldStyle(.kit)
                .font(.nx(.subheadline))
                .submitLabel(.done)
                .accessibilityIdentifier("road-paper-name")
            time(now)
            if paper != nil {
                Button { pick = ExamRoad.fresh(subject) } label: { Label("Paper", systemImage: "plus") }
                    .softButton()
                    .accessibilityLabel("Another paper of \(subject.name)")
                    .accessibilityIdentifier("road-add")
            }
        }
        .padding(.leading, 28).padding(.trailing, 10).padding(.bottom, 10)
    }

    @ViewBuilder
    private func time(_ now: ExamRoad.Pick) -> some View {
        if now.time.isEmpty {
            Button { change(now) { $0.time = "09:00" } } label: { Label("Time", systemImage: "clock") }
                .softButton()
                .accessibilityLabel("Add the time")
                .accessibilityIdentifier("road-time-add")
        } else {
            DatePicker("Time", selection: Binding(get: { ExamClock.time(now.time) }, set: { d in change(now) { $0.time = ExamClock.words(d) } }),
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityIdentifier("road-time")
        }
    }

    private func change(_ now: ExamRoad.Pick, _ f: (inout ExamRoad.Pick) -> Void) {
        var p = now
        f(&p)
        pick = p
    }
}

/// The months to press a day in: one at a time, turned by a swipe, the arrows, or its name in the strip.
private struct ExamCalendar: View {
    let placed: [ExamRoad.Paper]
    @Binding var at: Int
    let picked: String?
    let hint: String
    let press: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.space) private var space
    @State private var width: CGFloat = 0

    private var today: String { store.today }
    /// a week's row, a little over what a finger or a pointer needs
    private var tall: CGFloat { Device.isPhone ? 44 : space.tap + 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            strip
            months
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("road-calendar")
    }

    private func show(_ month: Int) {
        let to = ExamRoad.clamp(month, today: today)
        withAnimation(still ? nil : Kit.snap) { at = to }
    }

    private var head: some View {
        let all = ExamRoad.months(today: today)
        return HStack(spacing: 5) {
            Text(ExamRoad.monthName(at)).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text(String(ExamRoad.year(at))).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            Spacer(minLength: 8)
            arrow("chevron.left", "Month before", "road-prev", off: at <= all.lowerBound) { show(at - 1) }
            arrow("chevron.right", "Month after", "road-next", off: at >= all.upperBound) { show(at + 1) }
        }
        .lineLimit(1)
    }

    private func arrow(_ icon: String, _ name: String, _ id: String, off: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                .frame(width: max(36, space.tap), height: max(36, space.tap)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(off)
        .opacity(off ? 0.35 : 1)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    private var strip: some View {
        HStack(spacing: 0) {
            ForEach(ExamRoad.strip(today: today, at: at, shown: 1, count: Device.isPhone ? 7 : 8), id: \.self) { m in stripMonth(m, on: m == at) }
        }
    }

    private func stripMonth(_ m: Int, on: Bool) -> some View {
        Button { show(m) } label: {
            Text(ExamRoad.monthShort(m))
                .font(.nx(.footnote, on ? .semibold : .regular))
                .foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ExamRoad.monthName(m)) \(String(ExamRoad.year(m)))")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("road-month")
    }

    private var months: some View {
        // room for six weeks whatever the month, or the days would move under the finger
        let height: CGFloat = ExamMonth.head + tall * 6
        let byDay = Dictionary(grouping: placed, by: \.date)
        // (not before its width is known: laid at no width, a calendar that opened on another month than the first showed the first)
        return ZStack { if width > 0 { pages(byDay) } }.frame(height: height)
    }

    private func pages(_ byDay: [String: [ExamRoad.Paper]]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(ExamRoad.months(today: today), id: \.self) { m in
                    ExamMonth(month: m, today: today, tall: tall, byDay: byDay, color: { store.color(workstream: $0) }, picked: picked, hint: hint, press: press)
                        .frame(width: width)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: page)
        .scrollIndicators(.hidden)
    }

    /// The month swiped to.
    private var page: Binding<Int?> {
        Binding(get: { at }, set: { m in if let m, m != at { at = m } })
    }
}

/// A month, Monday to Sunday: a button for each day, an exam's in its subject's colour.
private struct ExamMonth: View {
    /// the height of the week's letters
    static let head: CGFloat = 20

    let month: Int
    let today: String
    let tall: CGFloat
    let byDay: [String: [ExamRoad.Paper]]
    let color: (String) -> Color
    /// the subject being placed: its colour shows under the finger
    let picked: String?
    let hint: String
    let press: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            letters
            ForEach(Array(ExamRoad.weeks(month).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in cell(week[i]) }
                }
            }
        }
    }

    private var letters: some View {
        HStack(spacing: 0) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, w in
                Text(w).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity)
            }
        }
        .frame(height: Self.head)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ day: String?) -> some View {
        if let day {
            let here: [ExamRoad.Paper] = byDay[day] ?? []
            let own: Color? = here.first.map { color($0.subject) }
            Button { press(day) } label: { Text(String(Int(day.suffix(2)) ?? 0)) }
                .buttonStyle(ExamDayStyle(tall: tall, lit: own, under: picked.map { color($0) } ?? Theme.accent, today: day == today, more: here.count))
                .disabled(day < today)
                .accessibilityLabel(ExamRoad.dayLabel(day, here))
                .accessibilityHint(hint)
                .accessibilityIdentifier("road-day-\(day)")
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: tall).accessibilityHidden(true)
        }
    }
}

/// A day: its number, filled with the subject's colour where an exam is, a ring round today, faint once gone by. The whole cell takes
/// the press.
private struct ExamDayStyle: ButtonStyle {
    var tall: CGFloat
    var lit: Color?
    var under: Color
    var today: Bool
    var more: Int
    @Environment(\.isEnabled) private var enabled

    private static let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

    func makeBody(configuration: Configuration) -> some View {
        let filled: Bool = lit != nil || configuration.isPressed
        let fill: Color = lit ?? (configuration.isPressed ? under.opacity(0.7) : .clear)
        return configuration.label
            .font(.nx(.subheadline, filled ? .semibold : .regular))
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(filled ? Kit.onAccent : Kit.ink)
            .frame(maxWidth: .infinity)
            .frame(height: tall - 3)
            .background { Self.shape.fill(fill).padding(.horizontal, 1.5) }
            .overlay { if today { Self.shape.strokeBorder(Kit.muted, lineWidth: 1.5).padding(.horizontal, 1.5) } }
            .overlay(alignment: .topTrailing) { if more > 1 { count } }
            .opacity(enabled ? 1 : 0.4)
            .frame(height: tall)
            .contentShape(Rectangle())
    }

    private var count: some View {
        Text(String(more)).font(.nx(size: 10, .semibold)).foregroundStyle(Kit.onAccent).padding(.trailing, 5).padding(.top, 2)
    }
}
