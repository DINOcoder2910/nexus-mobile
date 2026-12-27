import NexusCore
import SwiftUI

/// The Tracker's season (Dec 23 2026, the laptop's `AppsSeason.tsx`; its rules are NexusCore's Season.swift): every application on one
/// line from the first one sent to 1 May. A deadline's school is a ring filled by the work done for it, a sent school a tick, an answer
/// day an open diamond, a result a filled one. With room (a wide iPad) the line lies across the page and each deadline's stem runs on
/// into a column of the work due by it. On a narrow window and the iPhone the same line stands upright, a date a row, and a tapped
/// date opens its work under it. A tap on a school opens its page; nothing moves on its own.
struct SeasonView: View {
    let season: AppsSeason
    let model: AppsModel
    var go: (Screen) -> Void
    /// the whole card's width: the padding depends on it, so it is never measured inside the padding
    @State private var width: CGFloat = 0
    @State private var picked: String?
    @State private var opened: Gate?

    /// Under this the line stands upright.
    private static let across: CGFloat = 600
    private var upright: Bool { width < Self.across }
    private var inset: CGFloat { upright ? 14 : 24 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // always there, so the width is known before the line is drawn
            Color.clear.frame(height: 0).frame(maxWidth: .infinity)
            if width > 0 {
                if upright {
                    SeasonUpright(season: season, today: model.today, picked: $picked, opened: $opened, go: go)
                } else {
                    SeasonAcross(season: season, today: model.today, room: width - 2 * inset, picked: $picked, opened: $opened, go: go)
                }
            }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, upright ? 13 : 17)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { SeasonWash() }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-season")
        .sheet(item: $opened) { g in GateSheet(gate: g, model: model, go: go) }
    }
}

