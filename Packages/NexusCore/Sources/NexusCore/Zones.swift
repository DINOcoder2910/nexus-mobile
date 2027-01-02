import Foundation

/// A time in one place as another place's clock reads it (the laptop's desktop/src/zones.ts; the rules and answers both share are
/// Fixtures/shared/time-zone.json). A zone is its IANA name ("America/New_York"); one nobody knows gives nil.
public enum Zones {
    public struct Place: Identifiable, Equatable, Sendable {
        public let zone: String
        public let name: String
        public var id: String { zone }
    }

    /// A moment on a place's clock. `days`: how many dates on from the date asked.
    public struct Clock: Equatable, Sendable {
        public let day: String
        /// "HH:MM"
        public let time: String
        public let days: Int
        public var minutes: Int { Zones.minutes(time) ?? 0 }
    }

    public static let places: [Place] = [
        ("America/New_York", "New York"), ("America/Chicago", "Chicago"), ("America/Denver", "Denver"), ("America/Phoenix", "Phoenix"),
        ("America/Los_Angeles", "Los Angeles"), ("America/Anchorage", "Anchorage"), ("Pacific/Honolulu", "Honolulu"),
        ("America/Puerto_Rico", "Puerto Rico"), ("America/Toronto", "Toronto"), ("America/Vancouver", "Vancouver"),
        ("America/Mexico_City", "Mexico City"), ("America/Sao_Paulo", "São Paulo"), ("Europe/London", "London"), ("Europe/Paris", "Paris"),
        ("Europe/Berlin", "Berlin"), ("Europe/Amsterdam", "Amsterdam"), ("Europe/Zurich", "Zurich"), ("Europe/Madrid", "Madrid"),
        ("Europe/Istanbul", "Istanbul"), ("Africa/Cairo", "Cairo"), ("Africa/Johannesburg", "Johannesburg"), ("Asia/Riyadh", "Riyadh"),
        ("Asia/Dubai", "Dubai"), ("Asia/Karachi", "Karachi"), ("Asia/Kolkata", "India"), ("Asia/Kathmandu", "Kathmandu"),
        ("Asia/Dhaka", "Dhaka"), ("Asia/Bangkok", "Bangkok"), ("Asia/Singapore", "Singapore"), ("Asia/Hong_Kong", "Hong Kong"),
        ("Asia/Shanghai", "Shanghai"), ("Asia/Seoul", "Seoul"), ("Asia/Tokyo", "Japan"), ("Australia/Sydney", "Sydney"),
        ("Pacific/Auckland", "Auckland")
    ].map { Place(zone: $0.0, name: $0.1) }

    /// The zone most of a US state keeps.
    public static let states: [String: String] = {
        let of: [(String, String)] = [
            ("America/New_York", "CT DC DE FL GA IN KY MA MD ME MI NC NH NJ NY OH PA RI SC VA VT WV"),
            ("America/Chicago", "AL AR IA IL KS LA MN MO MS ND NE OK SD TN TX WI"),
            ("America/Denver", "CO ID MT NM UT WY"),
            ("America/Phoenix", "AZ"),
            ("America/Los_Angeles", "CA NV OR WA"),
            ("America/Anchorage", "AK"),
            ("Pacific/Honolulu", "HI"),
            ("America/Puerto_Rico", "PR")
        ]
        var out: [String: String] = [:]
        for (zone, codes) in of { for c in codes.split(separator: " ") { out[String(c)] = zone } }
        return out
    }()

    /// Names some devices still give for a zone of the list.
    private static let older = ["Asia/Calcutta": "Asia/Kolkata", "Asia/Katmandu": "Asia/Kathmandu", "Asia/Dacca": "Asia/Dhaka"]

    /// "New York", "India"; a zone not on the list by its own last word ("Buenos Aires").
    public static func placeName(_ zone: String) -> String {
        let z = older[zone] ?? zone
        if let p = places.first(where: { $0.zone == z }) { return p.name }
        return (z.split(separator: "/").last.map(String.init) ?? z).replacingOccurrences(of: "_", with: " ")
    }

    /// "MA" → "America/New_York"; nil for a place outside the US.
    public static func stateZone(_ state: String?) -> String? {
        guard let state else { return nil }
        return states[state.trimmingCharacters(in: .whitespaces).uppercased()]
    }

