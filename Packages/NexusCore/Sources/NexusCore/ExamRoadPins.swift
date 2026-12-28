import Foundation

/// Where everything stands on the road at the top of Exams (Dec 28 2026, the laptop's desktop/src/screens/exams/model.ts `roadOf`):
/// today at the left, a light for each exam, the names over them on steps so that none touch, and the days and months under the
/// line. The empty months before the first exam are squeezed, so the exams have the room. No UI: Sources/Study/ExamRoadView.swift.
public enum ExamRoadPins {
    public struct Item: Equatable, Identifiable, Sendable {
        public var id: String
        public var date: String
        public var label: String
        public init(id: String, date: String, label: String) { self.id = id; self.date = date; self.label = label }
    }

    public struct Pin: Equatable, Identifiable, Sendable {
        public var id: String
        public var x: Double
        /// the step its name stands on, 0 the lowest; nil: no room, only its light shows
        public var level: Int?
        /// how far the nearest other light is, so what is pressed for one doesn't lie over the next
        public var apart: Double
    }

    public struct Mark: Equatable, Sendable {
        public var x: Double
        public var text: String
    }

    public struct Road: Equatable, Sendable {
        public var pins: [Pin] = []
        public var days: [Mark] = []
        public var months: [Mark] = []
        /// the middle of the exams, where the light in the sky is
        public var glow: Double = 0
    }

    /// The measures of a road.
    public struct Look: Equatable, Sendable {
        public var width: Double
        /// where today stands
        public var left: Double
        /// how many steps fit over the ground, and how many under the words at the left, which end at `words`
        public var steps: Int
        public var under: Int
        public var words: Double
        /// a letter's usual width, and the widest a name may be
        public var letter: Double
        public var widest: Double
        public init(width: Double, left: Double = 40, steps: Int, under: Int, words: Double, letter: Double = 7.4, widest: Double = 210) {
            self.width = width; self.left = left; self.steps = steps; self.under = under; self.words = words
            self.letter = letter; self.widest = widest
        }
    }

    public static func nameWidth(_ label: String, _ look: Look) -> Double {
        min(look.widest, Double(label.count) * look.letter + 16)
    }

    /// `items` soonest first.
    public static func road(today: String, _ items: [Item], _ look: Look) -> Road {
        let left = look.left
        guard let first = items.first, let last = items.last else {
            let months = monthsIn(from: today, to: Days.add(today, 182), x0: left, wide: look.width - left * 2, end: look.width, apart: 90)
            return Road(months: months, glow: look.width * 0.7)
        }
        var named: Double = 0
        for i in items { named = max(named, nameWidth(i.label, look)) }
        let room: Double = max(120, look.width - left - 24 - named)
        let before = Double(max(0, Days.between(today, first.date)))
        let over = Double(max(0, Days.between(first.date, last.date)))
        let plain: Double = before / max(1, before + over)
        let squeezed: Bool = plain > 0.42
        let share: Double = !squeezed ? plain : over > 0 ? 0.42 : 0.6
        let to: Double = left + room * share
        // exams a day or two apart stay near each other: a day is never wider than 56 points
        let rest: Double = left + room - to
        let wide: Double = squeezed ? min(rest, over * 56) : rest

        // lights stand at least 18 apart, less only where so many wouldn't fit
        let most: Double = max(1, look.width - left - 24)
        let gap: Double = min(18, most / Double(items.count))
        var xs: [Double] = []
        for i in items {
            let n = Double(Days.between(today, i.date))
            var x: Double = left
            if n <= before {
                if before > 0 { x = left + (n / before) * (to - left) }
            } else if over > 0 {
                x = to + ((n - before) / over) * wide
            }
            if let p = xs.last { x = max(x, p + gap) }
            xs.append(x)
        }
        // pushed past the end by many on a day: back from there
        var end: Double = look.width - 24
        for k in xs.indices.reversed() {
            xs[k] = min(xs[k], end)
            end = xs[k] - gap
        }

        let levels = steps(items, xs, look)
        var out = Road()
        for (k, i) in items.enumerated() {
            var apart: Double = .infinity
            if k > 0 { apart = min(apart, xs[k] - xs[k - 1]) }
            if k + 1 < xs.count { apart = min(apart, xs[k + 1] - xs[k]) }
            out.pins.append(Pin(id: i.id, x: xs[k], level: levels[k], apart: apart))
            let clear: Bool = out.days.last.map { xs[k] - $0.x > 78 } ?? true
            if xs[k] > left + 54 && clear { out.days.append(Mark(x: xs[k], text: dayMonth(i.date))) }
        }
        out.months = monthsIn(from: today, to: first.date, x0: left, wide: to - left, end: to - 84, apart: 78)
        out.glow = (xs[0] + xs[xs.count - 1]) / 2
        return out
    }

    /// The step of each name: up one when it would touch another's, or the line of one to its right; nil when it finds none.
    private static func steps(_ items: [Item], _ xs: [Double], _ look: Look) -> [Int?] {
        var level: [Int?] = Array(repeating: nil, count: items.count)
        // from the right, so a name is always over the lines that stand under it
        for i in items.indices.reversed() {
            let end: Double = xs[i] + nameWidth(items[i].label, look)
            var up = 0
            var j = i + 1
            while j < items.count, xs[j] < end {
                up = max(up, (level[j] ?? -1) + 1)
                j += 1
            }
            let fit: Int = xs[i] < look.words ? look.under : look.steps
            // (at the right edge a name that would be cut off goes too)
            level[i] = up < fit && end <= look.width ? up : nil
        }
        return level
    }

    /// "3 May"
    public static func dayMonth(_ iso: String) -> String {
        guard Days.isIso(iso), let d = Int(iso.suffix(2)) else { return iso }
        return "\(d) \(ExamRoad.monthShort(ExamRoad.monthOf(iso)))"
    }

    /// The first days of the months between two days, where their names fit.
    private static func monthsIn(from: String, to: String, x0: Double, wide: Double, end: Double, apart: Double) -> [Mark] {
        var out: [Mark] = []
        let all = Double(max(1, Days.between(from, to)))
        var m = ExamRoad.monthOf(from) + 1
        while ExamRoad.firstOf(m) < to {
            let x: Double = x0 + Double(Days.between(from, ExamRoad.firstOf(m))) / all * wide
            let clear: Bool = out.last.map { x - $0.x > apart } ?? true
            if x > x0 + 60 && x < end && clear { out.append(Mark(x: x, text: ExamRoad.monthShort(m))) }
            m += 1
        }
        return out
    }
}
