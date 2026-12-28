import NexusCore
import SwiftUI
import UniformTypeIdentifiers

/// The minute Home's sky stands at: the device's clock, or the one a UI test holds (`-NexusTestHomeNow 21:15`).
enum HomeClock {
    static let held: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestHomeNow"), i + 1 < args.count else { return nil }
        return TodayPlan.clock(args[i + 1])
    }()

    static func minute(_ at: Date) -> Int {
        if let held { return held }
        let c = Calendar.current.dateComponents([.hour, .minute], from: at)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

/// The sky's colours by the hour, the laptop's own (nexus `desktop/src/screens/homesky.css`): `air` from the top to the horizon,
/// `words` on it, the sun and its glow, `ground` over the horizon's light and what it settles into (`floor`).
struct SkyColours {
    let air: [Color]
    let words: Color
    let sun: Color
    let glow: Color
    let ground: Color
    let groundShare: Double
    let floor: Color

    private init(_ air: [String], words: String, sun: String, glow: String, ground: String, share: Double, floor: String) {
        self.air = air.map(Self.color)
        self.words = Self.color(words)
        self.sun = Self.color(sun)
        self.glow = Self.color(glow)
        self.ground = Self.color(ground)
        self.groundShare = share
        self.floor = Self.color(floor)
    }

    private static func color(_ hex: String) -> Color { Color(uiColor: Theme.uiColor(hex)) }

    static func at(_ hour: HomeSky.Hour, dark: Bool) -> SkyColours { dark ? inDark(hour) : inLight(hour) }

    private static func inLight(_ hour: HomeSky.Hour) -> SkyColours {
        switch hour {
        case .night:
            return SkyColours(["#0A1030", "#1B2458", "#46407E"], words: "#F3F4FF", sun: "#F4F1E4", glow: "#BEC8FF", ground: "#080A22", share: 0.34, floor: "#0C1233")
        case .dawn:
            return SkyColours(["#3D4A8C", "#A8729F", "#FFC08F"], words: "#FFFFFF", sun: "#FFE9C2", glow: "#FFC482", ground: "#30143A", share: 0.52, floor: "#3A2A5C")
        case .morning:
            return SkyColours(["#BBDDFB", "#DFF0FE", "#FFF6E3"], words: "#14233A", sun: "#FFF9E6", glow: "#FFECAA", ground: "#FFFFFF", share: 0.5, floor: "#F1F8FF")
        case .noon:
            return SkyColours(["#8FC6F8", "#C4E2FC", "#EEF8FF"], words: "#14233A", sun: "#FFF9E6", glow: "#FFF6CD", ground: "#FFFFFF", share: 0.5, floor: "#F3FAFF")
        case .late:
            return SkyColours(["#A6C3EC", "#F1D3B8", "#FFB673"], words: "#1F2238", sun: "#FFF1CF", glow: "#FFD68C", ground: "#FFFFFF", share: 0.42, floor: "#FFF3E6")
        case .dusk:
            return SkyColours(["#252A62", "#7F477F", "#F5865F"], words: "#FFFFFF", sun: "#FFD9A0", glow: "#FF965A", ground: "#280E32", share: 0.52, floor: "#2A1F52")
        }
    }

    private static func inDark(_ hour: HomeSky.Hour) -> SkyColours {
        let words = "#F1F6FB", ground = "#060C16", sun = "#FFF0C4"
        switch hour {
        case .night:
            return SkyColours(["#060919", "#10173C", "#312D60"], words: words, sun: "#ECEAE0", glow: "#A0ACFF", ground: ground, share: 0.46, floor: "#080B1D")
        case .dawn:
            return SkyColours(["#1D2450", "#6A4670", "#C97F5C"], words: words, sun: sun, glow: "#FFB478", ground: ground, share: 0.46, floor: "#1A1836")
        case .morning:
            return SkyColours(["#0D2038", "#234A66", "#9A7A62"], words: words, sun: sun, glow: "#FFDE8C", ground: ground, share: 0.46, floor: "#0B1828")
        case .noon:
            return SkyColours(["#0C2C4A", "#1C5478", "#6B9AAA"], words: words, sun: sun, glow: "#FFDE8C", ground: ground, share: 0.46, floor: "#0A2036")
        case .late:
            return SkyColours(["#1B2B4C", "#6B4A60", "#BF7345"], words: words, sun: sun, glow: "#FFBE6E", ground: ground, share: 0.46, floor: "#1A1D33")
        case .dusk:
            return SkyColours(["#15183F", "#572F5C", "#B95A41"], words: words, sun: sun, glow: "#FF8C50", ground: ground, share: 0.46, floor: "#14132F")
        }
    }
}

/// Home's sky (Dec 22 2026, the laptop's `HomeSky.tsx`; its rules are NexusCore's HomeSky.swift): the day as one picture. The sky is
/// the hour's own, the sun or the moon stands where he is between the day's first and last hour, and what the day holds stands along
/// the ground at its time. A task with no time is a card under Any time today, in his order; dragged onto the line it gets that time
/// (Undo on the bar), dragged off it has none again. Nothing loops: it is drawn once a minute, and the sun glides to its place once.
struct HomeSkyView: View {
    /// the room the sky has
    let width: CGFloat
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.colorScheme) private var scheme
    @State private var eventSheet: EventSheet?

    var body: some View {
        TimelineView(.everyMinute) { tl in
            sky(HomeClock.minute(tl.date))
        }
        .eventSheet($eventSheet, store: cal)
    }

    private func sky(_ now: Int) -> some View {
        let hour = HomeSky.hour(now)
        let look = SkyDay(store: store, cal: cal, now: now)
        return SkyPicture(look: look, hour: hour, colours: SkyColours.at(hour, dark: scheme == .dark), width: width, go: go, open: open, show: { eventSheet = $0 })
            // a dark sky takes the dark theme's colours for what stands on it, whichever theme Nexus is in
            .environment(\.colorScheme, hour.dark ? .dark : scheme)
    }

    /// A thing on the ground pressed: the task, the event's sheet, a lesson's class, else the Calendar.
    private func open(_ item: HomeSky.Item, _ event: CalEvent?) {
        if let id = item.task {
            if let t = store.task(id) { store.open(t) }
        } else if let sheet = event?.sheet {
            eventSheet = sheet
        } else if let w = CaptureParse.eventWorkstream(item.title, in: store.snapshot) {
            go(.subject(w.id))
        } else {
            go(.calendar)
        }
    }
}