    /// The places whose name or zone holds the words, for the picker.
    public static func find(_ words: String) -> [Place] {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "_", with: " ") }
        let w = plain(words.trimmingCharacters(in: .whitespaces))
        return w.isEmpty ? places : places.filter { plain($0.name).contains(w) || plain($0.zone).contains(w) }
    }

    /// The time `day` `time` in `from`, on `to`'s clock. In the hour the clocks skip it counts on past it; in the hour that comes twice
    /// it is the first (both worked out here: Calendar's own answers for them differ between systems).
    public static func convert(day: String, time: String, from: String, to: String) -> Clock? {
        guard let at = moment(day: day, time: time, zone: from) else { return nil }
        return clock(at, zone: to, from: day)
    }

    /// The moment a place's clock shows `time` on `day`.
    public static func moment(day: String, time: String, zone: String) -> Date? {
        guard let z = tz(zone), Days.isIso(day), let m = minutes(time) else { return nil }
        let wall = Double(Days.between(epoch, day) * 86400 + m * 60)
        // the clock's distance from UTC the day before and the day after: they differ only around a change of the clocks
        let before = offset(z, wall - 86400), after = offset(z, wall + 86400)
        let first = wall - before
        if offset(z, first) == before { return Date(timeIntervalSince1970: first) }
        let second = wall - after
        if offset(z, second) == after { return Date(timeIntervalSince1970: second) }
        return Date(timeIntervalSince1970: first)
    }

    /// A moment on a place's clock; `days` counts from the date `from`.
    public static func clock(_ at: Date, zone: String, from: String) -> Clock? {
        guard let z = tz(zone), Days.isIso(from) else { return nil }
        let wall = Int((at.timeIntervalSince1970 + Double(z.secondsFromGMT(for: at))).rounded(.down))
        let n = Int((Double(wall) / 86400).rounded(.down)), m = (wall - n * 86400) / 60
        let day = Days.add(epoch, n)
        return Clock(day: day, time: String(format: "%02d:%02d", m / 60, m % 60), days: Days.between(from, day))
    }

    /// Whether two places' clocks agree at noon that day; false when either is unknown.
    public static func sameClock(_ a: String, _ b: String, day: String) -> Bool {
        convert(day: day, time: "12:00", from: a, to: b) == Clock(day: day, time: "12:00", days: 0)
    }

    /// How many minutes a place's clock is ahead of the one here at noon that day (behind: below nought), for a column of hours beside
    /// his own. Nil where the two agree, or one is unknown.
    public static func shift(_ zone: String, here: String, day: String) -> Int? {
        guard let c = convert(day: day, time: "12:00", from: here, to: zone) else { return nil }
        let n = c.days * 1440 + c.minutes - 720
        return n == 0 ? nil : n
    }

    /// "9:30am in New York"; another day there is named: "Tue 9:30pm in New York".
    public static func inWords(day: String, time: String, from: String, to: String) -> String? {
        guard let c = convert(day: day, time: time, from: from, to: to) else { return nil }
        return said(c, beside: day) + " in " + placeName(to)
    }

    /// An event's start to end on the other place's clock: "Tue 9:30pm to 10:20pm in New York". `here` is the zone he is in, whose day
    /// needs no name. Nil where that place has the same clock.
    public static func spanWords(start: Date, end: Date, zone: String, here: String) -> String? {
        guard let mine = clock(start, zone: here, from: epoch), !sameClock(zone, here, day: mine.day),
              let a = clock(start, zone: zone, from: mine.day), let b = clock(end, zone: zone, from: mine.day) else { return nil }
        let to = end > start ? " to " + said(b, beside: a.day) : ""
        return said(a, beside: mine.day) + to + " in " + placeName(zone)
    }

    /// When a deadline's last minute there comes here: "11:59pm in New York is Wed 6 Jan, 1:59pm here". Nil with the same clock.
    public static func closesWords(day: String, zone: String, here: String) -> String? {
        guard let c = convert(day: day, time: "23:59", from: zone, to: here), !sameClock(zone, here, day: day) else { return nil }
        return "11:59pm in \(placeName(zone)) is \(Days.label(c.day)), \(AppsResults.clockAp(c.time)) here"
    }

    /// Is that day, over here, still going on there: a New York deadline is open until the next afternoon in Japan.
    public static func stillThere(day: String, zone: String, now: Date = Date()) -> Bool {
        guard let c = clock(now, zone: zone, from: day) else { return false }
        return c.day <= day
    }

    // MARK: its parts

    private static let epoch = "1970-01-01"

    private static func tz(_ zone: String) -> TimeZone? { zone.isEmpty ? nil : TimeZone(identifier: zone) }

    private static func offset(_ z: TimeZone, _ at: Double) -> Double { Double(z.secondsFromGMT(for: Date(timeIntervalSince1970: at))) }

    private static func said(_ c: Clock, beside day: String) -> String {
        (c.day == day ? "" : Days.shortDay(c.day) + " ") + AppsResults.clockAp(c.time)
    }

    private static func minutes(_ time: String) -> Int? {
        let p = time.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 2, let h = p[0], let m = p[1], (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }
}
