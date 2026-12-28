import NexusCore
import SwiftUI

/// The line of days on top of Tasks (Dec 23 2026, the laptop's TaskDays.tsx): every open task is a block in its subject's colour,
/// standing on the day it falls (its next planned day or its deadline, whichever comes first), taller for a longer estimate and hollow
/// without one. Late stands before today; what has no day stands apart, off the line. Pressing a part or a day keeps only its tasks in
/// the list below. An iPad shows the whole line; on an iPhone late, today and the seven days fill the width and the rest slides in.
struct TaskDays: View {
    /// every open task the filters keep
    let rows: [NexusTask]
    /// the tab's own tasks: the rest stand back
    let lit: Set<String>
    let today: String
    let spot: TaskSpot?
    let pick: (TaskSpot?) -> Void
    @Environment(NexusStore.self) private var store
    /// the width it has (0 until it is laid out)
    @State private var width: CGFloat = 0
    /// the columns and the rows of words grow with the text
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    private static let edge: CGFloat = 8

    /// each kind of column's width
    private struct Widths {
        var late: CGFloat, today: CGFloat, day: CGFloat, stretch: CGFloat, none: CGFloat
        /// everything is in view
        var whole: Bool
    }

    private var widths: Widths {
        let room: CGFloat = width - Self.edge * 2
        let all: CGFloat = 683 * unit
        if room >= all {
            let k: CGFloat = room / 683
            return Widths(late: 68 * k, today: 76 * k, day: 37 * k, stretch: 50 * k, none: 80 * k, whole: true)
        }
        // late, today and the week fill the width, with the edge of Later showing there is more
        let late: CGFloat = 50 * unit, now: CGFloat = 58 * unit
        let day: CGFloat = max(34 * unit, (width - Self.edge - late - now - 22) / 7)
        return Widths(late: late, today: now, day: day, stretch: 58 * unit, none: 76 * unit, whole: false)
    }

    private var high: CGFloat { widths.whole ? 46 : 38 }
    private var days: [TaskSpot] { (1...7).map { TaskSpot.day(Days.add(today, $0)) } }
    private var stretches: [TaskSpot] { TaskSpot.stretches.indices.map { TaskSpot.stretch($0) } }