/// What the sky shows, worked out once a minute and when the day changes.
struct SkyDay {
    let today: String
    let now: Int
    let items: [HomeSky.Item]
    let events: [String: CalEvent]
    let span: ClosedRange<Int>
    let free: [NexusTask]
    let freeWords: String
    let sentence: [HomeSky.Bit]
    let line: HomeSky.Line?

    @MainActor init(store: NexusStore, cal: CalendarStore, now: Int) {
        let p = store.planning, day = store.today
        let spans = TodayEvents.spans(cal, day)
        let plan = TodayPlan.day(p, now: now, events: { d in TodayEvents.spans(cal, d).map { TodayPlan.Span($0.start, $0.end) } })
        let timed = spans.map { HomeSky.Event(id: $0.event.id, title: $0.event.title, start: $0.start, end: $0.end) }
        let items = HomeSky.items(events: timed, list: plan.list, done: plan.done, day: day)
        let free = HomeSky.anyTime(plan.list, day: day)
        let work: Int = free.reduce(0) { $0 + TodayPlan.minutes($1) }
        // a promise someone owes him stays theirs
        let due = p.due(on: day).filter { $0.waitingOn == nil }.count
        self.today = day
        self.now = now
        self.items = items
        self.events = Dictionary(spans.map { ("event-" + $0.event.id, $0.event) }, uniquingKeysWith: { a, _ in a })
        self.span = HomeSky.span(items)
        self.free = free
        self.freeWords = HomeSky.anyWords(count: free.count, minutes: work, free: plan.freeLeft)
        self.sentence = HomeSky.sentence(planned: plan.list.count, minutes: plan.estLeft, due: due, keys: DayLibrary.shared.keyDates(p).compactMap { t in t.due.map { Days.between(day, $0) } })
        self.line = HomeSky.line(items, first: free.first?.text, now: now)
    }
}

/// The picture itself: the words and the figures, the sun's way, the ground and the cards under it.
private struct SkyPicture: View {
    let look: SkyDay
    let hour: HomeSky.Hour
    let colours: SkyColours
    let width: CGFloat
    let go: (Screen) -> Void
    let open: (HomeSky.Item, CalEvent?) -> Void
    let show: (EventSheet) -> Void
    @Environment(NexusStore.self) private var store

