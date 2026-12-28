import NexusCore
import SwiftUI

/// The season over Applications (one thin line since Dec 28 2026, the laptop's `AppsSeason.tsx`; its rules are NexusCore's Season.swift
/// and SeasonFit.swift): every application on one line from the first one sent to 1 May. A deadline's school is a ring filled by the
/// work done for it, a sent school a tick, an answer day an open diamond, a result a filled one, and today is lit. A press on a school
/// picks it and a press on a deadline's day picks that day (SeasonDayDetail.swift): both show in the side. With room the line lies
/// across the page, the past folding first where the names don't fit. Under that (an iPhone, half an iPad) it slides sideways, two
/// names high, and starts at today.
struct SeasonView: View {
    let season: AppsSeason
    let today: String
    let picked: AppsPick?
    let pick: (AppsPick) -> Void
    @Environment(\.space) private var space
    /// the whole line's width: the padding depends on nothing measured inside it
    @State private var width: CGFloat = 0
    /// a letter's room grows with the reader's text size
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1.06

    /// Under this the line slides.
    private static let across: CGFloat = 640

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // always there, so the width is known before the line is drawn
            Color.clear.frame(height: 0).frame(maxWidth: .infinity)
            if width > 0 { line(plan()) }
        }
        .padding(.top, 8).padding(.bottom, 4)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { SeasonWash() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-season")
    }

    private func plan() -> SeasonPlan {
        let inner = Double((width - 2 * space.colPad - 14) / unit)
        let slides = width < Self.across
        let fit = slides ? AppsSeason.slide(season.points, w: inner, today: today) : AppsSeason.fit(season.points, w: inner, today: today)
        return SeasonPlan(fit: fit, unit: unit, row: max(space.tap, 30 * unit))
    }

    private func line(_ p: SeasonPlan) -> some View {
        ScrollViewReader { at in
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    SeasonThreads(plan: p)
                    // where today stands, for the line to start at (what is drawn is moved there, so it has no place of its own)
                    HStack(spacing: 0) {
                        Color.clear.frame(width: max(0, p.now - 14), height: 1)
                        Color.clear.frame(width: 1, height: 1).id("now")
                    }
                    .accessibilityHidden(true)
                    ForEach(p.fit.layout.at) { a in
                        SeasonNames(point: a.p, fit: p.fit, row: p.row, picked: picked, pick: pick)
                            .offset(x: p.x(a) + 1, y: p.top(a))
                        SeasonDate(point: a.p, words: AppsSeason.dayWords(a.p, today: today, short: p.fit.short), picked: picked == .day(a.p.day) && a.p.gate != nil, pick: pick)
                            .offset(x: p.x(a), y: p.high + 5)
                    }
                }
                .frame(width: p.width, height: p.high + p.foot, alignment: .topLeading)
                .padding(.horizontal, space.colPad)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onAppear { if p.width > width { at.scrollTo("now", anchor: .leading) } }
        }
    }
}

/// Where everything on the line stands, in points on the page.
private struct SeasonPlan {
    var fit: AppsSeason.Fit
    var unit: CGFloat
    /// a name's height
    var row: CGFloat
    var width: CGFloat { CGFloat(fit.layout.w) * unit + 14 }
    var high: CGFloat { CGFloat(max(fit.layout.rows, 1)) * row + 12 }
    var foot: CGFloat { max(49, 46 * unit) }
    func x(_ a: AppsSeason.Placed) -> CGFloat { CGFloat(a.x) * unit + 7 }
    /// The top of a date's names, over the line.
    func top(_ a: AppsSeason.Placed) -> CGFloat { high - 8 - CGFloat(a.level + fit.rows(a.p)) * row }
    var now: CGFloat { fit.layout.at.first { $0.p.isToday }.map { x($0) } ?? 0 }
}

private extension AppsSeason.Point {
    var isToday: Bool { kind == .today || gate?.days == 0 }
}

/// The line itself: what has been, each date's dot, and the stem up to its names.
private struct SeasonThreads: View {
    let plan: SeasonPlan

    var body: some View {
        let p = plan, now = plan.now
        Canvas { g, size in
            func bar(_ x0: CGFloat, _ x1: CGFloat, _ color: Color) {
                g.fill(Path(CGRect(x: x0, y: p.high - 1, width: max(0, x1 - x0), height: 2)), with: .color(color))
            }
            bar(0, size.width, SeasonInk.thread)
            bar(0, now, SeasonInk.been)
            for a in p.fit.layout.at where p.fit.rows(a.p) > 0 {
                var stem = Path()
                stem.move(to: CGPoint(x: p.x(a), y: p.high))
                stem.addLine(to: CGPoint(x: p.x(a), y: p.top(a)))
                g.stroke(stem, with: .color(SeasonInk.thread), lineWidth: 1.5)
            }
            for a in p.fit.layout.at { SeasonInk.draw(a.p, at: CGPoint(x: p.x(a), y: p.high), in: &g) }
        }
        .accessibilityHidden(true)
    }
}

