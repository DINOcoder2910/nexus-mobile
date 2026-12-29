import SwiftUI
import NexusCore

/// The top of Exams (Dec 22 2026), as the laptop's (nexus `desktop/src/screens/ExamRoad.tsx`): the days to the next exam, each
/// subject with its day, the months to press a day in, and under them the road from today to the last paper with every exam a
/// light at its day. Which paper goes where is NexusCore's ExamRoad; ExamsView saves it (examSet) and offers the Undo.
/// The sky is examroad.css's, light and dark; what stands on it takes the dark theme's colours. Nothing here loops.
struct ExamRoadView: View {
    /// What the road remembers while the page is open. It lives in ExamsView: a List drops the state of a row scrolled away.
    struct Look: Equatable {
        var pick: ExamRoad.Pick?
        /// the first month shown (counted as ExamRoad.monthOf); nil until something set it
        var at: Int?
        var width: CGFloat = 0
    }

    @Environment(NexusStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    let subjects: [ExamRoad.Subject]
    @Binding var look: Look
    let place: (ExamRoad.Pick, String) -> Void

    private var today: String { store.today }
    private var placed: [ExamRoad.Paper] { ExamRoad.placed(subjects) }
    private var current: ExamRoad.Pick? { ExamRoad.current(look.pick, subjects) }
    private var at: Int { ExamRoad.clamp(look.at ?? ExamRoad.start(subjects, today: today), today: today) }
    private var shape: ExamRoad.Shape { ExamRoad.shape(width: Double(look.width), phone: Device.isPhone) }

    var body: some View {
        VStack(spacing: 0) {
            if look.width > 0 {
                content
            } else {
                Color.clear.frame(height: 340)
            }
        }
        .frame(maxWidth: .infinity)
        .environment(\.colorScheme, .dark)
        .background { ExamSky(wide: shape.beside) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { look.width = $0 }
        .onAppear { if look.at == nil { look.at = at } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-road")
    }

    @ViewBuilder
    private var content: some View {
        let s = shape
        Group {
            if s.beside {
                HStack(alignment: .top, spacing: CGFloat(ExamRoad.Shape.gap)) {
                    side.frame(width: CGFloat(s.left))
                    calendar(s)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    side
                    calendar(s)
                }
            }
        }
        .padding(.horizontal, CGFloat(s.pad))
        .padding(.top, 16)
        ExamRoadLine(placed: placed, today: today, width: look.width, pad: CGFloat(s.pad), open: open)
    }

    // MARK: the heading and the subjects

    private var side: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading.padding(.horizontal, 6)
            VStack(spacing: 0) {
                ForEach(rows) { r in
                    ExamPickRow(subject: r.subject, paper: r.paper, picked: picked(r), color: store.color(workstream: r.subject.id), stacked: shape.stacked,
                                pick: $look.pick) { openRow(r) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var heading: some View {
        if let first = placed.first {
            let h = ExamRoad.headline(first, today: today)
            HStack(alignment: .center, spacing: 10) {
                Text(h.count)
                    .font(.nx(size: h.isNumber ? 44 : 26, .bold, display: true, relativeTo: .largeTitle))
                    .monospacedDigit().lineLimit(1).fixedSize()
                Text(h.rest).font(.nx(.callout)).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(h.count + " " + h.rest)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("road-count")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Place your exams")
                    .font(.nx(size: 26, .bold, display: true, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)
                Text("Pick a subject, then press its day.").font(.nx(.callout)).foregroundStyle(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
        }
    }

    private struct Row: Identifiable {
        var subject: ExamRoad.Subject
        var paper: ExamRoad.Paper?
        var id: String { paper?.id ?? subject.id + "/new" }
    }

    /// Each subject with its papers, and an empty one while a new paper of it is being placed.
    private var rows: [Row] {
        let now = current
        var out: [Row] = []
        for s in subjects {
            for p in s.papers { out.append(Row(subject: s, paper: p)) }
            let adding: Bool = now?.subject == s.id && now?.id == nil
            if s.papers.isEmpty || adding { out.append(Row(subject: s, paper: nil)) }
        }
        return out
    }

    /// The pick as it stands, when it is this row's.
    private func picked(_ r: Row) -> ExamRoad.Pick? {
        guard let now = current, now.subject == r.subject.id, now.id == r.paper?.id else { return nil }
        return now
    }

    private func openRow(_ r: Row) {
        if let p = r.paper { open(p) } else { look.pick = ExamRoad.fresh(r.subject) }
    }

    /// An exam picked (its row, its light): its month shows, and another day pressed moves it.
    private func open(_ p: ExamRoad.Paper) {
        look.pick = ExamRoad.Pick(p)
        let month = ExamRoad.monthOf(p.date)
        // already on screen: the months stay as they are
        if month < at || month >= at + shape.months { show(month) }
    }

    // MARK: the months

    private func show(_ month: Int) {
        let to = ExamRoad.clamp(month, today: today)
        withAnimation(still || shape.months > 1 ? nil : .snappy) { look.at = to }
    }

    private func calendar(_ s: ExamRoad.Shape) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            strip(s)
            months(s)
        }
        .padding(.horizontal, CGFloat(s.inset))
        .padding(.vertical, 7)
        .background(ExamSky.ground.opacity(s.beside ? 0.3 : 0.42), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("road-calendar")
    }

    private func strip(_ s: ExamRoad.Shape) -> some View {
        let first = at
        let all = ExamRoad.months(today: today)
        let names = ExamRoad.strip(today: today, at: first, shown: s.months, count: s.calendar < 420 ? 7 : 9)
        return HStack(spacing: 0) {
            arrow("chevron.left", "Month before", "road-prev", off: first <= all.lowerBound) { show(first - 1) }
            ForEach(names, id: \.self) { m in stripMonth(m, on: m >= first && m < first + s.months) }
            arrow("chevron.right", "Month after", "road-next", off: first >= all.upperBound) { show(first + 1) }
            if s.beside { Spacer(minLength: 0) }
        }
    }

    private func arrow(_ icon: String, _ name: String, _ id: String, off: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).font(.nx(.subheadline, .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(ExamRoadPress())
        .disabled(off)
        .opacity(off ? 0.35 : 1)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    private func stripMonth(_ m: Int, on: Bool) -> some View {
        Button { show(m) } label: {
            Text(ExamRoad.monthShort(m))
                .font(.nx(.footnote, on ? .semibold : .regular))
                .foregroundStyle(.white.opacity(on ? 1 : 0.8))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: 48).frame(height: 28)
                .background(ExamSky.ground.opacity(on ? 0.5 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(ExamRoadPress())
        .accessibilityLabel("\(ExamRoad.monthName(m)) \(String(ExamRoad.year(m)))")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("road-month")
    }

    @ViewBuilder
    private func months(_ s: ExamRoad.Shape) -> some View {
        // a week's row is lower than a finger (a calendar's rows can't overlap), so a day is wider than it is tall
        let tall: CGFloat = Device.isPhone ? 42 : 38
        // months turned by the arrows take the weeks they have; one swiped to keeps room for six, or the page would move under the finger
        let weeks: Int = s.months > 1 ? (at..<(at + s.months)).map { m in ExamRoad.weeks(m).filter { week in week.contains { $0 != nil } }.count }.max() ?? 6 : 6
        let height: CGFloat = ExamMonth.head + tall * CGFloat(weeks)
        let byDay = Dictionary(grouping: placed, by: \.date)
        if s.months > 1 {
            HStack(alignment: .top, spacing: CGFloat(ExamRoad.Shape.monthGap)) {
                ForEach(at..<(at + s.months), id: \.self) { m in month(m, byDay, tall) }
            }
            .frame(height: height, alignment: .top)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(ExamRoad.months(today: today), id: \.self) { m in
                        month(m, byDay, tall).frame(width: CGFloat(s.calendar))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: page)
            .scrollIndicators(.hidden)
            .frame(width: CGFloat(s.calendar), height: height)
        }
    }

    /// The month swiped to.
    private var page: Binding<Int?> {
        Binding(get: { at }, set: { m in if let m, m != look.at { look.at = m } })
    }

    private func month(_ m: Int, _ byDay: [String: [ExamRoad.Paper]], _ tall: CGFloat) -> some View {
        let now = current
        return ExamMonth(month: m, today: today, tall: tall, byDay: byDay,
                         color: { store.color(workstream: $0) },
                         picked: now?.subject, hint: hint(now), press: press)
    }

    /// What a press on a day does, for VoiceOver.
    private func hint(_ now: ExamRoad.Pick?) -> String {
        guard let now, let s = subjects.first(where: { $0.id == now.subject }) else { return "" }
        return "Puts \(s.name) \(now.paper) on this day"
    }

    /// The picked paper goes on the day; with nothing picked, a day's exam is picked.
    private func press(_ day: String) {
        if let now = current { place(now, day); return }
        if let p = placed.first(where: { $0.date == day }) { open(p) }
    }
}

/// A press on the road's own buttons: a little fainter, no shape of its own.
private struct ExamRoadPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// One paper to place or move: its subject and day, and while it is picked its name, its time and + Paper.
private struct ExamPickRow: View {
    let subject: ExamRoad.Subject
    let paper: ExamRoad.Paper?
    let picked: ExamRoad.Pick?
    let color: Color
    /// a narrow column: the day under the name, the paper's name over its time
    let stacked: Bool
    @Binding var pick: ExamRoad.Pick?
    let open: () -> Void

    private var state: String {
        if let paper { return "\(paper.paper) · \(Days.label(paper.date))" }
        return picked != nil ? "press its day" : "no day yet"
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: open) { name }
                .buttonStyle(ExamRoadPress())
                .accessibilityLabel("\(subject.name), \(state)")
                .accessibilityAddTraits(picked != nil ? .isSelected : [])
                .accessibilityIdentifier("road-paper")
            if let picked { fields(picked) }
        }
        .background(ExamSky.ground.opacity(picked != nil ? 0.46 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var name: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10)
                .shadow(color: color.opacity(paper != nil ? 0.9 : 0), radius: 6)
            if stacked {
                VStack(alignment: .leading, spacing: 1) { title; day }
                Spacer(minLength: 0)
            } else {
                title
                Spacer(minLength: 6)
                day.layoutPriority(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var title: some View {
        Text(subject.name).font(.nx(.subheadline, .semibold)).foregroundStyle(.white).lineLimit(1)
    }

    private var day: some View {
        Text(state).font(.nx(.footnote)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
    }

    @ViewBuilder
    private func fields(_ now: ExamRoad.Pick) -> some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 6) {
                    paperName(now)
                    HStack(spacing: 6) { time(now); another }
                }
            } else {
                HStack(spacing: 6) { paperName(now); time(now); another }
            }
        }
        .padding(.leading, 30).padding(.trailing, 10).padding(.bottom, 8)
    }

    private func paperName(_ now: ExamRoad.Pick) -> some View {
        TextField("Paper", text: Binding(get: { now.paper }, set: { v in change(now) { $0.paper = v } }))
            .textFieldStyle(.plain)
            .font(.nx(.subheadline))
            .foregroundStyle(.white)
            .submitLabel(.done)
            .padding(.horizontal, 9)
            .frame(height: 36)
            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityIdentifier("road-paper-name")
    }

    @ViewBuilder
    private var another: some View {
        if paper != nil {
            chip("Paper", "plus") { pick = ExamRoad.fresh(subject) }
                .accessibilityLabel("Another paper of \(subject.name)")
                .accessibilityIdentifier("road-add")
        }
    }

    @ViewBuilder
    private func time(_ now: ExamRoad.Pick) -> some View {
        if now.time.isEmpty {
            chip("Time", "clock") { change(now) { $0.time = "09:00" } }
                .accessibilityLabel("Add the time")
                .accessibilityIdentifier("road-time-add")
        } else {
            DatePicker("Time", selection: Binding(get: { ExamsView.time(now.time) }, set: { d in change(now) { $0.time = ExamsView.clock(d) } }),
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(.white)
                .accessibilityIdentifier("road-time")
        }
    }

    private func chip(_ words: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 4) {
                Image(systemName: icon).imageScale(.small)
                Text(words)
            }
            .font(.nx(.footnote)).foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 36)
            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(ExamRoadPress())
        .fixedSize()
    }

    private func change(_ now: ExamRoad.Pick, _ f: (inout ExamRoad.Pick) -> Void) {
        var p = now
        f(&p)
        pick = p
    }
}

/// A month: its name, Monday to Sunday, and a button for each day, an exam's in its subject's colour.
private struct ExamMonth: View {
    /// the height of the name and the week's letters
    static let head: CGFloat = 42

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
            title
            letters
            ForEach(Array(ExamRoad.weeks(month).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in cell(week[i]) }
                }
            }
        }
    }

    private var title: some View {
        HStack(spacing: 5) {
            Text(ExamRoad.monthName(month)).font(.nx(.callout, .semibold)).foregroundStyle(.white)
            Text(String(ExamRoad.year(month))).font(.nx(.callout)).foregroundStyle(.white.opacity(0.75))
        }
        .lineLimit(1)
        .padding(.leading, 8)
        .frame(height: 26)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var letters: some View {
        HStack(spacing: 0) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, w in
                Text(w).font(.nx(.caption2)).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity)
            }
        }
        .frame(height: Self.head - 26)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ day: String?) -> some View {
        if let day {
            let here: [ExamRoad.Paper] = byDay[day] ?? []
            let own: Color? = here.first.map { color($0.subject) }
            Button { press(day) } label: { Text(String(Int(day.suffix(2)) ?? 0)) }
                .buttonStyle(ExamDayStyle(tall: tall, lit: own, under: picked.map { color($0) } ?? .white, today: day == today, more: here.count))
                .disabled(day < today)
                .accessibilityLabel(ExamRoad.dayLabel(day, here))
                .accessibilityHint(hint)
                .accessibilityIdentifier("road-day-\(day)")
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: tall).accessibilityHidden(true)
        }
    }
}

/// A day: its number, a light in the subject's colour where an exam is, a ring round today, faint once gone by. The whole cell
/// takes the press.
private struct ExamDayStyle: ButtonStyle {
    var tall: CGFloat
    var lit: Color?
    var under: Color
    var today: Bool
    var more: Int
    @Environment(\.isEnabled) private var enabled

    static let ink = Color(red: 16 / 255, green: 20 / 255, blue: 37 / 255)

    func makeBody(configuration: Configuration) -> some View {
        let filled: Bool = lit != nil || configuration.isPressed
        let fill: Color = lit ?? (configuration.isPressed ? under.opacity(0.7) : .clear)
        return configuration.label
            .font(.nx(.subheadline, filled ? .bold : .regular))
            .monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(filled ? Self.ink : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: tall - 4)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill)
                    .shadow(color: (lit ?? .clear).opacity(0.7), radius: 8)
                    .padding(.horizontal, 1)
            }
            .overlay { if today { ring } }
            .overlay(alignment: .topTrailing) { if more > 1 { count } }
            .opacity(enabled ? 1 : 0.4)
            .frame(height: tall)
            .contentShape(Rectangle())
    }

    private var ring: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
            .padding(.horizontal, 1)
    }

    private var count: some View {
        Text(String(more)).font(.nx(size: 10, .semibold)).foregroundStyle(Self.ink).padding(.trailing, 5).padding(.top, 2)
    }
}

/// The road: today at its start, the months along it, and a light for each day with an exam. A light fades in once, as it is placed.
private struct ExamRoadLine: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    let placed: [ExamRoad.Paper]
    let today: String
    let width: CGFloat
    let pad: CGFloat
    let open: (ExamRoad.Paper) -> Void

