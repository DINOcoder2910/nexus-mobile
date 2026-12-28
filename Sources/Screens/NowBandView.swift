import SwiftUI
import NexusCore

/// Now and next on Today as one surface (the laptop's band, Dec 23 2026; which half stands where is NexusCore's NowBand): the class
/// that is on, just over or coming, and the next task with Start, the page's one green button. A line runs along the top, solid
/// through what is on, and the clock sits on it where the halves meet. Side by side where there is room, else what is now, then next.
struct NowBandView: View {
    @Environment(NexusStore.self) private var store
    let v: TodayPlan.Day
    /// the width it stands in
    let width: CGFloat

    var body: some View {
        let school = DayLibrary.shared.school
        let phase: NowBand.ClassPhase? = ClassCard.phase(school)
        let look = NowBand.look(lesson: phase, task: v.next != nil, taskStart: v.next.flatMap { TodayPlan.clock(v.time($0)) }, now: v.now)
        let clock: String? = look.clock ? TimeWords.clockAp(ClassCard.minutes(school?["now"]?.string) ?? v.now) : nil
        if !look.halves.isEmpty {
            Group {
                if width >= 560 { beside(look, clock) } else { stacked(look, clock) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("now-band")
        }
    }

    private func beside(_ look: NowBand.Look, _ clock: String?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(look.halves.enumerated()), id: \.offset) { _, h in
                half(h).padding(.top, clock == nil ? 0 : 4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background { wash(h) }.overlay(alignment: .top) { line(h) }
            }
        }
        // both halves as tall as the taller one's words
        .fixedSize(horizontal: false, vertical: true)
        .modifier(BandSurface())
        .overlay(alignment: .top) { if let clock { seam(clock) } }
    }

    private func stacked(_ look: NowBand.Look, _ clock: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(look.halves.enumerated()), id: \.offset) { i, h in
                half(h)
                    .padding(.top, i == 1 && clock != nil ? 6 : 0)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background { wash(h) }
                    .overlay(alignment: .top) { line(h) }
                    .overlay(alignment: .top) { if i == 1, let clock { seam(clock) } }
            }
        }
        .modifier(BandSurface())
    }

    @ViewBuilder
    private func half(_ h: NowBand.Half) -> some View {
        switch h.part {
        case .lesson: ClassCard(band: true, beside: v.next != nil)
        case .task: if let n = v.next { NextUpCard(task: n, v: v, band: true) }
        }
    }

    private func color(_ h: NowBand.Half) -> Color {
        if h.part == .task, let n = v.next { return store.color(n) }
        let s = DayLibrary.shared.school
        return store.color(workstream: ClassCard.lesson(s)?["ws"]?["id"]?.string)
    }

    /// the task's half in its subject's wash
    @ViewBuilder
    private func wash(_ h: NowBand.Half) -> some View {
        if h.part == .task { color(h).opacity(0.10) }
    }

    private func line(_ h: NowBand.Half) -> some View {
        Rectangle().fill(color(h).opacity(h.solid ? 1 : 0.35)).frame(height: 3)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// the clock, centred on the line where the halves meet
    private func seam(_ words: String) -> some View {
        Text(words).font(.nx(.caption, .semibold)).foregroundStyle(Kit.onAccent)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 2)
            .background(Theme.accent, in: Capsule())
            // no taller than the line it is centred on (an alignment guide was lost through the `if` around it: it hung over the words)
            .frame(height: 3)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The band's own surface: one tone, one radius, its halves cut to it.
private struct BandSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Kit.rests)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A half's first line: its words at the left, its buttons at the right, their names kept while they fit; under the words at the
/// largest text sizes.
struct BandHead<Words: View, Full: View, Short: View>: View {
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder var words: Words
    @ViewBuilder var full: Full
    @ViewBuilder var short: Short

    var body: some View {
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { words; HStack(spacing: 8) { short } }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) { words; Spacer(minLength: 8); full }
                HStack(alignment: .center, spacing: 8) { words; Spacer(minLength: 8); short }
                // (the iPhone's words wrap beside them; a half of the iPad's band is too narrow for that)
                if !Device.isPhone { VStack(alignment: .leading, spacing: 8) { words; short } }
            }
        }
    }
}