/// A date's schools, one over the other; the ones it has no room for are counted, and listed by a press.
private struct SeasonNames: View {
    let point: AppsSeason.Point
    let fit: AppsSeason.Fit
    let row: CGFloat
    let picked: AppsPick?
    let pick: (AppsPick) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if point.counted {
                SeasonCounted(words: "\(point.marks.count) to come", title: "No answer day yet", marks: point.marks, dot: true, height: row, id: "season-to-come", pick: pick)
            } else {
                ForEach(fit.named(point)) { m in SeasonMark(point: point, mark: m, height: row, picked: picked, pick: pick) }
                if let rest = fit.rest(point) {
                    SeasonCounted(words: rest, title: nil, marks: fit.others(point), dot: false, height: row, id: "season-rest-\(point.kind.rawValue)", pick: pick)
                }
            }
        }
        .fixedSize()
    }
}

/// A date under the line; a deadline's is pressed for what is due by it.
private struct SeasonDate: View {
    let point: AppsSeason.Point
    let words: (day: String, sub: String)
    let picked: Bool
    let pick: (AppsPick) -> Void

    var body: some View {
        let label = SeasonDay(words: words, point: point).padding(.horizontal, 7).padding(.vertical, 3)
        if let g = point.gate {
            Button { pick(.day(point.day)) } label: {
                label
                    .background { if picked { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.selected) } }
                    .frame(minHeight: 44, alignment: .top)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(words.day), \(words.sub): \(g.label)")
            .accessibilityHint("Shows what is due by it")
            .accessibilityAddTraits(picked ? .isSelected : [])
            .accessibilityIdentifier("season-day-\(point.day)")
        } else {
            label.accessibilityElement(children: .combine).accessibilityIdentifier("season-\(point.kind.rawValue)")
        }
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

/// One application: its sign, its name and its round or result. A press picks it (a system asks which campus); held, it says where it
/// stands.
private struct SeasonMark: View {
    let point: AppsSeason.Point
    let mark: AppsSeason.Mark
    let height: CGFloat
    let picked: AppsPick?
    let pick: (AppsPick) -> Void

    private var on: Bool { mark.campuses.contains { picked == .school($0.id) } }

    var body: some View {
        let about = AppsSeason.about(mark)
        Group {
            if mark.campuses.count > 1 {
                Menu {
                    Section("\(mark.name): one application") {
                        ForEach(mark.campuses) { s in Button(s.short) { pick(.school(s.id)) } }
                    }
                } label: { words }
            } else {
                Button { pick(.school(mark.school.id)) } label: { words }
                    .contextMenu {
                        Section { ForEach(about.dropFirst(), id: \.self) { Text($0) } }
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(about.joined(separator: ", "))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(point.kind == .answer ? "season-answer-\(mark.school.id)" : "apps-school-\(mark.school.id)")
    }

    private var words: some View {
        let more = AppsSeason.extra(point, mark)
        let result = point.kind == .answer ? nil : mark.decision
        return HStack(spacing: 6) {
            SeasonSign(kind: point.kind, mark: mark)
            Text(mark.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            if !more.isEmpty {
                Text(more).font(.nx(.footnote, result == nil ? .regular : .semibold))
                    .foregroundStyle(result.map { AppsOutcome.color($0.result) } ?? Kit.muted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 5)
        .frame(height: min(height, 30))
        .background { if on { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.selected) } }
        .frame(height: height)
        .contentShape(Rectangle())
    }
}

/// "2 more", or "2 to come" (the answers with no day yet): their schools a press away.
private struct SeasonCounted: View {
    let words: String
    let title: String?
    let marks: [AppsSeason.Mark]
    let dot: Bool
    let height: CGFloat
    let id: String
    let pick: (AppsPick) -> Void

    var body: some View {
        Menu {
            if let title { Section(title) { names } } else { names }
        } label: {
            HStack(spacing: 6) {
                if dot { SeasonDiamond(color: Kit.muted, full: false).frame(width: 17, height: 17) }
                Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .lineLimit(1)
            .padding(.leading, dot ? 5 : 28).padding(.trailing, 5)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words + ": " + marks.map(\.name).joined(separator: ", "))
        .accessibilityIdentifier(id)
    }

    private var names: some View { ForEach(marks) { m in Button(m.name) { pick(.school(m.school.id)) } } }
}

private struct SeasonDay: View {
    let words: (day: String, sub: String)
    let point: AppsSeason.Point

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(words.day).font(.nx(size: 15, .semibold, display: true, relativeTo: .subheadline))
                .foregroundStyle(point.kind == .today ? Theme.accent : Kit.ink)
            Text(words.sub).font(.nx(.footnote)).foregroundStyle(SeasonInk.sub(point))
        }
        .lineLimit(1)
        .fixedSize()
    }
}
