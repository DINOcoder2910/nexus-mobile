import Foundation

/// Money › University: what each school costs, what pays for the picked one, and the monthly budget with its spending. The shared
/// backend answers `uniMoney` from `income/university.yaml` (nexus desktop/backend unimoney.rs, docs/data-format.md "University
/// money") and does all the counting; this reads that answer for Sources/Money/UniversityView.swift, and holds the words and the
/// order of the schools (the laptop's desktop/src/income/University.tsx).
public enum UniMoney {
    public static let file = "income/university.yaml"

    public struct Category: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    /// A category in one month: spent, and what was planned for it.
    public struct Line: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        /// the plan as he typed it, in its own currency
        public var plan: Double?
        public var currency: String
        /// the plan in the budget's currency; nil when there is none, or it can't be turned into it
        public var planned: Double?
        public var spent: Double
        public var left: Double?
        /// on this month's budget (else only spent on)
        public var budgeted: Bool

        /// how much of the plan is used, 0 to 1; nil without one
        public var share: Double? { planned.flatMap { $0 > 0 ? min(1, max(0, spent / $0)) : nil } }
        public var over: Bool { (left ?? 0) < 0 }
    }

    /// Something spent, or something side income brought in.
    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: String
        public var earned: Bool
        public var date: String
        public var amount: Double
        public var currency: String
        public var what: String
        public var category: String
    }

    public struct Month: Identifiable, Equatable, Sendable {
        /// YYYY-MM
        public var month: String
        public var now: Bool
        public var spent: Double
        public var earned: Double
        public var planned: Double?
        public var left: Double?
        public var days: Int
        /// what is left, a day
        public var day: Double?
        public var lines: [Line]
        /// newest first
        public var list: [Entry]
        /// sums no rate turns into the budget's currency
        public var uncounted: [(String, Double)]
        public var id: String { month }

        public static func == (a: Month, b: Month) -> Bool { a.month == b.month && a.spent == b.spent && a.left == b.left && a.lines == b.lines && a.list == b.list }

        /// "December 2026"
        public var name: String {
            let p = month.split(separator: "-").compactMap { Int($0) }
            guard p.count == 2, (1...12).contains(p[1]) else { return month }
            return "\(UniMoney.monthNames[p[1] - 1]) \(p[0])"
        }
    }

    /// One thing that pays: `family`, `savings`, `scholarships`, `work` or `side`.
    public struct Source: Identifiable, Equatable, Sendable {
        public var id: String
        /// a year, in dollars
        public var year: Double?
        /// as he typed it
        public var amount: Double?
        public var currency: String
        /// what side income brought in altogether ("$14.50 + ₹200")
        public var earned: String?

        /// the ones he fills in himself
        public var own: Bool { ["family", "savings", "scholarships"].contains(id) }
        public var name: String {
            switch id {
            case "family": return "Family"
            case "savings": return "Savings"
            case "scholarships": return "Other scholarships"
            case "work": return "Work-study"
            default: return "Side income so far"
            }
        }
        public var hint: String {
            switch id {
            case "family": return "What they can put in each year"
            case "savings": return "All of it, shared over the years"
            case "scholarships": return "From outside the school, a year"
            case "work": return "Earned in term time"
            default: return earned.map { "\($0) in all, shared over the years" } ?? "What Money has logged: nothing yet"
            }
        }
    }

    public struct Pays: Equatable, Sendable {
        public var school: Category?
        /// he said yes to it in Applications
        public var going = false
        public var years = 4
        public var cost: Double?
        public var grants: Double?
        public var net: Double?
        public var sources: [Source] = []
        public var paid = 0.0
        public var left: Double?
        public var over: Double?
        public var loans: Double?
        public var uncounted = ""
    }

    public struct Page: Equatable, Sendable {
        public var currency: String
        /// rupees to a dollar, set by hand, and the day he set it
        public var rate: Double?
        public var rateDay: String?
        public var pays: Pays
        /// his budget's categories, then the ones offered
        public var categories: [Category]
        public var suggest: [Category]
        /// newest first; this month is always there
        public var months: [Month]

        /// every category an entry can go in
        public var all: [Category] {
            var seen: Set<String> = []
            return (categories + suggest + [Category(id: "other", name: "Other")]).filter { seen.insert($0.id).inserted }
        }
        public func name(of category: String) -> String {
            all.first { $0.id == category }?.name ?? months.flatMap(\.lines).first { $0.id == category }?.name ?? category.replacingOccurrences(of: "-", with: " ")
        }
        /// a dollar amount in rupees, once there is a rate
        public func rupees(_ usd: Double?) -> String? {
            guard let rate, let usd, usd > 0 else { return nil }
            return UniMoney.money((usd * rate).rounded(), "INR")
        }
    }

    // MARK: reading

    public static func page(_ v: JSONValue) -> Page? {
        guard let months = v["months"]?.array, let pays = v["pays"] else { return nil }
        return Page(currency: str(v, "currency", "USD"), rate: v["rate"]?["inr_per_usd"]?.number, rateDay: v["rate"]?["day"]?.string, pays: self.pays(pays),
                    categories: categories(v["categories"]), suggest: categories(v["suggest"]), months: months.map(month))
    }

    private static func str(_ v: JSONValue, _ k: String, _ none: String = "") -> String { v[k]?.string ?? none }
    private static func categories(_ v: JSONValue?) -> [Category] {
        (v?.array ?? []).compactMap { c in c["id"]?.string.map { Category(id: $0, name: str(c, "name", $0)) } }
    }
    private static func sums(_ v: JSONValue?) -> [(String, Double)] { (v?.object ?? []).compactMap { k, n in n.number.map { (k, $0) } }.filter { $0.1 != 0 } }
    private static func month(_ v: JSONValue) -> Month {
        let lines = (v["cats"]?.array ?? []).compactMap { c -> Line? in
            guard let id = c["id"]?.string else { return nil }
            return Line(id: id, name: str(c, "name", id), plan: c["plan"]?.number, currency: str(c, "currency", "USD"), planned: c["planned"]?.number,
                        spent: c["spent"]?.number ?? 0, left: c["left"]?.number, budgeted: c["in"]?.bool == true)
        }
        let list = (v["list"]?.array ?? []).enumerated().map { i, e in
            Entry(id: str(e, "id", "e\(i)"), earned: e["kind"]?.string == "earned", date: str(e, "date"), amount: e["amount"]?.number ?? 0,
                  currency: str(e, "currency", "USD"), what: str(e, "what"), category: str(e, "category"))
        }
        var un = sums(v["uncounted"])
        for (k, n) in sums(v["uncountedIn"]) {
            if let i = un.firstIndex(where: { $0.0 == k }) { un[i].1 += n } else { un.append((k, n)) }
        }
        return Month(month: str(v, "month"), now: v["now"]?.bool == true, spent: v["spent"]?.number ?? 0, earned: v["earned"]?.number ?? 0, planned: v["planned"]?.number,
                     left: v["left"]?.number, days: Int(v["days"]?.number ?? 0), day: v["day"]?.number, lines: lines, list: list, uncounted: un)
    }
    private static func pays(_ v: JSONValue) -> Pays {
        var p = Pays()
        if let s = v["school"], let id = s["id"]?.string {
            p.school = Category(id: id, name: str(s, "name", id))
            p.going = s["going"]?.bool == true
        }
        p.years = Int(v["years"]?.number ?? 4)
        p.cost = v["cost"]?.number; p.grants = v["grants"]?.number; p.net = v["net"]?.number
        p.paid = v["paid"]?.number ?? 0; p.left = v["left"]?.number; p.over = v["over"]?.number; p.loans = v["loans"]?.number
        p.uncounted = money(sums(v["uncounted"]))
        p.sources = (v["lines"]?.array ?? []).compactMap { l in
            guard let k = l["k"]?.string else { return nil }
            let got = money(sums(l["earned"]))
            // work-study shows only when the offer has some
            if k == "work", l["year"]?.number == nil { return nil }
            return Source(id: k, year: l["year"]?.number, amount: l["amount"]?.number, currency: str(l, "currency", "USD"), earned: got.isEmpty ? nil : got)
        }
        return p
    }

    // MARK: amounts

    /// "$12.50", "−$12,000", "₹8,50,000" (rupees grouped as in India), "30 CHF"
    public static func money(_ n: Double, _ currency: String = "USD") -> String {
        let cents = Int((abs(n) * 100).rounded())
        let pennies = cents % 100 == 0 ? "" : "." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
        let minus = n < 0 && cents > 0 ? "−" : ""
        let said = MoneyMap.grouped(cents / 100, indian: currency == "INR") + pennies
        guard let sign = ["USD": "$", "EUR": "€", "GBP": "£", "INR": "₹"][currency] else { return "\(minus)\(said) \(currency)" }
        return minus + sign + said
    }
    public static func money(_ sums: [(String, Double)]) -> String { sums.filter { $0.1 != 0 }.map { money($0.1, $0.0) }.joined(separator: " + ") }

    public enum Typed: Equatable, Sendable { case none, bad, amount(Double, String) }
    /// An amount as typed: "₹20,000", "900", "$12.50", "20000 rs"; with no sign it is in `currency`. Nothing typed is `.none`.
    public static func typed(_ text: String, _ currency: String) -> Typed {
        let low = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.isEmpty { return .none }
        var cur = currency, rest = low
        for (sign, code) in [("₹", "INR"), ("inr", "INR"), ("rs.", "INR"), ("rs", "INR"), ("$", "USD"), ("usd", "USD"), ("€", "EUR"), ("eur", "EUR"), ("£", "GBP"), ("gbp", "GBP"), ("¥", "JPY"), ("円", "JPY"), ("jpy", "JPY"), ("yen", "JPY")] where rest.contains(sign) {
            cur = code
            rest = rest.replacingOccurrences(of: sign, with: "")
        }
        rest = rest.replacingOccurrences(of: " ", with: "")
        if rest == "0" { return .amount(0, cur) }
        guard let n = MoneyMap.typedAmount(rest) else { return .bad }
        return .amount(n, cur)
    }

    // MARK: words

    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// The month's one figure and the words after it: "$310" "left, about $44.29 a day".
    public static func headline(_ m: Month, _ currency: String) -> (figure: String, words: String, over: Bool) {
        guard let left = m.left else { return (money(m.spent, currency), "spent", false) }
        if left < 0 { return (money(-left, currency), "over the plan", true) }
        return (money(left, currency), "left" + (m.day.map { ", about \(money($0, currency)) a day" } ?? ""), false)
    }
    /// The line under it: "$90 spent of $400 planned. 7 days to go. $12 came in."
    public static func detail(_ m: Month, _ currency: String) -> String {
        var out: [String] = []
        if m.left != nil {
            out.append("\(money(m.spent, currency)) spent of \(money(m.planned ?? 0, currency)) planned.")
            if m.now { out.append("\(m.days) day\(m.days == 1 ? "" : "s") to go.") }
        }
        if m.earned > 0 { out.append("\(money(m.earned, currency)) came in.") }
        return out.joined(separator: " ")
    }
    /// why a sum isn't counted, or nil when they all are
    public static func uncounted(_ said: String, rate: Double?) -> String? {
        guard !said.isEmpty else { return nil }
        let rupees = said.contains("₹") && rate == nil
        return "\(said) isn’t counted yet: " + (rupees ? "fill in what $1 is in rupees first." : "only dollars and rupees turn into each other here.")
    }
    public static func day(_ iso: String, today: String) -> String {
        iso == today ? "Today" : iso == Days.add(today, -1) ? "Yesterday" : Days.label(iso)
    }

    // MARK: the schools

    /// The schools that said yes, the one he is going to first and then the cheapest; and the ones still to hear from, the soonest first.
    public static func schools(_ all: [School]) -> (offers: [School], waiting: [School]) {
        let open = all.filter { s in
            let r = AppsResults.decision(s.raw)?.result
            return s.applying && !s.dropped && r != "denied" && r != "withdrawn"
        }
        func net(_ s: School) -> Double { AppsResults.offer(s.raw)?.net ?? .infinity }
        func day(_ s: School) -> String { AppsResults.resultsDay(s.raw)?.on ?? s.deadline ?? "9999" }
        let offers = open.filter { AppsResults.offer($0.raw) != nil || AppsResults.decision($0.raw)?.result == "admitted" }
        let ids = Set(offers.map(\.id))
        return (offers.sorted { a, b in
            if isGoing(a) != isGoing(b) { return isGoing(a) }
            return net(a) != net(b) ? net(a) < net(b) : a.short < b.short
        }, open.filter { !ids.contains($0.id) }.sorted { day($0) != day($1) ? day($0) < day($1) : $0.short < $1.short })
    }
    /// he said yes to it (`committed:`)
    public static func isGoing(_ s: School) -> Bool {
        guard let c = s.raw["committed"], !c.isNull else { return false }
        return c.bool != false
    }
    /// when a school answers, in a few words
    public static func answer(_ s: School) -> String {
        if let d = AppsResults.decision(s.raw) { return AppsResults.label(d.result) }
        if let r = AppsResults.resultsDay(s.raw) { return "Results \(Days.label(r.on))" }
        if s.applied != nil { return "Applied, waiting" }
        guard let d = s.deadline else { return "Not sent yet" }
        let round = s.round.map { (Apps.roundNames[$0] ?? $0.uppercased()) + ", " } ?? ""
        return round + "due \(Days.label(d))"
    }
}