/// A band button's face: its mark, and its name while there is room; tall enough for a finger either way.
struct BandLabel: View {
    let title: String
    let icon: String
    let named: Bool

    var body: some View {
        Group {
            if named {
                Label(title, systemImage: icon).lineLimit(1).fixedSize()
            } else {
                Label(title, systemImage: icon).labelStyle(.iconOnly)
            }
        }
        // (a least width beside words would let a narrow band squeeze the button under them)
        .frame(minWidth: named ? nil : 18, minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: key dates

/// Today's key dates on one line, soonest first: each its name, the days left and its date over a thin line that fills as the day
/// comes (two weeks). It never wraps; what doesn't fit is a swipe away. The finals are one item, which opens Exams.
struct KeyDatesLine: View {
    @Environment(NexusStore.self) private var store
    let keys: [TodayPlan.KeyDate]
    let today: String
    var go: (Screen) -> Void

    var body: some View {
        let exam: JSONValue? = DayLibrary.shared.finals.first
        Group {
            if keys.isEmpty && exam == nil {
                Text("No key dates. Star a task with a deadline to count down to it here.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                    .frame(minHeight: 36, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .center, spacing: Device.isPhone ? 22 : 28) {
                        ForEach(keys, id: \.task.id) { k in date(k) }
                        if let exam { finals(exam) }
                    }
                }
                // the iPhone's line runs to the screen's edge, so a cut word says there is more
                .scrollClipDisabled(Device.isPhone)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-keys")
    }

    private func date(_ k: TodayPlan.KeyDate) -> some View {
        let color: Color = store.color(k.task)
        let day: String = Days.label(k.task.due ?? "")
        return Button { store.open(k.task) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "star.fill").font(.nx(.caption2)).foregroundStyle(Theme.key)
                Text(Self.short(k.task.text)).foregroundStyle(Kit.muted)
                left(k.days)
                // Today and Tomorrow say the day themselves
                if k.days != 0 && k.days != 1 { Text(day).font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
            .modifier(DateLine(color: color, gone: NowBand.gone(days: k.days)))
        }
        .buttonStyle(.plain)
        .contextMenu { TaskMenu(task: k.task, day: today) }
        .accessibilityLabel("\(k.task.text), \(Self.days(k.days)), \(day)")
        .accessibilityIdentifier("key-date")
    }

    private func finals(_ e: JSONValue) -> some View {
        let n: Int = e["days"]?.int ?? 0
        return Button { go(.exams) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "graduationcap").font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text("Finals").foregroundStyle(Kit.muted)
                left(n)
            }
            .modifier(DateLine(color: Theme.accent, gone: NowBand.gone(days: n)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Finals, \(Self.days(n))")
        .accessibilityHint("Opens Exams")
        .accessibilityIdentifier("today-keys-finals")
    }

    private func left(_ n: Int) -> some View {
        Text(Self.days(n)).font(.nx(.callout, .semibold))
            .foregroundStyle(n < 0 ? Theme.late : n <= 3 ? Theme.soon : Kit.ink)
    }

    static func days(_ n: Int) -> String {
        n < 0 ? "\(-n) day\(n == -1 ? "" : "s") late" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "\(n) days"
    }

    /// a long name is cut, so its days stay in sight
    static func short(_ s: String) -> String { s.count > 32 ? s.prefix(30).trimmingCharacters(in: .whitespaces) + "…" : s }
}

private struct DateLine: ViewModifier {
    let color: Color
    let gone: Double

    func body(content: Content) -> some View {
        content
            .font(.nx(.subheadline)).lineLimit(1).fixedSize()
            .padding(.vertical, 7)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Kit.selected)
                        Capsule().fill(color).frame(width: g.size.width * gone)
                    }
                }
                .frame(height: 2)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// The key dates in Today's bar (the laptop's KeyDates): as many as the width takes whole, three at most, the rest behind "+2". The
/// finals are one item, last, which opens Exams.
struct KeyDatesBar: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let keys: [TodayPlan.KeyDate]
    let today: String
    var go: (Screen) -> Void

    private struct One: Identifiable { let id: String, name: String, days: Int; let task: NexusTask? }
    private var all: [One] {
        let finals = DayLibrary.shared.finals.first.map { One(id: "finals", name: "Finals", days: $0["days"]?.int ?? 0, task: nil) }
        return keys.map { One(id: $0.task.id, name: $0.task.text, days: $0.days, task: $0.task) } + (finals.map { [$0] } ?? [])
    }

    var body: some View {
        let all = all
        Group {
            if all.isEmpty {
                Text("No key dates yet: star a task with a deadline").font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1)
            } else {
                ViewThatFits(in: .horizontal) {
                    if all.count > 2 { line(all, 3) }
                    if all.count > 1 { line(all, 2) }
                    line(all, 1)
                    line(all, 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-keys")
    }

    private func line(_ all: [One], _ n: Int) -> some View {
        let rest = Array(all.dropFirst(n))
        return HStack(spacing: 18) {
            ForEach(all.prefix(n)) { one($0) }
            if !rest.isEmpty {
                Menu {
                    ForEach(rest) { k in
                        Button { press(k) } label: { Label("\(k.name) · \(KeyDatesLine.days(k.days))", systemImage: k.task == nil ? "graduationcap" : "star") }
                    }
                } label: {
                    Text(n == 0 ? "\(rest.count) key date\(rest.count == 1 ? "" : "s")" : "+\(rest.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .frame(minWidth: 30, minHeight: 44).contentShape(Rectangle())
                }
                .fixedSize()
                .accessibilityLabel("\(rest.count) more key date\(rest.count == 1 ? "" : "s")")
                .accessibilityIdentifier("today-keys-more")
            }
        }
        .fixedSize()
    }

    private func press(_ k: One) { if let t = k.task { store.open(t) } else { go(.exams) } }

    private func one(_ k: One) -> some View {
        Button { press(k) } label: {
            HStack(spacing: 6) {
                Image(systemName: k.task == nil ? "graduationcap" : "star").font(.nx(.caption)).foregroundStyle(k.task == nil ? Kit.muted : Theme.key)
                Text(KeyDatesLine.short(k.name)).foregroundStyle(Kit.muted)
                Text(KeyDatesLine.days(k.days)).fontWeight(.semibold).foregroundStyle(k.days < 0 ? Theme.late : k.days <= 3 ? Theme.soon : Kit.ink)
            }
            .font(.nx(.subheadline)).lineLimit(1)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(HoldMenu(on: k.task != nil) { if let t = k.task { TaskMenu(task: t, day: today) } })
        .accessibilityLabel("\(k.name), \(KeyDatesLine.days(k.days))")
        .accessibilityIdentifier(k.task == nil ? "today-keys-finals" : "key-date")
    }
}

// MARK: since yesterday

/// What came in and what Claude changed since yesterday, as rows under the day (the laptop's Since yesterday; Home's What changed
/// reads the same answer). Three, each opening what it is about; the rest are on Home.
struct SinceYesterdayRows: View {
    @Environment(NexusStore.self) private var store
    /// under Also today, whose button names it
    var bare = false
    var go: (Screen) -> Void

    var body: some View {
        let lines: [WhatChanged.Line] = WhatChangedModel.shared.sinceYesterday
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if !bare { SectionHead(title: "Since yesterday", note: "\(lines.count) new").padding(.bottom, 8) }
                ForEach(lines.prefix(3)) { l in
                    Rectangle().fill(Kit.line).frame(height: 1)
                    row(l)
                }
                if lines.count > 3 {
                    Rectangle().fill(Kit.line).frame(height: 1)
                    Button { go(.home) } label: {
                        Text("\(lines.count - 3) more on Home").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("since-more")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("since-yesterday")
        }
    }

    private func row(_ l: WhatChanged.Line) -> some View {
        let who: Text = Text(l.who).font(.nx(.subheadline, .semibold))
        return Button { WhatChangedBlock.follow(l.to, store, go) } label: {
            (who + Text(l.text)).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("since-row")
    }
}
