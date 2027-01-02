import NexusCore
import SwiftUI

/// A school's page's hero (Dec 23 2026, the laptop's `AppsSchoolHero.tsx`; its rules are NexusCore's SchoolStretch.swift): where the
/// school stands in words, over its own stretch of the season, drawn with the Tracker's marks a size up. The ring at the deadline
/// fills with the work done, a tick is sent, a diamond is the answer. Where its days don't fit across (the iPhone, a narrow window,
/// large text) the same line stands upright, a day a row.
struct SchoolHero: View {
    @Environment(NexusStore.self) private var store
    let school: School
    let mark: AppsSeason.Mark?
    /// The hours of its open work.
    let hours: Double
    /// Its US state, for when its deadline closes here.
    var state: String?
    /// The whole card's width, measured outside its padding.
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    private var inset: CGFloat { width < 600 ? 16 : 24 }

    var body: some View {
        let today = store.today
        let stops = SchoolStretch.stops(school, today: today)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0).frame(maxWidth: .infinity)
            words(today)
            if width > 0 { line(stops, room: width - 2 * inset).padding(.top, 18) }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, 20)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { SeasonWash() }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("school-hero")
    }

    private func words(_ today: String) -> some View {
        let say = SchoolStretch.stands(school, today: today)
        let means = SchoolStretch.means(school, done: mark?.done ?? 0, total: mark?.total ?? 0, hours: hours, today: today)
        return VStack(alignment: .leading, spacing: 4) {
            (Text(say.lead).font(.nx(.title3, .semibold)) + Text(say.rest).font(.nx(.title3)))
                .foregroundStyle(say.late ? Theme.late : Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("school-status")
            if !means.isEmpty {
                Text(means).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("school-means")
            }
            SchoolCloses(school: school, state: state, today: today)
        }
    }

    @ViewBuilder
    private func line(_ stops: [SchoolStretch.Stop], room: CGFloat) -> some View {
        let placed = SchoolStretch.place(stops, w: Double(room), scale: Double(unit))
        if CGFloat(placed.w) <= room + 0.5 {
            SchoolLineAcross(stops: stops, xs: placed.xs.map { CGFloat($0) }, mark: mark, color: store.schoolColor(school.id), result: result)
        } else {
            SchoolLineUpright(stops: stops, mark: mark, color: store.schoolColor(school.id), result: result)
        }
    }

    private var result: String { AppsResults.decision(school.raw)?.result ?? "" }
}

/// One day's mark: what it is before a word is read.
private struct SchoolStopMark: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let stop: SchoolStretch.Stop
    let mark: AppsSeason.Mark?
    let color: Color
    let result: String

    var body: some View {
        shape
            .frame(width: CGFloat(stop.kind.size), height: CGFloat(stop.kind.size))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var shape: some View {
        switch stop.kind {
        case .gate: ring
        case .sent, .going:
            Image(systemName: "checkmark.circle.fill").resizable()
                .symbolRenderingMode(.palette).foregroundStyle(Kit.page, color)
                .background(Kit.page, in: Circle())
        case .answer:
            ZStack { SeasonDiamond(color: Kit.page, full: true, size: 14); SeasonDiamond(color: color, full: false, size: 14) }
        case .result: SeasonDiamond(color: AppsOutcome.color(result), full: true, size: 15)
        case .today:
            ZStack { Circle().fill(Theme.accent.opacity(0.22)).padding(-5); Circle().fill(Theme.accent) }
        case .maybe, .none:
            Circle().fill(Kit.page).overlay { Circle().strokeBorder(Kit.muted, lineWidth: 1.5) }
        case .soft: Circle().fill(stop.late ? Theme.late : Kit.ink)
        case .end: Circle().fill(Theme.planned)
        }
    }

    /// The work done for the deadline, as a part of the ring and in numbers.
    private var ring: some View {
        let part: CGFloat = CGFloat(mark?.part ?? 0)
        let tint = stop.late ? Theme.late : color
        return ZStack {
            Circle().fill(Kit.page)
            Circle().stroke(tint.opacity(0.26), lineWidth: 4).padding(2)
            Circle().trim(from: 0, to: part).stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).padding(2)
                .animation(still ? nil : Kit.spring, value: part)
            if let m = mark, m.total > 0 {
                Text("\(m.done)/\(m.total)").font(.nx(.caption, .semibold).monospacedDigit()).foregroundStyle(Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 7)
            }
        }
    }
}