    var body: some View {
        let at: [TaskSpot: [NexusTask]] = Dictionary(grouping: rows) { TaskSpot.of($0, today: today) }
        let w = widths
        let size = fit(at, w)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 0) {
                part(.late, at, w.late, size)
                part(.today, at, w.today, size)
                stretch(.ahead, days, at, w.day, size)
                stretch(.later, stretches, at, w.stretch, size)
                part(.none, at, w.none, size)
            }
            .padding(.horizontal, Self.edge).padding(.bottom, 4)
            .background(wash(late: !(at[.late] ?? []).isEmpty))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background(Kit.rests)
        .clipShape(RoundedRectangle(cornerRadius: Device.isPhone ? 0 : Kit.surfaceRadius, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The days ahead")
        .accessibilityIdentifier("task-days")
    }

    /// late's warmth, then today's green going out over the weeks
    private func wash(late: Bool) -> some View {
        let first: Color = late ? Theme.late.opacity(0.09) : Theme.accent.opacity(0.1)
        return LinearGradient(stops: [
            .init(color: first, location: 0),
            .init(color: Theme.accent.opacity(0.13), location: 0.2),
            .init(color: Theme.accent.opacity(0.05), location: 0.55),
            .init(color: Theme.accent.opacity(0), location: 0.82)
        ], startPoint: .leading, endPoint: .trailing)
    }

    // MARK: the blocks

    private func minutes(_ t: NexusTask) -> Int? { t.estHours.map { Int(($0 * 60).rounded()) }.flatMap { $0 > 0 ? $0 : nil } }

    private func columnWidth(_ s: TaskSpot, _ w: Widths) -> CGFloat {
        switch s {
        case .late: return w.late
        case .today: return w.today
        case .none: return w.none
        case .stretch: return w.stretch
        default: return w.day
        }
    }

    /// one size for the whole line, so two days can be compared
    private func fit(_ at: [TaskSpot: [NexusTask]], _ w: Widths) -> TaskBlocks {
        let columns: [(minutes: [Int?], width: Double)] = at.map { s, l in
            (minutes: l.map { minutes($0) }, width: Double(columnWidth(s, w) - 6))
        }
        return TaskBlocks.fit(columns, high: Double(high))
    }

    private func blocks(_ s: TaskSpot, _ l: [NexusTask], _ size: TaskBlocks, _ width: CGFloat) -> some View {
        let packed = size.pack(l.map { minutes($0) }, high: Double(high), most: size.piles(in: Double(width - 6)))
        let kept: Bool = spot?.holds(s) ?? true
        return HStack(alignment: .bottom, spacing: size.gap) {
            ForEach(Array(packed.piles.enumerated()), id: \.offset) { _, pile in
                VStack(spacing: size.gap) {
                    ForEach(pile.reversed(), id: \.self) { i in block(l[i], size, kept: kept) }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if packed.over > 0 {
                Text("+\(packed.over)").font(.nx(size: 11, .semibold)).foregroundStyle(Kit.ink)
                    .padding(.horizontal, 3).background(Kit.rests, in: Capsule()).fixedSize()
            }
        }
        .frame(height: high, alignment: .bottom)
    }

    private func block(_ t: NexusTask, _ size: TaskBlocks, kept: Bool) -> some View {
        let tone: Color = store.color(workstream: t.workstream)
        let est = minutes(t)
        let shape = RoundedRectangle(cornerRadius: size == .small ? 2 : 3.5, style: .continuous)
        return shape.fill(tone.opacity(est == nil ? 0.14 : 1))
            .overlay { if est == nil { shape.strokeBorder(tone, lineWidth: size == .small ? 1 : 1.5) } }
            .frame(width: size.width, height: size.height(est))
            .opacity(kept && lit.contains(t.id) ? 1 : 0.28)
    }

    // MARK: the parts and the days

    private func press(_ s: TaskSpot) { withAnimation(Kit.snap) { pick(spot == s ? nil : s) } }

    /// late, today and no day are one pile each: the figure and its blocks are one button
    private func part(_ s: TaskSpot, _ at: [TaskSpot: [NexusTask]], _ width: CGFloat, _ size: TaskBlocks) -> some View {
        let l = at[s] ?? []
        return Button { press(s) } label: {
            VStack(alignment: .leading, spacing: 0) {
                figure(s, l.count)
                load(widths.whole ? full(l) : short(l), leading: true).frame(maxWidth: .infinity, alignment: .leading)
                blocks(s, l, size, width).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
                ground(s)
                foot(partFoot(s), leading: true)
            }
            .frame(width: width)
            .background { lifted(spot == s) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(Said(name: s.name(today: today), count: said(l), on: spot == s, id: "days-\(Self.id(s))"))
        .disabled(l.isEmpty && spot != s)
    }

    /// the week ahead and later: a figure over its days, each a button of its own
    private func stretch(_ s: TaskSpot, _ places: [TaskSpot], _ at: [TaskSpot: [NexusTask]], _ width: CGFloat, _ size: TaskBlocks) -> some View {
        let l = places.flatMap { at[$0] ?? [] }
        return VStack(alignment: .leading, spacing: 0) {
            Button { press(s) } label: {
                figure(s, l.count).frame(maxWidth: .infinity, alignment: .leading)
                    // a whole finger tall: it reaches down over its days' hours, which are above the days' own middles
                    .padding(.bottom, 14 * unit).contentShape(Rectangle()).padding(.bottom, -14 * unit)
            }
            .buttonStyle(.plain)
            .modifier(Said(name: s.name(today: today), count: said(l), on: spot == s, id: "days-\(Self.id(s))"))
            .disabled(l.isEmpty && spot != s)
            .zIndex(1)
            HStack(alignment: .top, spacing: 0) {
                ForEach(places, id: \.self) { d in day(d, at[d] ?? [], width, size) }
            }
        }
        .frame(width: width * CGFloat(places.count))
        .background { lifted(spot == s) }
    }

    private func day(_ s: TaskSpot, _ l: [NexusTask], _ width: CGFloat, _ size: TaskBlocks) -> some View {
        Button { press(s) } label: {
            VStack(spacing: 0) {
                load(short(l), leading: false)
                blocks(s, l, size, width).frame(maxWidth: .infinity)
                ground(s)
                foot(dayFoot(s), leading: false)
            }
            .frame(width: width)
            .background { lifted(spot == s) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(Said(name: s.name(today: today), count: said(l), on: spot == s, id: "days-\(Self.id(s))"))
        .disabled(l.isEmpty && spot != s)
    }

    /// the pressed one stands on the page's own tone
    @ViewBuilder
    private func lifted(_ on: Bool) -> some View {
        if on {
            RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.page)
                .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line))
                .padding(.top, 2)
        }
    }

    private func figure(_ s: TaskSpot, _ n: Int) -> some View {
        let tone: Color = n == 0 ? Kit.faint : s == .late ? Theme.late : s == .today ? Theme.accent : Kit.ink
        let word: Color = s == .late || s == .today ? tone : Kit.muted
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(n)").font(.nx(size: widths.whole ? 20 : 18, .bold, display: true)).foregroundStyle(tone)
            Text(s.name(today: today)).font(.nx(size: widths.whole ? 14 : 12.5, .medium)).foregroundStyle(word)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.leading, 6).padding(.bottom, 2)
        .frame(height: 30 * unit, alignment: .bottomLeading)
    }

    private func load(_ words: String, leading: Bool) -> some View {
        Text(words.isEmpty ? " " : words).font(.nx(size: 11.5)).monospacedDigit().foregroundStyle(Kit.muted)
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.leading, leading ? 6 : 0)
            .frame(height: 16 * unit)
    }

    /// the ground the blocks stand on; dashed where there is no day
    @ViewBuilder
    private func ground(_ s: TaskSpot) -> some View {
        Group {
            switch s {
            case .late: Rectangle().fill(Theme.late.opacity(0.4))
            case .none: Dashes().stroke(Kit.faint.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])).padding(.leading, 6)
            case .stretch: Rectangle().fill(Kit.faint.opacity(0.35))
            default: Rectangle().fill(Theme.accent.opacity(0.5))
            }
        }
        .frame(height: 2)
        .padding(.top, 2)
    }

