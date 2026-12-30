import NexusCore
import SwiftUI

/// Twelve weeks: a line a habit on one calendar, the same day in the same place on every line, then how many in a row and the best
/// (its strength is with the open habit). A name opens the habit, and the open one's line is marked. Where
/// there is room the name and the numbers stand beside the strip; else over it, and in a phone's width six weeks fill the line and
/// the six before are a swipe (or ‹) away, all habits together, so a day stays wide enough to read. A tap on a day says it.
struct HabitsHistory: View {
    let board: HabitBoard.Board
    let width: CGFloat
    /// the open habit
    let open: String?
    let acts: HabitActs
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    /// the six weeks shown (the later ones first); nil until it was swiped
    @State private var page: Int?
    @Environment(\.horizontalSizeClass) private var across
    private var named: Bool { Device.isPhone && across == .compact }
    /// the day tapped, "<habit> <date>"
    @State private var picked: String?

    private var shape: HabitWeeks.Shape { HabitWeeks.shape(width: Double(width), bigText: type.isAccessibilitySize) }
    private var at: Int { min(page ?? shape.pages - 1, shape.pages - 1) }

    var body: some View {
        let s = shape
        VStack(alignment: .leading, spacing: 12) {
            head(s)
            if s.table {
                table
            } else if s.pages == 1 {
                stacked(HabitWeeks.mondays(today: board.today), latest: true)
            } else {
                paged(s)
            }
            FlowRow(spacing: 14) { HabitKey.items }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habit-history")
    }

    // MARK: the head

    private func head(_ s: HabitWeeks.Shape) -> some View {
        HStack(spacing: 0) {
            title
            Spacer(minLength: 0)
            if s.pages > 1 {
                turn("chevron.left", "The six weeks before", "habit-weeks-earlier", to: at - 1)
                turn("chevron.right", "The latest six weeks", "habit-weeks-later", to: at + 1)
            }
        }
    }

    /// A habit's name, which opens it.
    private func name(_ h: HabitBoard.Habit, _ font: Font, id: String) -> some View {
        Button { acts.change(h) } label: {
            Text(h.name).font(font).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(h.id == open ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// The open habit's line, a little wider than its words.
    @ViewBuilder private func mark(_ h: HabitBoard.Habit) -> some View {
        if h.id == open {
            RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.accentWash).padding(.horizontal, -8)
        }
    }

    private var title: some View {
        // (on the iPhone the fold over it says it: HabitsView)
        Text(named ? "" : "Twelve weeks").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).accessibilityHidden(named)
    }

    private func turn(_ sign: String, _ words: String, _ id: String, to: Int) -> some View {
        let there: Bool = to >= 0 && to < shape.pages
        return Button { withAnimation(still ? nil : Kit.spring) { page = to } } label: {
            Image(systemName: sign).font(.nx(.callout, .semibold)).foregroundStyle(there ? Kit.ink : Kit.faint)
                .frame(width: 40, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!there)
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    // MARK: names and numbers beside the strip

    private static let nameWidth: CGFloat = 148
    private static let numberWidths: [CGFloat] = [78, 74]
    private static let between: CGFloat = 14

    private var tableStrip: CGFloat {
        width - Self.nameWidth - Self.numberWidths.reduce(0, +) - Self.between * 3
    }

    private var table: some View {
        let weeks: [String] = HabitWeeks.mondays(today: board.today)
        return VStack(spacing: 0) {
            HStack(spacing: Self.between) {
                Color.clear.frame(width: Self.nameWidth, height: 1)
                HabitMonths(weeks: weeks, width: tableStrip)
                number("In a row", 0)
                number("Best", 1)
            }
            .font(.nx(.caption)).foregroundStyle(Kit.faint)
            .frame(minHeight: 26)
            .accessibilityHidden(true)
            ForEach(board.habits) { h in tableRow(h, weeks) }
        }
    }

    private func tableRow(_ h: HabitBoard.Habit, _ weeks: [String]) -> some View {
        let cells = HabitWeeks.cells(h, weeks: weeks, today: board.today)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Self.between) {
                name(h, .nx(.subheadline, .medium), id: "habit-weeks-name-\(h.id)")
                    .frame(width: Self.nameWidth, alignment: .leading)
                strip(h, cells, tableStrip, id: "habit-grid-\(h.id)")
                number(HabitBoard.streakWords(h), 0).font(.nx(.subheadline, h.streak > 0 ? .semibold : .regular)).foregroundStyle(h.streak > 0 ? Kit.ink : Kit.muted)
                    .accessibilityLabel("In a row \(HabitBoard.streakWords(h))")
                    .accessibilityIdentifier("habit-streak-\(h.id)")
                number(HabitBoard.bestWords(h), 1).foregroundStyle(Kit.muted)
                    .accessibilityLabel("Best \(HabitBoard.bestWords(h))")
            }
            .font(.nx(.subheadline))
            .frame(minHeight: space.row - 8)
            said(h, cells).padding(.leading, Self.nameWidth + Self.between)
        }
        .background { mark(h) }
        .contentShape(Rectangle())
        .contextMenu { HabitMenu(h: h, acts: acts) }
    }

    private func number(_ words: String, _ i: Int) -> some View {
        Text(words).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: Self.numberWidths[i], alignment: .trailing)
    }

    // MARK: names and numbers over the strip

    private func paged(_ s: HabitWeeks.Shape) -> some View {
        let weeks: [String] = HabitWeeks.mondays(today: board.today)
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<s.pages, id: \.self) { p in
                    stacked(Array(weeks[(p * s.perPage)..<((p + 1) * s.perPage)]), latest: p == s.pages - 1)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .defaultScrollAnchor(.trailing)
        .scrollIndicators(.hidden)
        .frame(width: width)
        .accessibilityIdentifier("habit-weeks-pages")
    }

    private func stacked(_ weeks: [String], latest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HabitMonths(weeks: weeks, width: width).font(.nx(.caption)).foregroundStyle(Kit.faint).frame(minHeight: 24)
                .accessibilityHidden(true)
            ForEach(board.habits) { h in
                Rectangle().fill(Kit.line).frame(height: 1)
                stackedRow(h, HabitWeeks.cells(h, weeks: weeks, today: board.today), latest: latest)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private func stackedRow(_ h: HabitBoard.Habit, _ cells: [HabitWeeks.Cell], latest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                name(h, .nx(.callout, .semibold), id: latest ? "habit-weeks-name-\(h.id)" : "habit-weeks-name-earlier-\(h.id)")
                numbers(h).font(.nx(.caption)).foregroundStyle(Kit.muted).monospacedDigit()
                    .accessibilityIdentifier(latest ? "habit-streak-\(h.id)" : "habit-streak-earlier-\(h.id)")
            }
            .fixedSize(horizontal: false, vertical: true)
            // the same words stand on both pages: said once
            .accessibilityHidden(!latest)
            strip(h, cells, width, id: latest ? "habit-grid-\(h.id)" : "habit-grid-earlier-\(h.id)")
            said(h, cells)
        }
        .padding(.vertical, 10)
        .background { mark(h) }
        .contentShape(Rectangle())
        .contextMenu { HabitMenu(h: h, acts: acts) }
    }

    private func numbers(_ h: HabitBoard.Habit) -> Text {
        let streak: Text = Text(HabitBoard.streakWords(h)).font(.nx(.caption, h.streak > 0 ? .semibold : .regular)).foregroundStyle(h.streak > 0 ? Kit.ink : Kit.muted)
        return Text("In a row ") + streak + Text("  ·  Best \(HabitBoard.bestWords(h))")
    }

    // MARK: the strip

    private func strip(_ h: HabitBoard.Habit, _ cells: [HabitWeeks.Cell], _ wide: CGFloat, id: String) -> some View {
        let on: Int? = cells.firstIndex { "\(h.id) \($0.date)" == picked }
        return HabitStrip(cells: cells, picked: on)
            .frame(width: wide, height: 24)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                guard let i = HabitWeeks.hit(Double(p.x), width: Double(wide), weeks: cells.count / 7) else { return }
                let key: String = "\(h.id) \(cells[i].date)"
                withAnimation(still ? nil : Kit.snap) { picked = picked == key || cells[i].mark == .ahead ? nil : key }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(h.name): \(HabitWeeks.said(cells))")
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func said(_ h: HabitBoard.Habit, _ cells: [HabitWeeks.Cell]) -> some View {
        if let c = cells.first(where: { "\(h.id) \($0.date)" == picked }) {
            Text(c.words).font(.nx(.caption, .medium)).foregroundStyle(Kit.ink).padding(.bottom, 6)
                .accessibilityIdentifier("habit-day-words")
        }
    }
}

/// The months over a strip, each over the first week that begins in it.
struct HabitMonths: View {
    let weeks: [String]
    let width: CGFloat

    var body: some View {
        let names: [String] = HabitWeeks.months(weeks)
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: 1)
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                if !name.isEmpty {
                    Text(name).fixedSize().offset(x: CGFloat(HabitWeeks.place(i * 7, width: Double(width), weeks: weeks.count).x))
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

/// A habit's days drawn: kept filled, missed grey, a rest day outlined, a dot where nothing was due, a thin line before it began.
struct HabitStrip: View {
    let cells: [HabitWeeks.Cell]
    var picked: Int?

    var body: some View {
        Canvas { ctx, size in
            let weeks: Int = max(1, cells.count / 7)
            for (i, c) in cells.enumerated() {
                let p = HabitWeeks.place(i, width: Double(size.width), weeks: weeks)
                let box = CGRect(x: CGFloat(p.x), y: 2, width: CGFloat(p.width), height: size.height - 4)
                Self.draw(c.mark, in: box, ctx)
                if i == picked {
                    ctx.stroke(Path(roundedRect: box.insetBy(dx: -1.5, dy: -1.5), cornerRadius: 4), with: .color(Kit.ink), lineWidth: 1.5)
                }
            }
        }
    }

    static func draw(_ mark: HabitWeeks.Mark, in box: CGRect, _ ctx: GraphicsContext) {
        let round: CGFloat = min(2.5, box.width / 2)
        switch mark {
        case .kept: ctx.fill(Path(roundedRect: box, cornerRadius: round), with: .color(Theme.accent))
        case .missed: ctx.fill(Path(roundedRect: box, cornerRadius: round), with: .color(Kit.selected))
        case .rest: ctx.stroke(Path(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), cornerRadius: round), with: .color(Theme.accent), lineWidth: 1.5)
        case .open: ctx.stroke(Path(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), cornerRadius: round), with: .color(Kit.faint), lineWidth: 1.5)
        case .nothing: ctx.fill(Path(ellipseIn: CGRect(x: box.midX - 1.5, y: box.midY - 1.5, width: 3, height: 3)), with: .color(Kit.faint))
        case .before: ctx.fill(Path(CGRect(x: box.minX, y: box.midY - 0.5, width: box.width + 1.5, height: 1)), with: .color(Kit.selected))
        case .ahead: break
        }
    }
}

/// What the marks mean.
enum HabitKey {
    @ViewBuilder
    static var items: some View {
        item(.kept, "Kept")
        item(.missed, "Missed")
        item(.rest, "Rest day")
        item(.nothing, "Nothing due")
        item(.open, "Today, still open")
    }

    private static func item(_ mark: HabitWeeks.Mark, _ words: String) -> some View {
        HStack(spacing: 5) {
            Canvas { ctx, size in HabitStrip.draw(mark, in: CGRect(origin: .zero, size: size), ctx) }
                .frame(width: 7, height: 14)
            Text(words).font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .accessibilityHidden(true)
    }
}
