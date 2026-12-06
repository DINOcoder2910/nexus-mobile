import Foundation

/// The school timetable (nexus desktop/backend/src/cal/timetable.rs): the class periods of a week, typed once, kept in the data
/// folder's `timetable.json` (Dec 2026: one timetable for the laptop, the G14, the iPad and the iPhone), shown on every school day
/// of the term as read-only events and counted as busy time. The same reading as the laptop's: the term (`from`, `to`), days off,
/// and a two-week timetable's Week A and Week B from `aWeek`.
public struct Timetable: Equatable, Sendable {
    public struct Slot: Equatable, Sendable {
        /// 1 Monday … 7 Sunday
        public var days: [Int]
        public var start: String
        public var end: String
        public var title: String
        public var place: String?
        /// "#rrggbb"
        public var color: String?
        /// a two-week timetable: 1 (A) or 2 (B) only; nil: every week
        public var week: Int?
        public init(days: [Int], start: String, end: String, title: String, place: String? = nil, color: String? = nil, week: Int? = nil) {
            self.days = days; self.start = start; self.end = end; self.title = title; self.place = place; self.color = color; self.week = week
        }
    }

    public var slots: [Slot]
    public var from: String?
    public var to: String?
    public var off: [String]
    public var aWeek: String?

    public static let file = "timetable.json"
    /// the timetable's colour when a period has none (timetable.rs COLOR)
    public static let color = "#8a8f9e"

    public init(slots: [Slot] = [], from: String? = nil, to: String? = nil, off: [String] = [], aWeek: String? = nil) {
        self.slots = slots; self.from = from; self.to = to; self.off = off; self.aWeek = aWeek
    }

    /// The file's timetable; nil without one (or with no periods).
    public static func parse(_ text: String?) -> Timetable? {
        guard let text, let v = try? JSONValue.parse(text) else { return nil }
        var t = Timetable(from: v["from"]?.string, to: v["to"]?.string, off: (v["off"]?.array ?? []).compactMap(\.string), aWeek: v["aWeek"]?.string)
        for s in v["slots"]?.array ?? [] {
            let days = (s["days"]?.array ?? []).compactMap { $0.number.map { Int($0) } }.filter { (1...7).contains($0) }
            guard let title = s["title"]?.string, !title.isEmpty, !days.isEmpty, let start = s["start"]?.string, let end = s["end"]?.string else { continue }
            t.slots.append(Slot(days: days, start: start, end: end, title: title, place: s["place"]?.string, color: s["color"]?.string,
                                week: t.aWeek == nil ? nil : s["week"]?.number.map { Int($0) }))
        }
        return t.slots.isEmpty ? nil : t
    }

    /// which week of a two-week timetable a day is in: 1 (A) or 2 (B); 1 without one
    public func weekOf(_ day: String) -> Int {
        guard let a = aWeek, Days.isIso(a) else { return 1 }
        let weeks = Days.between(Days.weekStart(a), Days.weekStart(day)) / 7
        return ((weeks % 2) + 2) % 2 + 1
    }

    /// The periods on the days from…through (inside the term, not on a day off), day by day in the timetable's order.
    public func periods(from: String, through: String) -> [(day: String, slot: Slot)] {
        guard Days.isIso(from), Days.isIso(through) else { return [] }
        let first = from > (self.from ?? "") ? from : (self.from ?? from)
        let last = through < (self.to ?? "9999") ? through : (self.to ?? through)
        var out: [(day: String, slot: Slot)] = []
        var day = first
        var guardDays = 0
        while day <= last && guardDays < 800 {
            if !off.contains(day) {
                let w = Days.weekday(day)
                let wd = w == 0 ? 7 : w
                let wk = weekOf(day)
                for s in slots where s.days.contains(wd) && (s.week == nil || s.week == wk) { out.append((day, s)) }
            }
            day = Days.add(day, 1)
            guardDays += 1
        }
        return out
    }
}
