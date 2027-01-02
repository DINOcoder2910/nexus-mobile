import Foundation

/// What a trip's page works out by itself (nexus desktop/src/trips/rules.ts; the cases both answer: shared/trips.json): where it
/// stands, its calendar by day on the clock over there, which Wallet passes are its own, and how its booking mails are found. A trip is
/// a row of `trips.yaml` (Spending); nothing here is stored.
public enum TripRules {
    /// What the rules need of a trip.
    public struct Trip: Equatable, Sendable {
        public var name: String
        public var start: String
        public var end: String
        public var zone: String?
        public var words: String?

        public init(name: String, start: String, end: String, zone: String? = nil, words: String? = nil) {
            self.name = name; self.start = start; self.end = end; self.zone = zone; self.words = words
        }
    }

    /// An event on this device's clock.
    public struct Event: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var day: String
        public var endDay: String
        public var start: String?
        public var end: String?
        public var allDay: Bool
        public var declined: Bool

        public init(id: String, title: String, day: String, endDay: String, start: String? = nil, end: String? = nil, allDay: Bool = false, declined: Bool = false) {
            self.id = id; self.title = title; self.day = day; self.endDay = endDay
            self.start = start; self.end = end; self.allDay = allDay; self.declined = declined
        }
    }

    /// An event on the trip's clock.
    public struct Row: Identifiable, Equatable, Sendable {
        public var event: Event
        public var day: String
        public var start: String?
        public var end: String?
        /// the day it ends, when that is a later one
        public var till: String?
        public var id: String { event.id }
    }

    public struct Day: Identifiable, Equatable, Sendable {
        public var day: String
        public var rows: [Row]
        public var id: String { day }
    }

    // MARK: where it stands

    /// "In 12 days", "Tomorrow", "Day 4 of 10", "Last day", "Over"
    public static func standing(_ t: Trip, today: String) -> String {
        let days = Days.between(t.start, t.end) + 1
        let to = Days.between(today, t.start)
        if today > t.end { return "Over" }
        if to > 1 { return "In \(to) days" }
        if to == 1 { return "Tomorrow" }
        if days == 1 { return "Today" }
        return today == t.end ? "Last day" : "Day \(1 - to) of \(days)"
    }

    /// The one to open: the trip he is on (the last to start), else the next, else the last that ended.
    public static func current<T>(_ trips: [T], today: String, _ of: (T) -> Trip) -> T? {
        var on: (T, String)?, next: (T, String)?, past: (T, String)?
        for x in trips {
            let t = of(x)
            if t.start > today {
                if next == nil || t.start < next!.1 { next = (x, t.start) }
            } else if t.end < today {
                if past == nil || t.end >= past!.1 { past = (x, t.end) }
            } else if on == nil || t.start >= on!.1 {
                on = (x, t.start)
            }
        }
        return (on ?? next ?? past)?.0
    }

    /// The day and time now where the trip is (here, when it has no place).
    public static func now(_ t: Trip, at: Date = Date(), here: String) -> (day: String, time: String, here: String) {
        let mine = Zones.clock(at, zone: here, from: t.start)
        let there = t.zone.flatMap { Zones.clock(at, zone: $0, from: t.start) } ?? mine
        return (there?.day ?? t.start, there?.time ?? "", mine?.time ?? "")
    }

    /// Whether its clock is another than the one here.
    public static func away(_ t: Trip, here: String) -> Bool {
        guard let z = t.zone else { return false }
        return !Zones.sameClock(here, z, day: t.start)
    }

    /// Today's line while it is on or starts within two weeks: "Lisbon, day 6 of 10", "Lisbon in 3 days, 4 of 12 packed"; nil else.
    public static func line(_ t: Trip, today: String, packed: Int, of all: Int) -> String? {
        let to = Days.between(today, t.start)
        guard today <= t.end, to <= 14 else { return nil }
        let s = standing(t, today: today)
        let small = s.prefix(1).lowercased() + s.dropFirst()
        let packing = to > 0 && all > 0 ? ", \(packed) of \(all) packed" : ""
        return "\(t.name)\(to > 1 ? " " : ", ")\(small)\(packing)"
    }

    // MARK: its days

    /// The calendar's events by the trip's own days: every day of it, each in order, all-day ones first. One over several days shows on
    /// its first day in the trip. One he said no to, or that falls outside the trip over there, isn't in it.
    public static func plan(_ t: Trip, _ events: [Event], here: String) -> [Day] {
        let zone = t.zone ?? here
        var rows: [Row] = []
        for e in events where !e.declined {
            var r = Row(event: e, day: e.day, start: nil, end: nil, till: e.endDay > e.day ? e.endDay : nil)
            if !e.allDay, let s = e.start {
                guard let a = Zones.convert(day: e.day, time: s, from: here, to: zone) else { continue }
                let b = e.end.flatMap { Zones.convert(day: e.endDay, time: $0, from: here, to: zone) }
                r.day = a.day
                r.start = a.time
                r.end = b?.time
                r.till = b.flatMap { $0.day > a.day ? $0.day : nil }
            }
            if r.day > t.end || (r.till ?? r.day) < t.start { continue }
            if r.day < t.start { r.day = t.start }
            rows.append(r)
        }
        rows.sort(by: before)
        let n = max(0, Days.between(t.start, t.end))
        return (0...n).map { i in
            let day = Days.add(t.start, i)
            return Day(day: day, rows: rows.filter { $0.day == day })
        }
    }

    private static func before(_ a: Row, _ b: Row) -> Bool {
        let sa = a.start ?? "", sb = b.start ?? ""
        if sa != sb { return sa < sb }
        let ea = a.end ?? "", eb = b.end ?? ""
        if ea != eb { return ea < eb }
        return a.event.title < b.event.title
    }

    // MARK: its passes

    /// Is a Wallet pass (its fields) for this trip: it says so by name, or its days touch the trip's.
    public static func passIsFor(_ t: Trip, _ fields: [String: String]) -> Bool {
        func s(_ k: String) -> String { (fields[k] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = t.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !s("trip").isEmpty, s("trip").lowercased() == name { return true }
        let start = String(s("start").prefix(10)), end = String(s("end").prefix(10))
        let a = start.isEmpty ? end : start
        let b = end.isEmpty ? a : end
        return !a.isEmpty && a <= t.end && b >= t.start
    }

    // MARK: its booking mails

    private static let booking = ["booking", "booked", "reservation", "confirmation", "confirmed", "itinerary", "ticket", "tickets", "e-ticket",
                                  "voucher", "\"boarding pass\"", "\"check-in\""]
    private static let small: Set<String> = ["a", "an", "the", "to", "in", "of", "and", "for", "with", "my", "our", "trip", "holiday", "vacation", "visit",
                                             "family", "winter", "summer", "spring", "autumn", "new", "year"]

    /// The search that finds its booking mails, in Gmail's words: a booking word in the subject, one of the trip's words anywhere, and
    /// sent from 9 months before it starts to its last day. "" when the trip has no word to look for.
    public static func bookingSearch(_ t: Trip) -> String {
        func clean(_ w: String) -> String {
            let plain = String(w.map { "\"(){}:".contains($0) ? " " : $0 })
            return plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        var words: [String] = []
        for w in clean(t.name).split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init) {
            let digits = w.allSatisfy { ("0"..."9").contains($0) }
            if w.utf16.count > 2 && !digits && !small.contains(w.lowercased()) { words.append(w) }
        }
        for w in (t.words ?? "").split(separator: ",").map({ clean(String($0)) }) where !w.isEmpty { words.append(w) }
        var seen: Set<String> = []
        var said: [String] = []
        for w in words where seen.insert(w.lowercased()).inserted { said.append(w.contains(" ") ? "\"\(w)\"" : w) }
        guard !said.isEmpty else { return "" }
        func day(_ iso: String) -> String { iso.replacingOccurrences(of: "-", with: "/") }
        let from = day(Days.add(t.start, -270)), to = day(Days.add(t.end, 1))
        return "subject:(\(booking.joined(separator: " OR "))) {\(said.joined(separator: " "))} after:\(from) before:\(to)"
    }
}