/// Winter on the left, spring by the reply day.
struct SeasonWash: View {
    var body: some View {
        let winter = Theme.workstream("blue", key: "blue").opacity(0.13)
        let mid = Theme.workstream("violet", key: "violet").opacity(0.06)
        let spring = Theme.workstream("green", key: "green").opacity(0.15)
        ZStack {
            Kit.page
            LinearGradient(stops: [.init(color: winter, location: 0), .init(color: mid, location: 0.52), .init(color: spring, location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

enum SeasonInk {
    static let thread = Kit.ink.opacity(0.24)
    static let been = Kit.ink.opacity(0.72)

    static func dot(_ p: AppsSeason.Point) -> (size: CGFloat, fill: Color, ring: Color?) {
        if p.kind == .today || p.gate?.days == 0 { return (14, Theme.accent, nil) }
        switch p.kind {
        case .sent, .result: return (6, Kit.ink, nil)
        case .reply: return (9, Theme.planned, nil)
        case .answer, .waiting, .open: return (8, Kit.page, Kit.muted)
        case .gate, .today: return (10, (p.gate?.days ?? 0) < 0 ? Theme.late : Kit.ink, nil)
        }
    }

    /// A date's dot on the line; today's is the one lit point.
    static func draw(_ p: AppsSeason.Point, at c: CGPoint, in g: inout GraphicsContext) {
        let d = dot(p)
        func circle(_ size: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size)) }
        if p.kind == .today || p.gate?.days == 0 {
            g.fill(circle(d.size + 10), with: .color(Theme.accent.opacity(0.22)))
        } else if p.kind == .gate {
            g.fill(circle(d.size + 6), with: .color(Kit.page))
        }
        g.fill(circle(d.size), with: .color(d.fill))
        if let r = d.ring { g.stroke(circle(d.size - 1.5), with: .color(r), lineWidth: 1.5) }
    }

    static func sub(_ p: AppsSeason.Point) -> Color {
        guard let days = p.gate?.days else { return Kit.muted }
        return days < 0 ? Theme.late : days <= 7 ? Theme.soon : Kit.muted
    }
}

// MARK: a school on the line

/// The sign in front of a name: how it stands, before a word is read.
private struct SeasonSign: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    let kind: AppsSeason.Kind
    let mark: AppsSeason.Mark

    var body: some View {
        let color = store.schoolColor(mark.school.id)
        Group {
            if kind == .answer {
                SeasonDiamond(color: color, full: false)
            } else if let d = mark.decision {
                SeasonDiamond(color: AppsOutcome.color(d.result), full: true)
            } else if mark.school.applied != nil {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(color)
            } else {
                ZStack {
                    Circle().stroke(color.opacity(0.28), lineWidth: 3)
                    Circle().trim(from: 0, to: mark.part).stroke(color, lineWidth: 3).rotationEffect(.degrees(-90))
                }
                .frame(width: 13, height: 13)
                .animation(still ? nil : Kit.spring, value: mark.part)
            }
        }
        .frame(width: 17, height: 17)
        .accessibilityHidden(true)
    }
}

struct SeasonDiamond: View {
    let color: Color
    let full: Bool
    var size: CGFloat = 10
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        ZStack {
            if full { shape.fill(color) } else { shape.strokeBorder(color, lineWidth: 1.5) }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(45))
    }
}

/// One application: its sign, its name and its round or result. A tap opens the school (a system asks which campus); held, it says
/// where it stands.
private struct SeasonMark: View {
    let point: AppsSeason.Point
    let mark: AppsSeason.Mark
    let height: CGFloat
    var go: (Screen) -> Void

    var body: some View {
        let about = AppsSeason.about(mark)
        Group {
            if mark.campuses.count > 1 {
                Menu {
                    Section("\(mark.name): one application") {
                        ForEach(mark.campuses) { s in Button(s.short) { go(.school(s.id)) } }
                    }
                } label: { words }
            } else {
                Button { go(.school(mark.school.id)) } label: { words }
                    .contextMenu {
                        Section {
                            ForEach(about.dropFirst(), id: \.self) { Text($0) }
                        }
                        Button { go(.school(mark.school.id)) } label: { Label("Open \(mark.name)", systemImage: "building.columns") }
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(about.joined(separator: ", "))
        .accessibilityIdentifier(point.kind == .answer ? "season-answer-\(mark.school.id)" : "apps-school-\(mark.school.id)")
    }

    private var words: some View {
        let more = AppsSeason.extra(point, mark)
        let result = point.kind == .answer ? nil : mark.decision
        return HStack(spacing: 6) {
            SeasonSign(kind: point.kind, mark: mark)
            Text(mark.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            if !more.isEmpty {
                Text(more).font(.nx(.footnote, result == nil ? .regular : .semibold))
                    .foregroundStyle(result.map { AppsOutcome.color($0.result) } ?? Kit.muted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 5)
        .frame(height: height)
        .contentShape(Rectangle())
    }
}

/// "2 to come": the answers with no day yet, their schools a tap away.
private struct SeasonToCome: View {
    let point: AppsSeason.Point
    let height: CGFloat
    var go: (Screen) -> Void

    var body: some View {
        Menu {
            Section("No answer day yet") {
                ForEach(point.marks) { m in Button(m.name) { go(.school(m.school.id)) } }
            }
        } label: {
            HStack(spacing: 6) {
                SeasonDiamond(color: Kit.muted, full: false).frame(width: 17, height: 17)
                Text("\(point.marks.count) to come").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .lineLimit(1)
            .padding(.horizontal, 5)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(point.marks.count) answers to come: " + point.marks.map(\.name).joined(separator: ", "))
        .accessibilityIdentifier("season-to-come")
    }
}

private struct SeasonDay: View {
    let words: (day: String, sub: String)
    let point: AppsSeason.Point
    /// In the upright line's narrow column a long one ("26 Mar to 1 Apr") takes two lines.
    var wraps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(words.day).font(.nx(size: 15, .semibold, display: true, relativeTo: .subheadline))
                .foregroundStyle(point.kind == .today ? Theme.accent : Kit.ink)
            Text(words.sub).font(.nx(.footnote)).foregroundStyle(SeasonInk.sub(point))
        }
        .lineLimit(wraps ? 2 : 1)
        .fixedSize(horizontal: !wraps, vertical: true)
    }
}

// MARK: the line across the page

private struct SeasonAcross: View {
    let season: AppsSeason
    let today: String
    let room: CGFloat
    @Binding var picked: String?
    @Binding var opened: Gate?
    var go: (Screen) -> Void
    /// a letter's room grows with the reader's text size
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1.06
    @State private var from = 0

    /// Where everything stands, in points on the page.
    private struct Plan {
        var at: [AppsSeason.Placed]
        var width: CGFloat
        var high: CGFloat
        var short: Bool
        var unit: CGFloat
        var row: CGFloat { 34 * unit }
        var foot: CGFloat { 52 * unit }
        func x(_ p: AppsSeason.Placed) -> CGFloat { CGFloat(p.x) * unit + 7 }
        func x(day: String?) -> CGFloat? { at.first { $0.p.gate != nil && $0.p.day == day }.map { x($0) } }
    }

    private nonisolated static func rows(_ p: AppsSeason.Point) -> Int { p.counted ? 1 : p.marks.count }
    private nonisolated static func width(_ p: AppsSeason.Point) -> Double {
        if p.counted { return AppsSeason.labelW("\(p.marks.count) to come", "") }
        return p.marks.map { AppsSeason.labelW($0.name, AppsSeason.extra(p, $0)) }.max() ?? 0
    }

    /// Each date with its weekday where they all fit; then without it; then with the past in one point.
    private func plan() -> Plan {
        let inner = Double((room - 14) / unit)
        let points = AppsSeason.foldAnswers(season.points, most: Int(inner / 74))
        func put(_ tight: Int) -> AppsSeason.Layout {
            AppsSeason.place(tight > 1 ? AppsSeason.tighten(points) : points, w: inner, width: Self.width, rows: Self.rows) { p in
                let w = AppsSeason.dayWords(p, today: today, short: tight > 0)
                return AppsSeason.dayW(w.day, w.sub)
            }
        }
        var tight = 0
        var best = put(0)
        while best.w > inner && tight < 2 { tight += 1; best = put(tight) }
        return Plan(at: best.at, width: CGFloat(best.w) * unit + 14, high: CGFloat(max(best.rows, 1)) * 34 * unit + 16, short: tight > 0, unit: unit)
    }

    var body: some View {
        let p = plan()
        let gates = season.gates + (season.undated.map { [$0] } ?? [])
        let fit = max(1, min(5, Int(room / (215 * unit))))
        let start = max(0, min(from, gates.count - fit))
        let shown = Array(gates.dropFirst(start).prefix(fit))
        let lead = picked.flatMap { $0.isEmpty ? nil : $0 } ?? season.next?.date
        let col = min(p.width / CGFloat(max(1, shown.count)), 330 * unit)
        let lefts = columns(shown, p, col)
        VStack(alignment: .leading, spacing: 0) {
            if gates.count > fit { pages(start, fit, gates.count) }
            ScrollView(.horizontal, showsIndicators: p.width > room + 1) {
                VStack(alignment: .leading, spacing: 0) {
                    line(p, shown: shown, lefts: lefts, lead: lead) { g in pick(g, gates, start, fit) }
                    if !shown.isEmpty { work(shown, lefts: lefts, col: col, lead: lead) }
                }
                .frame(width: p.width, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func columns(_ shown: [Gate], _ p: Plan, _ col: CGFloat) -> [CGFloat] {
        let xs = shown.map { g -> Double in Double(p.x(day: g.date) ?? p.width) }
        return AppsSeason.placeColumns(xs, w: Double(p.width), col: Double(col)).map { CGFloat($0) }
    }

    private func pick(_ g: Gate, _ gates: [Gate], _ start: Int, _ fit: Int) {
        picked = g.date
        guard let i = gates.firstIndex(where: { $0.id == g.id }) else { return }
        if i < start || i >= start + fit { from = i }
    }

    private func pages(_ start: Int, _ fit: Int, _ count: Int) -> some View {
        HStack(spacing: 2) {
            Spacer()
            Button { from = start - 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 36).contentShape(Rectangle().inset(by: -4)) }
                .disabled(start == 0)
                .accessibilityLabel("Earlier deadlines").accessibilityIdentifier("season-back")
            Button { from = start + 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 36).contentShape(Rectangle().inset(by: -4)) }
                .disabled(start + fit >= count)
                .accessibilityLabel("Later deadlines").accessibilityIdentifier("season-on")
        }
        .buttonStyle(.plain)
        .font(.nx(.subheadline, .semibold))
        .foregroundStyle(Kit.muted)
    }

    /// The names over the line, the dates under it, and the threads from each opened date to its column.
    private func line(_ p: Plan, shown: [Gate], lefts: [CGFloat], lead: String?, pick: @escaping (Gate) -> Void) -> some View {
        ZStack(alignment: .topLeading) {
            threads(p, shown: shown, lefts: lefts, lead: lead)
            ForEach(p.at) { a in
                names(a, p)
                    .offset(x: p.x(a) + 1, y: top(a, p))
                day(a, p, pick: pick)
                    .offset(x: p.x(a), y: p.high + 5)
            }
        }
        .frame(width: p.width, height: p.high + p.foot + (shown.isEmpty ? 0 : 34), alignment: .topLeading)
    }

    /// The top of a date's names, over the line.
    private func top(_ a: AppsSeason.Placed, _ p: Plan) -> CGFloat {
        let rows = CGFloat(a.level + Self.rows(a.p))
        return p.high - 10 - rows * p.row
    }

    private func names(_ a: AppsSeason.Placed, _ p: Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if a.p.counted {
                SeasonToCome(point: a.p, height: p.row, go: go)
            } else {
                ForEach(a.p.marks) { m in SeasonMark(point: a.p, mark: m, height: p.row, go: go) }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func day(_ a: AppsSeason.Placed, _ p: Plan, pick: @escaping (Gate) -> Void) -> some View {
        let words = AppsSeason.dayWords(a.p, today: today, short: p.short)
        let label = SeasonDay(words: words, point: a.p).padding(.horizontal, 7).padding(.vertical, 4)
        if let g = a.p.gate {
            Button { pick(g) } label: { label.frame(minHeight: 44, alignment: .top).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(words.day), \(words.sub): \(g.label)")
                .accessibilityIdentifier("season-day-\(a.p.day)")
        } else {
            label.accessibilityElement(children: .combine).accessibilityIdentifier("season-\(a.p.kind.rawValue)")
        }
    }

    private func threads(_ p: Plan, shown: [Gate], lefts: [CGFloat], lead: String?) -> some View {
        let now: CGFloat = p.at.first { $0.p.kind == .today || $0.p.gate?.days == 0 }.map { p.x($0) } ?? 0
        return Canvas { g, size in
            func bar(_ x0: CGFloat, _ x1: CGFloat, _ color: Color) {
                g.fill(Path(CGRect(x: x0, y: p.high - 1, width: max(0, x1 - x0), height: 2)), with: .color(color))
            }
            bar(0, size.width, SeasonInk.thread)
            bar(0, now, SeasonInk.been)
            for a in p.at {
                let x = p.x(a)
                let first = a.p.gate != nil && a.p.day == lead
                if Self.rows(a.p) > 0 {
                    var stem = Path()
                    stem.move(to: CGPoint(x: x, y: p.high))
                    stem.addLine(to: CGPoint(x: x, y: top(a, p)))
                    g.stroke(stem, with: .color(first ? Theme.accent : SeasonInk.thread), lineWidth: first ? 2 : 1.5)
                }
            }
            // the stem goes on through the line, past its date, into its column's edge
            for (i, gate) in shown.enumerated() {
                guard let x = p.x(day: gate.date) else { continue }
                let first = gate.date == lead
                let y0 = p.high + p.foot, y1 = size.height, to = lefts[i] + 1
                var way = Path()
                way.move(to: CGPoint(x: x, y: p.high))
                way.addLine(to: CGPoint(x: x, y: y0))
                way.addCurve(to: CGPoint(x: to, y: y1), control1: CGPoint(x: x, y: y0 + 22), control2: CGPoint(x: to, y: y0 + 12))
                g.stroke(way, with: .color(first ? Theme.accent : SeasonInk.thread), lineWidth: first ? 2 : 1.5)
            }
            for a in p.at { SeasonInk.draw(a.p, at: CGPoint(x: p.x(a), y: p.high), in: &g) }
        }
        .accessibilityHidden(true)
    }

    /// The opened deadlines side by side, each under its own thread.
    private func work(_ shown: [Gate], lefts: [CGFloat], col: CGFloat, lead: String?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, g in
                let before: CGFloat = i == 0 ? 0 : lefts[i - 1] + col
                SeasonWork(gate: g, opened: $opened)
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .frame(width: col, alignment: .topLeading)
                    .padding(.leading, max(0, lefts[i] - before))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Canvas { g, size in
                for (i, gate) in shown.enumerated() {
                    let first = gate.date != nil && gate.date == lead
                    var edge = Path()
                    edge.move(to: CGPoint(x: lefts[i] + 1, y: 0))
                    edge.addLine(to: CGPoint(x: lefts[i] + 1, y: size.height))
                    let dash: [CGFloat] = gate.date == nil ? [4, 4] : []
                    g.stroke(edge, with: .color(first ? Theme.accent : SeasonInk.thread), style: StrokeStyle(lineWidth: first ? 2 : 1.5, dash: dash))
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-runway")
    }
}

// MARK: the line upright

/// A narrow window and the iPhone: the past in one point and close answers together (the laptop's own rules for a narrow line), each
/// date a row to tap. The next deadline is open; a tap on another opens that one instead, and on the open one closes it.
private struct SeasonUpright: View {
    let season: AppsSeason
    let today: String
    @Binding var picked: String?
    @Binding var opened: Gate?
    var go: (Screen) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    private var dates: CGFloat { 84 * unit }
    private var rail: CGFloat { dates + 9 }

    var body: some View {
        let points = AppsSeason.tighten(AppsSeason.foldAnswers(season.points, most: 10))
        let now = points.firstIndex { $0.kind == .today || $0.gate?.days == 0 } ?? 0
        let lead = picked ?? season.next?.date
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(points.enumerated()), id: \.element.id) { i, p in
                row(p, open: p.gate != nil && p.day == lead)
                    .padding(.bottom, i + 1 < points.count ? gap(p, points[i + 1]) : 0)
                    .background { thread(p, first: i == 0, last: i + 1 == points.count, been: i < now, lead: p.gate != nil && p.day == lead) }
            }
            if let u = season.undated {
                SeasonWork(gate: u, opened: $opened)
                    .padding(.top, 15)
                    .padding(.leading, 5)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("apps-undated")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-runway")
    }

    /// A little more air for a longer wait, slowly, as the line across the page has it.
    private func gap(_ p: AppsSeason.Point, _ next: AppsSeason.Point) -> CGFloat {
        if p.kind == .sent { return 6 }
        let days = Double(max(0, Days.between(p.to, next.day)))
        return 2 + CGFloat(log2(1 + days)) * 3
    }

    private func thread(_ p: AppsSeason.Point, first: Bool, last: Bool, been: Bool, lead: Bool) -> some View {
        let x = rail, y: CGFloat = 22
        return Canvas { g, size in
            func bar(_ y0: CGFloat, _ y1: CGFloat, _ color: Color) {
                g.fill(Path(CGRect(x: x - 1, y: y0, width: 2, height: max(0, y1 - y0))), with: .color(color))
            }
            let past = been || p.kind == .today || p.gate?.days == 0
            if !first { bar(0, y, past ? SeasonInk.been : SeasonInk.thread) }
            if !last { bar(y, size.height, been ? SeasonInk.been : lead ? Theme.accent : SeasonInk.thread) }
            SeasonInk.draw(p, at: CGPoint(x: x, y: y), in: &g)
        }
        .accessibilityHidden(true)
    }

    private func row(_ p: AppsSeason.Point, open: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            day(p, open: open).frame(width: dates, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                if p.counted {
                    SeasonToCome(point: p, height: 44, go: go)
                } else if !p.marks.isEmpty {
                    FlowRow(spacing: 0) {
                        ForEach(p.marks) { m in SeasonMark(point: p, mark: m, height: 44, go: go) }
                    }
                }
                if let g = p.gate { gate(g, named: !p.marks.isEmpty, open: open) }
            }
            .padding(.leading, 20)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func day(_ p: AppsSeason.Point, open: Bool) -> some View {
        let words = AppsSeason.dayWords(p, today: today, short: true)
        let label = SeasonDay(words: words, point: p, wraps: true).padding(.top, 12).padding(.bottom, 4)
        if let g = p.gate {
            Button { toggle(p, open) } label: { label.frame(width: dates, alignment: .topLeading).frame(minHeight: 44, alignment: .top).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(words.day), \(words.sub): \(g.label)")
                .accessibilityHint(open ? "Closes its work" : "Opens its work")
                .accessibilityIdentifier("season-day-\(p.day)")
        } else {
            label.accessibilityElement(children: .combine).accessibilityIdentifier("season-\(p.kind.rawValue)")
        }
    }

    private func toggle(_ p: AppsSeason.Point, _ open: Bool) {
        withAnimation(Kit.spring) { picked = open ? "" : p.day }
    }

    /// The date's work: all of it when it is the open one, else how much there is.
    @ViewBuilder
    private func gate(_ g: Gate, named: Bool, open: Bool) -> some View {
        if open {
            SeasonWork(gate: g, opened: $opened)
                .padding(.leading, 5)
                .padding(.top, named ? 0 : 7)
                .padding(.bottom, 6)
        } else {
            Button { withAnimation(Kit.spring) { picked = g.date } } label: {
                VStack(alignment: .leading, spacing: 1) {
                    if !named { Text(g.label).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink) }
                    Text(SeasonWork.count(g)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                .padding(.leading, 5)
                .padding(.top, named ? 0 : 12)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity, minHeight: named ? 28 : 44, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("season-work-\(g.date ?? "")")
        }
    }
}

// MARK: a deadline opened

/// Whose deadline it is and the work due by it, the soonest first. A piece of work opens its task; the heading opens the whole list,
/// where each is ticked.
private struct SeasonWork: View {
    @Environment(NexusStore.self) private var store
    let gate: Gate
    @Binding var opened: Gate?
    @State private var full = false
    /// its rows before "2 more"
    private static let few = 5

    static func count(_ g: Gate) -> String {
        if g.items.isEmpty { return "no tasks left" }
        // the work with no date has no sum of its own
        let hours: Double = g.items.reduce(0) { $0 + $1.hours }
        return "\(g.items.count) task\(g.items.count == 1 ? "" : "s")" + (hours > 0 ? ", \(Apps.dur(hours))" : "")
    }

    var body: some View {
        let list = full || gate.items.count <= Self.few + 1 ? gate.items : Array(gate.items.prefix(Self.few))
        VStack(alignment: .leading, spacing: 0) {
            Button { opened = gate } label: { head }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the whole list")
                .accessibilityIdentifier(gate.date == nil ? "season-undated" : "season-gate")
            ForEach(list) { it in
                Button { if let t = store.task(it.id) { store.open(t) } } label: { row(it) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("season-task")
            }
            if list.count < gate.items.count {
                Button { full = true } label: {
                    Text("\(gate.items.count - list.count) more").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                    .accessibilityIdentifier("season-more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var head: some View {
        let late = gate.date != nil && gate.days < 0
        let day = gate.date.map { Days.label($0) + " · " } ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(gate.date == nil ? "No date yet" : gate.label)
                    .font(.nx(size: 16, .semibold, display: true, relativeTo: .callout)).foregroundStyle(Kit.ink)
                    .multilineTextAlignment(.leading)
                if gate.binding { Chip(text: "binding", color: Theme.soon, strong: true) }
                Image(systemName: "chevron.right").font(.nx(.caption2)).foregroundStyle(Kit.faint)
            }
            Text(day + Self.count(gate)).font(.nx(.footnote)).foregroundStyle(late ? Theme.late : Kit.muted)
            if !gate.soft && !own.isEmpty {
                Text("School deadline for \(own)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    /// The schools whose own soft date falls on another's real deadline.
    private var own: String {
        let schools = AppsData.shared.model(store)
        return gate.internalOf.compactMap { schools.school($0)?.short }.joined(separator: ", ")
    }

    private func row(_ it: WorkItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(it.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
            facts(it)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Whose it is, its own day when that is not the deadline's, its hours, and the day it is planned.
    private func facts(_ it: WorkItem) -> some View {
        let tag = AppsSeason.tag(it.schoolName, it.title)
        let own = it.due.flatMap { $0 == gate.date ? nil : Apps.short($0) }
        return HStack(spacing: 8) {
            if !tag.isEmpty { Text(tag).fontWeight(.medium) }
            if let own { Text(it.overdue ? "was due \(own)" : "by \(own)").foregroundStyle(it.overdue ? Theme.late : Kit.muted) }
            if it.hours > 0 { Text(Apps.dur(it.hours)) }
            if let p = it.plan.first {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark").imageScale(.small)
                    Text(Apps.short(p))
                }
                .foregroundStyle(Theme.accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("on your plan \(Apps.short(p))")
            }
        }
        .font(.nx(.footnote))
        .foregroundStyle(Kit.muted)
        .lineLimit(1)
    }
}