    private var phone: Bool { width < 500 }
    private var inset: CGFloat { phone ? 18 : 30 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            up
            ground
        }
        .coordinateSpace(.named(SkyAir.card))
        .background(colours.air[2])
        .clipShape(RoundedRectangle(cornerRadius: phone ? 20 : 24, style: .continuous))
        // off the line: a task with a time has none again
        .dropDestination(for: String.self) { ids, _ in takeOff(ids) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-sky")
    }

    private var up: some View {
        // where the buttons stand under the words, the sun keeps clear of them
        VStack(alignment: .leading, spacing: phone ? 24 : width >= 820 ? 12 : 26) {
            SkyTop(look: look, colours: colours, width: width, go: go)
            SkyAir(at: HomeSky.place(look.now, in: look.span), night: hour == .night, colours: colours, reach: phone ? 230 : 400)
                .frame(height: phone ? 90 : 96)
                .zIndex(-1)
        }
        .padding(.horizontal, inset)
        .padding(.top, phone ? 18 : 26)
        .background { SkyBack(colours: colours, stars: hour == .night) }
    }

    private var ground: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkyLine(look: look, colours: colours, narrow: phone, open: open, show: show, drop: give)
            if !look.free.isEmpty {
                Rectangle().fill(colours.words.opacity(0.14)).frame(height: 1)
                SkyAnyTime(look: look, colours: colours, phone: phone, go: go)
            }
        }
        .padding(.horizontal, inset)
        .background(alignment: .top) { SkyGround(colours: colours) }
        .overlay(alignment: .top) { Rectangle().fill(colours.words.opacity(0.22)).frame(height: 1).allowsHitTesting(false) }
    }

    /// Dropped on the line: that time today, the store's own Undo on the bar.
    private func give(_ id: String, _ minute: Int) {
        guard let t = store.task(id), store.canEdit(t) else { return }
        let time = TimeWords.hm(minute)
        guard t.time(on: look.today) != time else { return }
        let mine = t.plannedDays.contains(look.today) || look.free.contains { $0.id == id }
        withAnimation(Kit.spring) {
            if mine { store.setTime(t, on: look.today, time) } else { store.planToday(t, at: time) }
        }
    }

    private func takeOff(_ ids: [String]) -> Bool {
        guard let id = ids.first, let t = store.task(id), store.canEdit(t), t.time(on: look.today) != nil else { return false }
        withAnimation(Kit.spring) { store.setTime(t, on: look.today, nil) }
        return true
    }
}

// MARK: the air (the evening shutdown and the weekly review draw theirs with it too: DoneSky.swift)

struct SkyBack: View {
    let colours: SkyColours
    let stars: Bool

    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: colours.air[0], location: 0), .init(color: colours.air[1], location: 0.6), .init(color: colours.air[2], location: 1)],
                           startPoint: .top, endPoint: .bottom)
            if stars { SkyStars() }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct SkyGround: View {
    let colours: SkyColours

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [colours.ground.opacity(colours.groundShare), colours.floor], startPoint: .top, endPoint: .bottom).frame(height: 190)
            colours.floor
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A few stars at night, always the same ones, fading towards the horizon.
private struct SkyStars: View {
    private static let tile = CGSize(width: 397, height: 211)
    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, light: Double)] = [
        (24, 38, 1.2, 1), (118, 92, 1, 0.8), (205, 24, 1.4, 1), (262, 140, 1, 0.6), (338, 66, 1, 0.7), (74, 170, 1.2, 0.6),
    ]

    var body: some View {
        Canvas { ctx, size in
            var top: CGFloat = 0
            while top < size.height {
                var left: CGFloat = 0
                while left < size.width {
                    for s in Self.stars {
                        let fade = Double(max(0, 1 - (top + s.y) / max(1, size.height)))
                        let dot = CGRect(x: left + s.x, y: top + s.y, width: s.r * 1.6, height: s.r * 1.6)
                        ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(s.light * fade * 0.8)))
                    }
                    left += Self.tile.width
                }
                top += Self.tile.height
            }
        }
    }
}

/// The day's way over the sky, from the horizon up and down again: `to` 0.4 is what has been of it by then.
struct SkyWay: Shape {
    var to: Double = 1