    private func foot(_ words: (String, String), leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: 0) {
            Text(words.0).font(.nx(size: 11.5, .medium)).foregroundStyle(leading ? Kit.muted : Kit.ink)
            Text(words.1).font(.nx(size: 11.5)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.leading, leading ? 6 : 0)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
        .frame(height: 31 * unit)
    }

    private func partFoot(_ s: TaskSpot) -> (String, String) {
        switch s {
        case .late: return ("before", "today")
        case .today: return (Days.shortDay(today), TaskSpot.dayMonth(today))
        default: return ("nothing", "set")
        }
    }

    private func dayFoot(_ s: TaskSpot) -> (String, String) {
        switch s {
        case .day(let d): return (Days.shortDay(d), "\(Int(d.suffix(2)) ?? 0)")
        case .stretch(let i):
            let k = TaskSpot.stretches[i]
            guard let to = k.to else { return ("After", TaskSpot.dayMonth(Days.add(today, k.from - 1))) }
            return (TaskSpot.dayMonth(Days.add(today, k.from)), "to \(TaskSpot.dayMonth(Days.add(today, to)))")
        default: return ("", "")
        }
    }

    // MARK: its words

    private func total(_ l: [NexusTask]) -> Int { l.reduce(0) { $0 + (minutes($1) ?? 0) } }
    private func full(_ l: [NexusTask]) -> String { let m = total(l); return m > 0 ? TimeWords.about(m) : "" }

    /// "2¾h": a day's column is too thin for "2h 45m"
    private func short(_ l: [NexusTask]) -> String {
        let m = total(l)
        guard m > 0 else { return "" }
        let quarters = max(1, (m + 7) / 15)
        if quarters < 4 { return "\(quarters * 15)m" }
        return "\(quarters / 4)" + ["", "¼", "½", "¾"][quarters % 4] + "h"
    }

    private func said(_ l: [NexusTask]) -> String {
        let time = full(l)
        return "\(l.count) task\(l.count == 1 ? "" : "s")" + (time.isEmpty ? "" : ", \(time)")
    }

    static func id(_ s: TaskSpot) -> String {
        switch s {
        case .late: return "late"
        case .today: return "today"
        case .ahead: return "ahead"
        case .later: return "later"
        case .none: return "none"
        case .day(let d): return "day-\(d)"
        case .stretch(let i): return "stretch-\(i)"
        }
    }

    /// a column as one element: its name, how many and how long, and whether it is pressed
    /// one element with its words; the `.disabled` stands after it, or an empty day is still said to be a button that works
    private struct Said: ViewModifier {
        let name: String
        let count: String
        let on: Bool
        let id: String

        func body(content: Content) -> some View {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(count)")
                .accessibilityHint(on ? "Shows every day again" : "Shows only these tasks")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier(id)
        }
    }

    private struct Dashes: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.midY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            }
        }
    }
}
