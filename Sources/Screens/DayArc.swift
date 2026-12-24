import SwiftUI
import NexusCore

/// The day as an arc, 8 in the morning on its left to 10 at night on its right: events and timed tasks lie on it in their colours,
/// Claude's suggested times are dashed, the part that has passed is quiet, and the sun stands at now (the moon after dark). In the
/// middle, what is left: the free time and the work. The iPhone's other Today (Dec 22 2026, `todayArc`, off): shown beside the page he
/// has for him to pick.
struct DayArc: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    let v: TodayPlan.Day
    /// the arc draws itself once, when the page opens
    @State private var grow: Double = 0

    private struct Piece: Identifiable {
        var id: String
        var start: Int
        var end: Int
        var color: Color
        var dashed = false
    }

    private static let line: CGFloat = 18

    var body: some View {
        let pieces = self.pieces
        let from: Int = min(8 * 60, pieces.map(\.start).min() ?? 8 * 60)
        let to: Int = max(22 * 60, pieces.map(\.end).max() ?? 22 * 60)
        GeometryReader { geo in
            let side: CGFloat = geo.size.width - Self.line - 8
            let r: CGFloat = side / 2
            let centre = CGPoint(x: geo.size.width / 2, y: r + Self.line / 2 + 4)
            ZStack {
                ZStack {
                    ring(0, 1, Kit.hover, side, cap: .round)
                    ring(0, share(v.now, from, to), Kit.selected, side, cap: .round)
                    ForEach(pieces) { p in
                        let a = share(p.start, from, to), b = share(p.end, from, to)
                        if p.dashed {
                            ring(a, b, p.color.opacity(0.18), side)
                            ring(a, b, p.color, side, width: 2, dash: [5, 4])
                        } else {
                            ring(a, b, p.end <= v.now ? p.color.opacity(0.35) : p.color, side)
                        }
                    }
                }
                .frame(width: side, height: side)
                .position(centre)
                hours(from, to, centre, r)
                sun(from, to).position(point(share(v.now, from, to) * grow, centre, r))
                middle.frame(width: side - Self.line * 2 - 70).position(x: centre.x, y: centre.y - r * 0.36)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        // half a circle and its stroke
        .aspectRatio(1.84, contentMode: .fit)
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.9)) { grow = 1 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words(pieces))
        .accessibilityIdentifier("day-arc")
    }

    // MARK: the pieces

    private var pieces: [Piece] {
        var out: [Piece] = []
        for s in TodayEvents.spans(cal, v.today) {
            out.append(Piece(id: "e-\(s.start)-\(s.event.id)", start: s.start, end: min(s.end, 24 * 60), color: s.event.color))
        }
        for t in v.list {
            guard let at = TodayPlan.clock(v.time(t)) else { continue }
            out.append(Piece(id: "t-" + t.id, start: at, end: min(at + max(TodayPlan.minutes(t), 20), 24 * 60), color: store.color(t)))
        }
        for s in v.suggestions {
            out.append(Piece(id: "s-" + s.id, start: s.span.start, end: min(s.span.end, 24 * 60), color: Theme.claude, dashed: true))
        }
        return out
    }

    /// how far along the arc a minute is, 0 to 1
    private func share(_ m: Int, _ from: Int, _ to: Int) -> Double {
        let part: Double = Double(m - from) / Double(max(1, to - from))
        return min(1, max(0, part))
    }

    private func ring(_ a: Double, _ b: Double, _ color: Color, _ side: CGFloat, width: CGFloat = DayArc.line, cap: CGLineCap = .butt, dash: [CGFloat] = []) -> some View {
        let from: CGFloat = CGFloat(0.5 + 0.5 * a * grow)
        let to: CGFloat = CGFloat(0.5 + 0.5 * b * grow)
        return Circle().trim(from: from, to: to)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: cap, dash: dash))
            .frame(width: side, height: side)
    }

    private func point(_ part: Double, _ c: CGPoint, _ r: CGFloat) -> CGPoint {
        let angle: Double = Double.pi * (1 + part)
        return CGPoint(x: c.x + r * CGFloat(cos(angle)), y: c.y + r * CGFloat(sin(angle)))
    }

    /// 8, 12, 4, 8 and 10 along the inside
    private func hours(_ from: Int, _ to: Int, _ c: CGPoint, _ r: CGFloat) -> some View {
        ForEach([8, 12, 16, 20], id: \.self) { h in
            let m = h * 60
            if m >= from && m <= to {
                Text(h == 12 ? "12" : "\(h % 12)").font(.nx(.caption2, .medium)).monospacedDigit().foregroundStyle(Kit.faint)
                    .position(point(max(0.035, share(m, from, to)), c, r - Self.line - 4))
            }
        }
    }

    private func sun(_ from: Int, _ to: Int) -> some View {
        let night = v.now >= 19 * 60 || v.now < 6 * 60
        return Image(systemName: night ? "moon.fill" : "sun.max.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(night ? Kit.ink : Theme.soon)
            .frame(width: 30, height: 30)
            .background(Kit.page, in: Circle())
            .overlay { Circle().strokeBorder(Kit.line) }
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }

    // MARK: the middle

    private var middle: some View {
        VStack(spacing: 2) {
            Text(v.freeLeft > 0 ? TimeWords.dur(v.freeLeft) : "No time")
                .font(.nx(size: 38, .bold, display: true)).monospacedDigit().foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(v.freeLeft > 0 ? "free until 10 pm" : "left before 10 pm").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(work).font(.nx(.subheadline, .semibold)).foregroundStyle(v.estLeft > v.freeLeft ? Theme.soon : Kit.ink).padding(.top, 6)
        }
        .multilineTextAlignment(.center)
    }

    private var work: String {
        if v.list.isEmpty { return "Nothing left to do" }
        return "\(v.list.count) to do" + (v.estLeft > 0 ? ", " + TimeWords.about(v.estLeft) : "")
    }

    private func words(_ pieces: [Piece]) -> String {
        let timed = pieces.filter { !$0.dashed }.count
        return "The day: \(v.freeLeft > 0 ? TimeWords.dur(v.freeLeft) + " free" : "no free time left"), \(work), \(timed) with a time"
    }
}