    /// the sky above the ground that the lights shine into, and the ground
    static let air: CGFloat = 44
    static let ground: CGFloat = 40

    /// The road starts and ends a little inside the page, so a light today or at the end is whole.
    private var long: CGFloat { max(1, width - 2 * pad - 12) }

    var body: some View {
        let lights = ExamRoad.lights(placed, today: today)
        ZStack(alignment: .topLeading) {
            marks
            if lights.isEmpty { none }
            ForEach(lights) { l in
                light(l).position(x: long * CGFloat(l.x), y: Self.air - 15)
                    .transition(.opacity)
            }
        }
        .animation(still ? nil : .easeOut(duration: 0.5), value: lights.map(\.date))
        .frame(width: long, height: Self.air + Self.ground)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) { ExamSky.floor.frame(height: Self.ground, alignment: .top).clipped() }
    }

    private var none: some View {
        Text("Each exam lights up here as you place it.")
            .font(.nx(.footnote)).foregroundStyle(.white.opacity(0.85))
            .lineLimit(1).minimumScaleFactor(0.8)
            .position(x: long / 2, y: Self.air + 11)
            .accessibilityIdentifier("road-none")
    }

    private var marks: some View {
        let names: [ExamRoad.Mark] = ExamRoad.marks(last: placed.last?.date, today: today, width: Double(long))
        let foot: CGFloat = Self.air + Self.ground - 10
        return ZStack(alignment: .topLeading) {
            Circle().fill(.white).frame(width: 10, height: 10).position(x: 5, y: Self.air)
            Text("Today").position(x: 17, y: foot)
            ForEach(names) { m in
                Text(ExamRoad.monthShort(m.month)).position(x: long * CGFloat(m.x), y: foot)
            }
        }
        .font(.nx(size: 11.5, relativeTo: .caption2))
        .foregroundStyle(.white.opacity(0.8))
        .accessibilityHidden(true)
    }

    private func light(_ l: ExamRoad.Light) -> some View {
        let first = l.papers[0]
        let color = store.color(workstream: first.subject)
        let label = ExamRoad.dayLabel(l.date, l.papers) + ", " + ExamRoad.until(Days.between(today, l.date))
        // the lamp stands on the ground line; its button reaches up its light and a little below
        return Button { open(first) } label: { ExamLamp(color: color) }
            .buttonStyle(ExamRoadPress())
            .accessibilityLabel(label)
            .accessibilityIdentifier("road-exam")
    }
}

