import Foundation

/// Money › In and out › Spending as the shared backend answers it (nexus desktop/backend/src/spending.rs; docs/data-format.md "Spending
/// and trips"): the one list of spending by month and by trip, in the home currency. All counting and every rule is the backend's;
/// here its answers become what the page draws, and the words for them.
public enum Spending {
    public static let trips = "trips.yaml"

    /// what an amount is in the home currency, and the day of the rate
    public struct Worth: Equatable, Sendable {
        public var amount: Double
        public var currency: String
        public var day: String
    }

    public struct Share: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var total: Double
        public var count: Int
        /// of the whole, 0...1
        public var share: Double
    }

    /// a month's or a trip's sums
    public struct Sum: Equatable, Sendable {
        public var total: Double
        public var count: Int
        public var cats: [Share]
        /// what no rate is kept for: ("JPY", 1200)
        public var uncounted: [Uncounted]
    }
    public struct Uncounted: Equatable, Sendable {
        public var currency: String
        public var amount: Double
    }

    public struct Month: Identifiable, Equatable, Sendable {
        public var month: String
        public var now: Bool
        public var sum: Sum
        public var id: String { month }
        public var name: String { Spending.monthName(month) }
    }

    public struct Trip: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var start: String
        public var end: String
        public var currency: String
        public var days: Int
        public var soFar: Int
        /// the average a day; nil before it starts
        public var day: Double?
        public var now: Bool
        public var sum: Sum
        /// its place's clock, as an IANA zone
        public var zone: String? = nil
        /// more words its booking mails hold, with commas between
        public var words: String? = nil
        /// the task with its packing list
        public var packing: String? = nil
        /// the mail conversations he said aren't this trip's
        public var mailsHidden: [String] = []
        /// what the trip's page works with
        public var rules: TripRules.Trip { TripRules.Trip(name: name, start: start, end: end, zone: zone, words: words) }
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: String
        public var date: String
        public var what: String
        public var amount: Double
        public var currency: String
        public var category: String
        public var categoryName: String
        public var worth: Worth?
        public var counted: Bool
        public var trip: String?
        public var tripName: String?
        public var photo: String?
    }

    public struct Page: Equatable, Sendable {
        public var today: String
        public var home: String
        public var month: String?
        public var trip: String?
        public var months: [Month]
        public var trips: [Trip]
        public var list: [Entry]
        public var categories: [UniMoney.Category]
    }

    /// What a line or a receipt says, before anything is logged.
    public struct Reading: Equatable, Sendable {
        public var amount: Double?
        public var currency: String
        public var what: String
        public var date: String
        public var category: String
        public var categoryName: String
        public var trip: String?
        public var tripName: String?
        public var worth: Worth?
        public var home: String
        /// a receipt's parts to check: "amount", "currency", "date", "what", "category"
        public var unsure: Set<String>
    }

    // MARK: reading the answers

    public static func page(_ v: JSONValue) -> Page? {
        guard let home = v["home"]?.string, let months = v["months"]?.array else { return nil }
        return Page(today: v["today"]?.string ?? "", home: home, month: v["month"]?.string, trip: v["trip"]?.string,
                    months: months.compactMap(month), trips: (v["trips"]?.array ?? []).compactMap(trip),
                    list: (v["list"]?.array ?? []).compactMap(entry),
                    categories: (v["categories"]?.array ?? []).compactMap { c in
                        guard let id = c["id"]?.string else { return nil }
                        return UniMoney.Category(id: id, name: c["name"]?.string ?? id)
                    })
    }

    private static func sum(_ v: JSONValue) -> Sum {
        var cats: [Share] = []
        for c in v["cats"]?.array ?? [] {
            guard let id = c["id"]?.string else { continue }
            let share: Double = c["share"]?.number ?? 0
            cats.append(Share(id: id, name: c["name"]?.string ?? id, total: c["total"]?.number ?? 0, count: Int(c["count"]?.number ?? 0), share: min(1, max(0, share))))
        }
        var un: [Uncounted] = []
        for (k, n) in v["uncounted"]?.object ?? [] {
            if let n = n.number, n != 0 { un.append(Uncounted(currency: k, amount: n)) }
        }
        un.sort { $0.currency < $1.currency }
        return Sum(total: v["total"]?.number ?? 0, count: Int(v["count"]?.number ?? 0), cats: cats, uncounted: un)
    }

    private static func month(_ v: JSONValue) -> Month? {
        guard let m = v["month"]?.string else { return nil }
        return Month(month: m, now: v["now"]?.bool ?? false, sum: sum(v))
    }

    private static func trip(_ v: JSONValue) -> Trip? {
        guard let id = v["id"]?.string else { return nil }
        func filled(_ k: String) -> String? { v[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
        return Trip(id: id, name: v["name"]?.string ?? id, start: v["start"]?.string ?? "", end: v["end"]?.string ?? "",
                    currency: v["currency"]?.string ?? "", days: Int(v["days"]?.number ?? 0), soFar: Int(v["soFar"]?.number ?? 0),
                    day: v["day"]?.number, now: v["now"]?.bool ?? false, sum: sum(v), zone: filled("zone"), words: filled("words"),
                    packing: filled("packing"), mailsHidden: (v["mails_hidden"]?.array ?? []).compactMap(\.string))
    }

    private static func worth(_ v: JSONValue?) -> Worth? {
        guard let v, let n = v["amount"]?.number else { return nil }
        return Worth(amount: n, currency: v["currency"]?.string ?? "", day: v["day"]?.string ?? "")
    }

    private static func entry(_ v: JSONValue) -> Entry? {
        guard let id = v["id"]?.string, let n = v["amount"]?.number else { return nil }
        let cat: String = v["category"]?.string ?? "other"
        return Entry(id: id, date: v["date"]?.string ?? "", what: v["what"]?.string ?? "", amount: n, currency: v["currency"]?.string ?? "",
                     category: cat, categoryName: v["categoryName"]?.string ?? cat, worth: worth(v["worth"]),
                     counted: v["counted"]?.number != nil, trip: v["trip"]?["id"]?.string, tripName: v["trip"]?["name"]?.string,
                     photo: v["photo"]?.string)
    }

    /// `spendRead`'s answer; nil when it isn't money spent (the backend's null).
    public static func reading(_ v: JSONValue) -> Reading? {
        guard let cur = v["currency"]?.string ?? v["home"]?.string else { return nil }
        var unsure: Set<String> = []
        if let sure = v["sure"] {
            for k in ["amount", "currency", "date", "what", "category"] where sure[k]?.bool != true { unsure.insert(k) }
        }
        let cat: String = v["category"]?.string ?? "other"
        return Reading(amount: v["amount"]?.number, currency: cur, what: v["what"]?.string ?? "", date: v["date"]?.string ?? "", category: cat,
                       categoryName: v["categoryName"]?.string ?? cat, trip: v["trip"]?["id"]?.string, tripName: v["trip"]?["name"]?.string,
                       worth: worth(v["worth"]), home: v["home"]?.string ?? cur, unsure: unsure)
    }

    // MARK: what is sent

    /// A device's own rates for every command that turns money: {day, rates}.
    public static func rates(_ r: TravelMoney.Rates) -> JSONValue {
        .object([("day", .string(r.day)), ("rates", .object(r.rates.sorted { $0.key < $1.key }.map { ($0.key, .number($0.value)) }))])
    }

    // MARK: words

    /// "¥1,200", "₹690", "$12.50"
    public static func money(_ n: Double, _ currency: String) -> String { TravelMoney.money(n, currency) }

    /// "January 2027"
    public static func monthName(_ m: String) -> String {
        let p = m.split(separator: "-")
        guard p.count == 2, let n = Int(p[1]), (1...12).contains(n) else { return m }
        return "\(UniMoney.monthNames[n - 1]) \(p[0])"
    }

    /// "Lunch · ¥1,200 · ₹690 · Food · Japan": the line he typed as it will be logged
    public static func words(_ r: Reading) -> String {
        var out: [String] = []
        if !r.what.isEmpty { out.append(title(r.what)) }
        if let n = r.amount { out.append(money(n, r.currency)) }
        if let w = r.worth, w.currency != r.currency { out.append(money(w.amount, w.currency)) }
        out.append(r.categoryName)
        if let t = r.tripName { out.append(t) }
        return out.joined(separator: " · ")
    }

    /// its first letter large, the rest as he typed it
    public static func title(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// "¥3,000 and 20 CHF aren't counted: there is no rate for them."; nil when everything is.
    public static func uncounted(_ s: Sum) -> String? {
        guard !s.uncounted.isEmpty else { return nil }
        let said: String = s.uncounted.map { money($0.amount, $0.currency) }.joined(separator: " and ")
        return "\(said) not in this total: there was no rate for it."
    }

    /// "12 things", "12 things, ₹850 a day"
    public static func detail(_ s: Sum, day: Double? = nil, home: String) -> String {
        let n: String = s.count == 1 ? "1 thing" : "\(s.count) things"
        guard let day else { return n }
        return "\(n), \(money(day, home)) a day"
    }

    /// "28 Dec to 9 Jan, day 6 of 13"
    public static func when(_ t: Trip) -> String {
        let span = "\(Days.label(t.start)) to \(Days.label(t.end))"
        if t.now { return "\(span), day \(t.soFar) of \(t.days)" }
        return "\(span), \(t.days) day\(t.days == 1 ? "" : "s")"
    }

    /// What joining a trip did, after the change's own words: "3 entries joined it, 1 left."
    public static func joined(_ v: JSONValue) -> String? {
        let on = Int(v["joined"]?.number ?? 0), off = Int(v["left"]?.number ?? 0)
        func n(_ k: Int) -> String { k == 1 ? "1 entry" : "\(k) entries" }
        switch (on, off) {
        case (0, 0): return nil
        case (_, 0): return "\(n(on)) joined it"
        case (0, _): return "\(n(off)) left it"
        default: return "\(n(on)) joined it, \(off) left"
        }
    }

    public struct Day: Identifiable, Equatable, Sendable {
        public var date: String
        public var entries: [Entry]
        public var id: String { date }
    }
    /// The list by day, in the order it came (newest first).
    public static func days(_ list: [Entry]) -> [Day] {
        var out: [Day] = []
        for e in list {
            if let last = out.indices.last, out[last].date == e.date { out[last].entries.append(e) } else { out.append(Day(date: e.date, entries: [e])) }
        }
        return out
    }

    /// The currencies to pick from: this one, home, the trips', then the common ones, each once.
    public static func currencies(_ own: String, _ page: Page?) -> [String] {
        var out: [String] = []
        for c in [own, page?.home ?? ""] + (page?.trips.map(\.currency) ?? []) + TravelMoney.common where !c.isEmpty && !out.contains(c) { out.append(c) }
        return out
    }
}