    func path(in r: CGRect) -> Path {
        let t = CGFloat(min(1, max(0, to)))
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        // the first `t` of the curve (0, h) (w/2, -h) (w, h), as a curve of its own
        let end = Self.point(t, in: r)
        let control = CGPoint(x: r.minX + r.width * t / 2, y: r.maxY - 2 * r.height * t)
        p.addQuadCurve(to: end, control: control)
        return p
    }

    static func point(_ t: CGFloat, in r: CGRect) -> CGPoint {
        let p = DoneStars.onPath(Double(t))
        return CGPoint(x: r.minX + r.width * CGFloat(p.x), y: r.minY + r.height * CGFloat(p.y))
    }
}

/// The way and the sun on it (at night the moon). It glides to its place once, when Home opens; not with Reduce Motion.
struct SkyAir: View {
    let at: Double
    let night: Bool
    let colours: SkyColours
    /// how far its glow goes
    let reach: CGFloat
    /// how wide the sun is; nil leaves it out (a day of the week that isn't today)
    var orb: CGFloat? = 34
    var line: CGFloat = 2
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var risen = false
    /// the coordinate space of the card a sky is on, which its glow ends at
    static let card = "sky-card"

    var body: some View {
        GeometryReader { g in
            let p = SkyWay.point(CGFloat(at), in: CGRect(origin: .zero, size: g.size))
            ZStack {
                if orb != nil { glow(p, over: g.bounds(of: .named(Self.card))).opacity(risen ? 1 : 0) }
                SkyWay().stroke(colours.words.opacity(0.38), style: StrokeStyle(lineWidth: line, lineCap: .round, dash: [0.1, 4 * line]))
                SkyWay(to: at).stroke(colours.words.opacity(0.7), style: StrokeStyle(lineWidth: line, lineCap: .round))
                if let orb { sun(orb).position(p).offset(slide).opacity(risen ? 1 : 0) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !risen else { return }
            if still { risen = true } else { withAnimation(.easeOut(duration: 0.7)) { risen = true } }
        }
    }

    private var slide: CGSize { risen ? .zero : CGSize(width: -46, height: 26) }

    /// The light round the sun, no larger than the card. As a circle of its own size it went on past the card, unseen (the card clips it)
    /// but in the way: on the iPad what stood under the sky couldn't be found by touch, by VoiceOver or a test.
    private func glow(_ p: CGPoint, over card: CGRect?) -> some View {
        let r: CGRect = card ?? CGRect(x: p.x - reach, y: p.y - reach, width: reach * 2, height: reach * 2)
        let mid = UnitPoint(x: (p.x - r.minX) / max(1, r.width), y: (p.y - r.minY) / max(1, r.height))
        let light: Double = night ? 0.6 : 1
        let stops: [Gradient.Stop] = [
            .init(color: colours.glow.opacity(0.62 * light), location: 0),
            .init(color: colours.glow.opacity(0.2 * light), location: 0.4),
            .init(color: colours.glow.opacity(0), location: 1),
        ]
        return Rectangle()
            .fill(RadialGradient(stops: stops, center: mid, startRadius: 0, endRadius: reach))
            .frame(width: r.width, height: r.height)
            .position(x: r.midX, y: r.midY)
    }

    private func sun(_ wide: CGFloat) -> some View {
        let shade: [Color] = night ? [.white, colours.sun, Color(uiColor: Theme.uiColor("#C9CBE0"))] : [.white, colours.sun, colours.sun]
        return Circle()
            .fill(RadialGradient(colors: shade, center: UnitPoint(x: 0.4, y: 0.36), startRadius: 0, endRadius: wide * 24 / 34))
            .frame(width: wide, height: wide)
            .background { Circle().fill(colours.glow.opacity(0.35)).padding(-wide * 6 / 34) }
            .shadow(color: colours.glow.opacity(0.75), radius: wide * 16 / 34)
    }
}

// MARK: the words

/// The date, the greeting, the sentence and what is next at the left; where things stand and the buttons at the right, or under
/// them where the sky is narrow.
private struct SkyTop: View {
    let look: SkyDay
    let colours: SkyColours
    let width: CGFloat
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal

    private var phone: Bool { width < 500 }
    private var beside: Bool { width >= 820 }

    private struct Figure: Identifiable {
        let id: String
        let n: Int
        let label: String
        let to: Screen
    }

    var body: some View {
        if beside {
            HStack(alignment: .top, spacing: 28) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 14) {
                    figureRow.padding(.trailing, -10)
                    buttons
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                words
                figureRow.padding(.leading, -10)
                buttons
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: phone ? 3 : 4) {
            Text(HomeView.kicker(look.today)).font(.nx(.subheadline, .medium)).foregroundStyle(colours.words.opacity(0.78))
            Text(HomeSky.greeting(look.now))
                .font(.nx(size: phone ? 30 : beside ? 42 : 36, .bold, display: true, relativeTo: .largeTitle))
                .foregroundStyle(colours.words)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home-greeting")
            sentence
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home-sum")
            if let l = look.line { next(l) }
        }
    }

    private var sentence: Text {
        var out = Text("")
        for b in look.sentence {
            let bit: Text = Text(b.text).font(.nx(phone ? .subheadline : .body, b.bold ? .semibold : .regular))
                .foregroundColor(colours.words.opacity(b.bold ? 1 : 0.84))
            out = out + bit
        }
        return out
    }

    private func next(_ l: HomeSky.Line) -> some View {
        let quiet: Color = colours.words.opacity(0.84)
        let name: Text = Text(l.name).font(.nx(.subheadline, .semibold)).foregroundColor(colours.words)
        let before: Text = Text(l.before).foregroundColor(quiet)
        let after: Text = Text(l.after).foregroundColor(quiet)
        return (before + name + after)
            .font(.nx(.subheadline))
            .lineLimit(phone ? 2 : 1)
            .accessibilityIdentifier("home-sky-next")
    }

    // MARK: where things stand

    /// A figure at 0 says nothing: only the ones with something in them, as on the laptop. The iPhone has room for three.
    private var figures: [Figure] {
        let p = store.planning
        let apps: Int = DayLibrary.shared.home?["apps"]?["count"]?.int ?? 0
        var all = [
            Figure(id: "slipped", n: p.slipped.count, label: "slipped", to: .today),
            Figure(id: "waiting", n: p.tasks(.waiting).count, label: "waiting on", to: .tasks),
        ]
        if !phone { all.append(Figure(id: "applications", n: apps, label: "applications", to: .applications)) }
        all.append(Figure(id: "open", n: p.open.count, label: p.open.count == 1 ? "open task" : "open tasks", to: .tasks))
        return all.filter { $0.n > 0 }
    }

    private var figureRow: some View {
        HStack(alignment: .top, spacing: 2) {
            ForEach(figures) { f in
                Button { go(f.to) } label: {
                    VStack(alignment: beside ? .trailing : .leading, spacing: 0) {
                        Text("\(f.n)").font(.nx(size: phone ? 24 : 28, .semibold, display: true, relativeTo: .title)).monospacedDigit()
                        Text(f.label).font(.nx(.footnote)).lineLimit(1)
                    }
                    .foregroundStyle(colours.words)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(f.n) \(f.label)")
                .accessibilityIdentifier("home-fig-\(f.id)")
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Open Today") { go(.today) }
                .buttonStyle(KitButtonStyle(kind: .primary))
                .accessibilityIdentifier("home-open-today")
            planButton
            if !phone {
                Button("Plan the week") { go(.planner) }
                    .buttonStyle(KitButtonStyle(kind: .plain))
                    .background(colours.ground.opacity(0.55), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("home-plan-week")
            }
        }
        .lineLimit(1)
    }

    /// Plan with Claude (PlanWithClaude.swift): what it did shows under the sky.
    private var planButton: some View {
        let plan = PlanWithClaude.shared
        return Button { plan.start(store, calendar: cal) } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(plan.running ? "Planning…" : "Plan with Claude")
            }
        }
        .buttonStyle(KitButtonStyle(kind: .claude))
        .disabled(plan.running || !store.snapshot.isDataFolder || store.snapshot.readOnlyReason != nil)
        .accessibilityIdentifier("plan-with-claude")
    }
}

// MARK: the ground

/// The day's hours, with what it holds standing on them, each a bar as long as it takes.
private struct SkyLine: View {
    let look: SkyDay
    let colours: SkyColours
    let narrow: Bool
    let open: (HomeSky.Item, CalEvent?) -> Void
    let show: (EventSheet) -> Void
    let drop: (String, Int) -> Void
    @Environment(NexusStore.self) private var store
    /// where a task held over the line would go
    @State private var dropAt: Int?

    /// An item with its place and what it has room to say.
    private struct Placed: Identifiable {
        let item: HomeSky.Item
        /// its name, cut at a word where the whole one doesn't fit
        let name: String
        let x: CGFloat
        let room: CGFloat
        let bar: CGFloat
        let words: HomeSky.Words
        let time: String
        var id: String { item.id }
    }

    private var height: CGFloat { look.items.contains { $0.row == 1 } ? 108 : 74 }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                if dropAt != nil { colours.words.opacity(0.07) }
                marks(g.size.width)
                if look.items.isEmpty { nothing } else { nowLine(g.size.width) }
                ForEach(placed(g.size.width)) { p in item(p) }
                if let m = dropAt { bubble(m, g.size.width) }
            }
            .frame(width: g.size.width, height: height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onDrop(of: [.plainText, .utf8PlainText, .text], delegate: SkyDrop(at: $dropAt, width: g.size.width, span: look.span, drop: drop))
        }
        .frame(height: height)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-sky-day")
    }

    private func x(_ m: Int, _ width: CGFloat) -> CGFloat { width * CGFloat(HomeSky.place(m, in: look.span)) }

    private func marks(_ width: CGFloat) -> some View {
        ForEach(HomeSky.marks(look.span, narrow: narrow), id: \.self) { m in
            Text(HomeSky.clock(m)).font(.nx(size: 11.5)).foregroundStyle(colours.words.opacity(0.72))
                .fixedSize()
                .position(x: x(m, width), y: height - 15)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func nowLine(_ width: CGFloat) -> some View {
        LinearGradient(colors: [colours.glow, colours.glow.opacity(0)], startPoint: .top, endPoint: .bottom)
            .frame(width: 2, height: height)
            .offset(x: x(look.now, width) - 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var nothing: some View {
        Text(HomeSky.nothing(free: look.free.count))
            .font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.8))
            .lineLimit(2)
            .padding(.top, 14)
            .accessibilityIdentifier("home-sky-none")
    }

    private func placed(_ width: CGFloat) -> [Placed] {
        let bold = UIFont.nx(UIFontMetrics.default.scaledValue(for: 13), .medium)
        let light = UIFont.nx(UIFontMetrics.default.scaledValue(for: 12))
        let perMinute: CGFloat = width / CGFloat(max(1, look.span.upperBound - look.span.lowerBound))
        return look.items.indices.map { i in
            let it = look.items[i]
            let time: String = it.on(look.now) ? "until " + HomeSky.clock(it.to) : HomeSky.clock(it.from)
            let room: CGFloat = CGFloat(HomeSky.room(i, look.items, in: look.span)) * perMinute
            let bar: CGFloat = CGFloat(min(it.to, look.span.upperBound) - it.from) * perMinute
            let wide: (String) -> Double = { Double(($0 as NSString).size(withAttributes: [.font: bold]).width) + 1 }
            let name: String = HomeSky.short(it.title, room: Double(room - 6), wide: wide)
            let timeWide: CGFloat = (time as NSString).size(withAttributes: [.font: light]).width + 1
            // 6 points of air before the next one's name
            let words = HomeSky.words(room: Double(room - 6), name: wide(name), time: Double(timeWide))
            return Placed(item: it, name: name, x: x(it.from, width), room: room, bar: bar, words: words, time: time)
        }
    }

    @ViewBuilder
    private func item(_ p: Placed) -> some View {
        let event: CalEvent? = look.events[p.item.id]
        let task: NexusTask? = p.item.task.flatMap { store.task($0) }
        let color: Color = event?.color ?? task.map { store.color($0) } ?? Theme.accent
        let shown = SkyItem(title: p.name, time: p.time, words: p.words, color: color, bar: p.bar, room: p.room,
                            on: p.item.on(look.now), past: p.item.past(look.now), second: p.item.row == 1)
            .onTapGesture { open(p.item, event) }
        Group {
            if let task, !p.item.done {
                shown
                    .contextMenu { TaskMenu(task: task, day: look.today, hours: TaskMenu.hours(from: look.now)) }
                    .draggable(task.id) { SkyDragged(title: task.text, color: color) }
            } else if let event {
                shown.contextMenu { EventMenu(event: event, show: show) }
            } else {
                shown
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.item.title), \(HomeSky.clock(p.item.from)) to \(HomeSky.clock(p.item.to))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(p.item, event) }
        .accessibilityIdentifier("home-sky-item")
        .offset(x: p.x, y: p.item.row == 1 ? 38 : 0)
    }

    private func bubble(_ m: Int, _ width: CGFloat) -> some View {
        let at: CGFloat = x(m, width)
        let middle: CGFloat = min(max(at, 24), width - 24)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(colours.words).frame(width: 2, height: 34).offset(x: at - 1, y: -6)
            Text(HomeSky.clock(m)).font(.nx(size: 12.5, .semibold)).foregroundStyle(colours.air[1])
                .fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(colours.words, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .position(x: middle, y: -18)
                .accessibilityIdentifier("home-sky-drop")
        }
        .allowsHitTesting(false)
    }
}

/// A bar in its colour along the ground, with its name and time under it where they fit.
private struct SkyItem: View {
    let title: String
    let time: String
    let words: HomeSky.Words
    let color: Color
    let bar: CGFloat
    let room: CGFloat
    let on: Bool
    let past: Bool
    let second: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            length
            if words != .none {
                HStack(spacing: 7) {
                    Text(title).font(.nx(size: 13, .medium)).lineLimit(1)
                    if words == .nameAndTime { Text(time).font(.nx(size: 12)).opacity(0.8).fixedSize() }
                }
                .foregroundStyle(Kit.ink)
                .padding(.top, 11)
                .frame(maxWidth: max(0, room - 6), alignment: .leading)
            }
        }
        // a short one still has room for a finger
        .frame(width: max(24, room), height: 36, alignment: .topLeading)
        .opacity(past ? 0.6 : 1)
        .contentShape(Rectangle())
    }

    private var length: some View {
        let round: CGFloat = second ? 3 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: round, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: round)
        return shape.fill(color)
            .frame(width: max(6, bar - 3), height: on ? 7 : 5)
            .shadow(color: on ? color.opacity(0.8) : .clear, radius: on ? 9 : 0)
    }
}