private enum SchoolLineWords {
    static func color(_ x: SchoolStretch.Stop) -> Color { x.kind == .today ? Theme.accent : x.late ? Theme.late : Kit.ink }
    /// The day as it is read aloud; the ring's work is part of it.
    static func spoken(_ x: SchoolStretch.Stop, _ m: AppsSeason.Mark?) -> String {
        var s = "\(x.label), \(x.sub)"
        if x.kind == .gate, let m, m.total > 0 { s += ", \(m.done) of \(m.total) done" }
        return s
    }
}

/// The line across the page: near days get the room.
private struct SchoolLineAcross: View {
    let stops: [SchoolStretch.Stop]
    let xs: [CGFloat]
    let mark: AppsSeason.Mark?
    let color: Color
    let result: String

    /// The line's own height: the largest mark's middle.
    private static let mid: CGFloat = 24
    private func centre(_ i: Int) -> CGFloat { xs[i] + CGFloat(stops[i].kind.size) / 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            rail
            ForEach(Array(stops.enumerated()), id: \.element.id) { i, x in
                stop(x).offset(x: xs[i])
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var rail: some View {
        let now = stops.firstIndex { $0.kind == .today } ?? stops.count - 1
        let end = centre(stops.count - 1), been = centre(now), start = centre(0)
        return ZStack(alignment: .topLeading) {
            Capsule().fill(SeasonInk.thread).frame(width: max(0, end - start), height: 2)
            Capsule().fill(SeasonInk.been).frame(width: max(0, been - start), height: 2)
        }
        .offset(x: start, y: Self.mid - 1)
        .accessibilityHidden(true)
    }

    private func stop(_ x: SchoolStretch.Stop) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            SchoolStopMark(stop: x, mark: mark, color: color, result: result)
                .frame(height: 2 * Self.mid)
            Text(x.label).font(.nx(.subheadline, .semibold)).foregroundStyle(SchoolLineWords.color(x)).padding(.top, 4)
            Text(x.sub).font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SchoolLineWords.spoken(x, mark))
        .accessibilityIdentifier("school-stop-\(x.kind.rawValue)")
    }
}

/// The same line upright: a day a row, the mark on the line and its words beside it.
private struct SchoolLineUpright: View {
    let stops: [SchoolStretch.Stop]
    let mark: AppsSeason.Mark?
    let color: Color
    let result: String

    private static let column: CGFloat = 48

    var body: some View {
        let now = stops.firstIndex { $0.kind == .today } ?? stops.count - 1
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { i, x in
                row(x)
                    .background(alignment: .leading) { thread(first: i == 0, last: i + 1 == stops.count, above: i <= now, below: i < now) }
            }
        }
    }

    private func row(_ x: SchoolStretch.Stop) -> some View {
        HStack(alignment: .center, spacing: 12) {
            SchoolStopMark(stop: x, mark: mark, color: color, result: result).frame(width: Self.column)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { label(x); Spacer(minLength: 8); sub(x) }
                VStack(alignment: .leading, spacing: 1) { label(x); sub(x) }
            }
        }
        .padding(.vertical, x.kind == .gate ? 3 : 7)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SchoolLineWords.spoken(x, mark))
        .accessibilityIdentifier("school-stop-\(x.kind.rawValue)")
    }

    private func label(_ x: SchoolStretch.Stop) -> some View {
        Text(x.label).font(.nx(.subheadline, .semibold)).foregroundStyle(SchoolLineWords.color(x))
    }
    private func sub(_ x: SchoolStretch.Stop) -> some View {
        Text(x.sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
    }

    /// The line behind a row: darker as far as today.
    private func thread(first: Bool, last: Bool, above: Bool, below: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(first ? Color.clear : above ? SeasonInk.been : SeasonInk.thread)
            Rectangle().fill(last ? Color.clear : below ? SeasonInk.been : SeasonInk.thread)
        }
        .frame(width: 2)
        .padding(.leading, Self.column / 2 - 1)
        .accessibilityHidden(true)
    }
}