/// An exam on the road: a lamp with its light going up.
private struct ExamLamp: View {
    var color: Color

    var body: some View {
        ZStack(alignment: .bottom) {
            ExamBeam()
                .fill(LinearGradient(colors: [color.opacity(0.75), color.opacity(0)], startPoint: .bottom, endPoint: .top))
                .frame(width: 26, height: 40)
                .padding(.bottom, 15)
            Circle()
                .fill(RadialGradient(colors: [.white, .white, color], center: .center, startRadius: 0, endRadius: 7))
                .frame(width: 14, height: 14)
                .shadow(color: color.opacity(0.9), radius: 8)
                .padding(.bottom, 8)
        }
        // 60 high round y = air - 15: the lamp's middle (15 above the foot) is on the ground line
        .frame(width: 30, height: 60, alignment: .bottom)
        .contentShape(Rectangle())
    }
}

private struct ExamBeam: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.4, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.6, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The sky at first light behind the road (examroad.css and homesky.css, light and dark).
struct ExamSky: View {
    var wide: Bool

    /// under the calendar and a picked row
    static let ground = Theme.dynamic(light: "#30143A", dark: "#060C16")
    private static let high = Theme.dynamic(light: "#2C3778", dark: "#171D49")
    private static let middle = Theme.dynamic(light: "#6F4C8C", dark: "#4C3564")
    private static let low = Theme.dynamic(light: "#EE9A78", dark: "#B06A52")
    private static let glow = Theme.dynamic(light: "#FFC482", dark: "#FFB478")
    private static let deep = Theme.dynamic(light: "#3A2A5C", dark: "#1A1836")

    var body: some View {
        LinearGradient(stops: [.init(color: Self.high, location: 0), .init(color: Self.middle, location: 0.5), .init(color: Self.low, location: 0.86)],
                       startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .bottomTrailing) { light }
            .accessibilityHidden(true)
    }

    private var light: some View {
        EllipticalGradient(stops: [.init(color: Self.glow.opacity(0.85), location: 0), .init(color: Self.glow.opacity(0.28), location: 0.44),
                                   .init(color: Self.glow.opacity(0), location: 1)],
                           center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: wide ? 1400 : 800, height: wide ? 860 : 520)
            .offset(x: wide ? 240 : 200, y: wide ? 470 : 290)
            .allowsHitTesting(false)
    }

    /// The ground the road runs on, darker further down, with a thin line where the sky ends.
    static var floor: some View {
        LinearGradient(colors: [ground.opacity(0.52), deep], startPoint: .top, endPoint: .bottom)
            .frame(height: 190)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: 1) }
            .accessibilityHidden(true)
    }
}