/// What the finger carries.
private struct SkyDragged: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 7) { SubjectDot(color: color); Text(title).font(.nx(.subheadline, .medium)) }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A task held over the line: the quarter hour under the finger, and the task's id when it is let go (as Today's day card).
private struct SkyDrop: DropDelegate {
    @Binding var at: Int?
    let width: CGFloat
    let span: ClosedRange<Int>
    let drop: (String, Int) -> Void

    private func minute(_ info: DropInfo) -> Int { HomeSky.minute(x: Double(info.location.x), width: Double(width), in: span) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let m = minute(info)
        if at != m { at = m }
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { at = nil }
    func performDrop(info: DropInfo) -> Bool {
        let m = minute(info)
        at = nil
        guard let p = info.itemProviders(for: [.plainText, .utf8PlainText, .text]).first else { return false }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String else { return }
            DispatchQueue.main.async { drop(s, m) }
        }
        return true
    }
}

// MARK: any time today

/// The day's tasks with no time, in his order: the one task row (TaskRow.swift), as cards on the iPad and rows on the iPhone.
private struct SkyAnyTime: View {
    let look: SkyDay
    let colours: SkyColours
    let phone: Bool
    let go: (Screen) -> Void

    private var most: Int { phone ? 5 : 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: phone ? 6 : 10) {
            head
            if phone { rows } else { cards }
            if look.free.count > most {
                Button("\(look.free.count - most) more in Today") { go(.today) }
                    .font(.nx(.footnote, .medium))
                    .foregroundStyle(colours.words.opacity(0.84))
                    .buttonStyle(.plain)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("home-any-more")
            }
        }
        .padding(.top, 14)
        .padding(.bottom, phone ? 14 : 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-sky-any")
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Any time today").font(.nx(.subheadline, .semibold)).foregroundStyle(colours.words).fixedSize()
            Text(look.freeWords).font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.85)
                .layoutPriority(1)
            if !phone {
                ViewThatFits(in: .horizontal) {
                    Text("Drag one onto the line to give it a time").font(.nx(.footnote)).foregroundStyle(colours.words.opacity(0.6)).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var cards: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
            ForEach(look.free.prefix(most)) { t in row(t, .card) }
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(look.free.prefix(most).enumerated()), id: \.element.id) { i, t in
                if i > 0 { Rectangle().fill(colours.words.opacity(0.1)).frame(height: 1).padding(.leading, 31) }
                row(t, .row).padding(.vertical, 2)
            }
        }
    }

    private func row(_ t: NexusTask, _ size: TaskRow.Size) -> some View {
        TaskRow(task: t, day: look.today, showTime: false, size: size, testId: "home-any", hours: TaskMenu.hours(from: look.now))
    }
}
