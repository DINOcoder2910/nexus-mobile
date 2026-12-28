import Foundation

/// The season as one thin line (Dec 28 2026, the laptop's AppsSeason.tsx): how many names each day shows and how tightly the days
/// stand, so the line is never tall. What stands on the line, and where, is Season.swift's.
extension AppsSeason {
    public struct Fit: Equatable {
        public var layout: Layout
        /// no weekdays, for want of room
        public var short: Bool
        /// the names a day past, and a day ahead, has room for: with more, the last of them says how many more
        public var past: Int
        public var ahead: Int

        public func most(_ p: Point) -> Int { p.kind == .sent || p.kind == .result ? past : ahead }
        /// the applications a day names
        public func named(_ p: Point) -> [Mark] { AppsSeason.named(p, most(p)) }
        /// the ones it only counts
        public func others(_ p: Point) -> [Mark] { p.counted ? [] : Array(p.marks.dropFirst(named(p).count)) }
        /// "2 more", or "3 schools" where a day names none; nil when it names them all
        public func rest(_ p: Point) -> String? { p.counted ? nil : AppsSeason.rest(p, most(p)) }
        public func rows(_ p: Point) -> Int { AppsSeason.nameRows(p, most(p)) }
    }

    /// the most rows of names over the line
    public static let tall = 5
    /// the names a day shows: the past gives way first, then the days ahead
    static let fewer: [(past: Int, ahead: Int)] = [(3, 3), (2, 3), (1, 3), (1, 2), (1, 1)]

    static func named(_ p: Point, _ most: Int) -> [Mark] { p.marks.count <= most ? p.marks : Array(p.marks.prefix(most - 1)) }
    static func rest(_ p: Point, _ most: Int) -> String? {
        let n = p.marks.count - named(p, most).count
        return n == 0 ? nil : most == 1 ? "\(n) schools" : "\(n) more"
    }
    static func nameRows(_ p: Point, _ most: Int) -> Int { p.counted ? 1 : min(p.marks.count, most) }
    static func nameWidth(_ p: Point, _ most: Int) -> Double {
        if p.counted { return labelW("\(p.marks.count) to come", "") }
        let names = named(p, most).map { labelW($0.name, extra(p, $0)) }.max() ?? 0
        return max(names, rest(p, most).map { labelW($0, "") } ?? 0)
    }

    /// The line across `w`: each date with its weekday where they all fit; then without it; then with the past in one point. Where the
    /// names would stand higher than `tall`, days name fewer schools. Its `layout.w` is over `w` when even that doesn't fit: it slides.
    public static func fit(_ points: [Point], w: Double, today: String) -> Fit {
        let points = foldAnswers(points, most: Int(w / 74))
        func put(_ tight: Int, _ few: (past: Int, ahead: Int)) -> Fit {
            func most(_ p: Point) -> Int { p.kind == .sent || p.kind == .result ? few.past : few.ahead }
            let l = place(tight > 1 ? tighten(points) : points, w: w, width: { nameWidth($0, most($0)) }, rows: { nameRows($0, most($0)) }) { p in
                let d = dayWords(p, today: today, short: tight > 0)
                return dayW(d.day, d.sub)
            }
            return Fit(layout: l, short: tight > 0, past: few.past, ahead: few.ahead)
        }
        var best = put(0, fewer[0])
        for few in fewer {
            best = put(0, few)
            for t in [1, 2] where best.layout.w > w { best = put(t, few) }
            if best.layout.rows <= tall { break }
        }
        return best
    }

    /// The line where it has no room to lie across (an iPhone, half an iPad): it slides sideways. Every day is as wide as its names, so
    /// they never climb over each other and the whole stays two names high.
    public static func slide(_ points: [Point], w: Double, today: String) -> Fit {
        let points = tighten(foldAnswers(points, most: 8)), few = 2
        let l = place(points, w: w, width: { nameWidth($0, few) }, rows: { nameRows($0, few) }) { p in
            let d = dayWords(p, today: today, short: true)
            return max(dayW(d.day, d.sub), nameWidth(p, few))
        }
        return Fit(layout: l, short: true, past: few, ahead: few)
    }
}
