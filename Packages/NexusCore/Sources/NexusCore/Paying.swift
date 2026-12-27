import Foundation

/// Money › What I pay for: the answer of the shared backend's `paying` (nexus paying.rs, core/src/paying.rs; docs/data-format.md "What I
/// pay for") as the page's rows and words, what the form for one sends to `payingSet`, and the notices before a charge as this
/// device's reminders. The rules (what is on, its next charge, the totals, when to tell him) are all the backend's.
public enum Paying {
    /// the one file (it syncs, so the list needs no hub)
    public static let file = "income/subscriptions.yaml"

    /// how many days before a charge he is told: `usual` is the backend's own (a trial 2, a yearly plan 7, the others never)
    public enum Remind: Hashable, Sendable {
        case usual, off, days(Int)
        var json: JSONValue {
            switch self {
            case .usual: return .null
            case .off: return .string("off")
            case .days(let n): return .number(Double(n))
            }
        }
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public var id = "", name = "", plan = ""
        public var amount: Double?
        public var currency = "", every = "", everyWords = "", next = ""
        public var days: Int?
        /// the day the free trial ends
        public var trial = ""
        public var year: Double?
        /// the price before this one
        public var was: Double?
        /// its newest email's conversation in Gmail
        public var mail = ""
        public var manage = ""
        public var fromMail = false
        /// whose account it is, when its email went to someone else
        public var to = ""
        public var mine: Bool?
        public var remind = Remind.usual
        /// days before the charge he will be told; nil: never
        public var tells: Int?
        public var heard = "", ended = "", failed = ""
        public var needs: [String] = []
    }

    public struct Charge: Identifiable, Equatable, Sendable {
        public var id: String { row + " " + day }
        public let row: String, name: String, day: String
        public let days: Int
        public let amount: Double?
        public let currency: String
        public let trial: Bool
    }

    public struct Note: Identifiable, Equatable, Sendable {
        public var id: String { kind + ":" + row }
        public let kind: String, row: String, words: String
    }

    public struct Hidden: Identifiable, Equatable, Sendable {
        public let id: String, name: String
    }

    public struct Page: Equatable, Sendable {
        public var trials: [Row] = [], on: [Row] = [], others: [Row] = [], quiet: [Row] = [], stopped: [Row] = []
        public var hidden: [Hidden] = []
        /// "₹30,600 a year · about ₹2,550 a month · 6 subscriptions"
        public var total = ""
        /// what the total leaves out, in a line ("" when nothing)
        public var notCounted = ""
        public var soon: [Charge] = []
        public var soonSum = ""
        public var notes: [Note] = []
        /// when the mail was last read (ms), as this device knows it
        public var readAt: Double?
        public var isEmpty: Bool { trials.isEmpty && on.isEmpty && others.isEmpty && quiet.isEmpty && stopped.isEmpty && hidden.isEmpty }
        public func row(_ id: String) -> Row? { (trials + on + others + quiet + stopped).first { $0.id == id } }
    }

    // MARK: reading the answer

    private static func text(_ v: JSONValue, _ k: String) -> String { v[k]?.string ?? "" }
    private static func whole(_ v: JSONValue?) -> Int? { v?.number.map { Int($0.rounded()) } }

    public static func row(_ v: JSONValue) -> Row? {
        guard let id = v["id"]?.string, !id.isEmpty else { return nil }
        var r = Row()
        r.id = id
        r.name = text(v, "name")
        r.plan = text(v, "plan")
        r.amount = v["amount"]?.number
        r.currency = text(v, "currency")
        r.every = text(v, "every")
        r.everyWords = text(v, "everyWords")
        r.next = text(v, "next")
        r.days = whole(v["days"])
        r.trial = text(v, "trial")
        r.year = v["year"]?.number
        r.was = v["was"]?["amount"]?.number
        r.mail = text(v, "mail")
        r.manage = text(v, "manage")
        r.fromMail = text(v, "from") == "mail"
        r.to = text(v, "to")
        r.mine = v["mine"]?.bool
        if let n = whole(v["remind"]) { r.remind = .days(n) } else if text(v, "remind") == "off" { r.remind = .off }
        r.tells = whole(v["tells"])
        r.heard = text(v, "heard")
        r.ended = text(v, "ended")
        r.failed = text(v, "failed")
        r.needs = (v["needs"]?.array ?? []).compactMap(\.string)
        return r
    }

    /// nil when the answer isn't one (an older core)
    public static func page(_ v: JSONValue) -> Page? {
        guard let totals = v["totals"], v["on"]?.array != nil else { return nil }
        func rows(_ k: String) -> [Row] { (v[k]?.array ?? []).compactMap(row) }
        var p = Page()
        p.trials = rows("trials")
        p.on = rows("on")
        p.others = rows("others")
        p.quiet = rows("quiet")
        p.stopped = rows("stopped")
        p.hidden = (v["hiddenRows"]?.array ?? []).map { Hidden(id: text($0, "id"), name: text($0, "name")) }
        p.total = totalWords(totals)
        p.notCounted = notCountedWords(totals["notCounted"]?.array ?? [])
        p.soon = (v["soon"]?["items"]?.array ?? []).map { c in
            Charge(row: text(c, "id"), name: text(c, "name"), day: text(c, "day"), days: whole(c["days"]) ?? 0, amount: c["amount"]?.number,
                   currency: text(c, "currency"), trial: c["trial"]?.bool ?? false)
        }
        p.soonSum = soonWords(v["soon"] ?? .null)
        // a trial has its own place and a new price is on its row: these are the ones nothing else on the page says
        p.notes = (v["notes"]?.array ?? []).map { Note(kind: text($0, "kind"), row: text($0, "id"), words: text($0, "words")) }
            .filter { ["failed", "charged", "twice"].contains($0.kind) }
        p.readAt = v["read"]?["at"]?.number
        return p
    }

    // MARK: words

    /// "₹1,20,000", "$9.99", "AED 20": as the backend says it
    public static func money(_ n: Double, _ currency: String) -> String {
        let cents = Int((abs(n) * 100).rounded())
        let part = cents % 100
        var said = MoneyMap.grouped(cents / 100, indian: currency == "INR")
        if part != 0 { said += part < 10 ? ".0\(part)" : ".\(part)" }
        guard let sign = ["USD": "$", "EUR": "€", "GBP": "£", "INR": "₹"][currency] else { return currency.isEmpty ? said : "\(currency) \(said)" }
        return sign + said
    }

    private static func sums(_ v: JSONValue?, round: Bool) -> String {
        var parts: [String] = []
        for (cur, n) in v?.object ?? [] {
            guard let n = n.number else { continue }
            parts.append(money(round ? n.rounded() : n, cur))
        }
        return parts.joined(separator: " + ")
    }

    private static func totalWords(_ t: JSONValue) -> String {
        let n = whole(t["count"]) ?? 0
        let count = "\(n) \(n == 1 ? "subscription" : "subscriptions")"
        var year = sums(t["year"], round: true), month = sums(t["month"], round: true)
        // one figure when every currency could be turned into the main one, else each currency's own
        let left = (t["notCounted"]?.array ?? []).contains { text($0, "why") == "rate" }
        if !left, let j = t["joined"], let y = j["year"]?.number, let m = j["month"]?.number {
            year = money(y.rounded(), text(j, "currency"))
            month = money(m.rounded(), text(j, "currency"))
        }
        if year.isEmpty { return count }
        return "\(year) a year · about \(month) a month · \(count)"
    }

    private static func notCountedWords(_ list: [JSONValue]) -> String {
        var said: [String] = []
        for x in list {
            switch text(x, "why") {
            case "amount": said.append("\(text(x, "name")) (no price yet)")
            case "every": said.append("\(text(x, "name")) (how often isn’t known)")
            // a trial has its own place, and one with no rate is in its own currency's sum
            default: break
            }
        }
        return said.isEmpty ? "" : "Not in the total: " + said.joined(separator: ", ")
    }

    private static func soonWords(_ v: JSONValue) -> String {
        if let j = v["joined"], let n = j["amount"]?.number, (j["without"]?.array ?? []).isEmpty { return money(n, text(j, "currency")) }
        return sums(v["sums"], round: false)
    }

    /// "₹499 a month"; "" with no price
    public static func price(_ r: Row) -> String {
        guard let n = r.amount else { return "" }
        let said = money(n, r.currency)
        return r.everyWords.isEmpty ? said : "\(said) \(r.everyWords)"
    }

    /// "Free until Fri 2 Jan, then ₹499 a month"
    public static func trial(_ r: Row) -> String {
        let day = Days.label(r.trial.isEmpty ? r.next : r.trial), cost = price(r)
        return "Free until \(day), then \(cost.isEmpty ? "it starts to charge" : cost)"
    }

    /// "today", "tomorrow", "in 6 days"
    public static func when(_ days: Int) -> String { days <= 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days" }

    /// the button for what no email said ("" when all is known)
    public static func missing(_ r: Row) -> String {
        if r.needs.contains("amount") { return "Add the price" }
        if r.needs.contains("every") { return "Add how often" }
        return r.needs.contains("next") ? "Add the next charge" : ""
    }

    /// what "the usual" means for this one
    public static func usual(trial: Bool, every: String) -> String {
        if trial { return "Usual (2 days before)" }
        let parts = every.split(separator: " ")
        let months = parts.count == 2 && parts[1].hasPrefix("month") ? Int(parts[0]) ?? 0 : 0
        let years = parts.count == 2 && parts[1].hasPrefix("year")
        return every == "year" || years || months >= 12 ? "Usual (7 days before)" : "Usual (not told)"
    }

    /// `remind`'s choices, with one the laptop set to another number
    public static func reminds(_ now: Remind) -> [Remind] {
        let all: [Remind] = [.usual, .off, .days(1), .days(3), .days(7)]
        return all.contains(now) ? all : all + [now]
    }

    /// `every`'s choices ("": not known), with the row's own when it is another
    public static func cycles(_ now: String) -> [String] {
        let all = ["", "week", "month", "quarter", "6 months", "year"]
        return all.contains(now) ? all : all + [now]
    }

    public static func cycleWord(_ every: String) -> String {
        switch every {
        case "": return "Not known"
        case "quarter": return "Every 3 months"
        default: return "Every \(every)"
        }
    }

    // MARK: the form for one

    /// One as typed: changed, or added by hand. Only what differs is sent, so an email can still change the rest.
    public struct Form: Equatable, Sendable {
        public var name = "", amount = "", currency = "INR", every = "month"
        /// the day it next charges, or with `isTrial` the day the trial ends; "" when he hasn't said
        public var day = ""
        public var isTrial = false
        public var remind = Remind.usual

        public init() {}
        public init(_ r: Row, today: String) {
            name = r.name
            amount = r.amount.map(Paying.plain) ?? ""
            if !r.currency.isEmpty { currency = r.currency }
            every = r.every
            isTrial = !r.trial.isEmpty && r.trial >= today
            day = isTrial ? r.trial : r.next
            remind = r.remind
        }

        private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
        private var cleanAmount: String { amount.trimmingCharacters(in: .whitespacesAndNewlines) }
        private var number: Double? { cleanAmount == "0" ? 0 : MoneyMap.typedAmount(cleanAmount) }
        /// why it can't be kept as it is; nil when it can
        public var problem: String? {
            if cleanName.isEmpty { return "It needs a name." }
            return cleanAmount.isEmpty || number != nil ? nil : "The price isn’t a number."
        }

        /// `payingSet`'s fields for a new one
        public var adding: [(String, JSONValue)] {
            var out: [(String, JSONValue)] = [("name", .string(cleanName))]
            if let n = number { out += [("amount", .number(n)), ("currency", .string(currency))] }
            if !every.isEmpty { out.append(("every", .string(every))) }
            if !day.isEmpty { out.append((isTrial ? "trial" : "next", .string(day))) }
            if remind != .usual { out.append(("remind", remind.json)) }
            return out
        }

        /// `payingSet`'s fields for `r` as it is now changed to this; empty when nothing did. A field he empties goes back to the email.
        public func changes(_ r: Row, today: String) -> [(String, JSONValue)] {
            let was = Form(r, today: today)
            var out: [(String, JSONValue)] = []
            if cleanName != was.cleanName { out.append(("name", .string(cleanName))) }
            if number != was.number { out.append(("amount", number.map { .number($0) } ?? .null)) }
            if number != nil, currency != r.currency { out.append(("currency", .string(currency))) }
            if every != was.every { out.append(("every", every.isEmpty ? .null : .string(every))) }
            if isTrial != was.isTrial {
                if isTrial { if !day.isEmpty { out.append(("trial", .string(day))) } } else {
                    out.append(("trial", .null))
                    if !day.isEmpty { out.append(("next", .string(day))) }
                }
            } else if day != was.day {
                out.append((isTrial ? "trial" : "next", day.isEmpty ? .null : .string(day)))
            }
            if remind != was.remind { out.append(("remind", remind.json)) }
            return out
        }
    }

    /// 499 → "499", 9.5 → "9.50", with no commas: what the price's box starts with
    static func plain(_ n: Double) -> String {
        let cents = Int((n * 100).rounded())
        let part = cents % 100
        return part == 0 ? "\(cents / 100)" : "\(cents / 100)." + (part < 10 ? "0\(part)" : "\(part)")
    }

    // MARK: reminders

    /// iOS keeps 64 notices for the whole app: no more than these are charges
    public static let most = 12
    /// a charge's key is remembered this long once told (a notice comes at most 60 days before its charge)
    public static let toldDays = 70

    /// The backend's `reminders` as this device's notices: each on its day at `minute` (the daily notice's time), one whose time went
    /// by untold in a minute from now, and never one whose key was `told`.
    public static func notices(_ v: JSONValue, today: String, nowMinute: Int, minute: Int, told: Set<String>, days: Int = 45) -> [Reminder] {
        let last = Days.add(today, days)
        var out: [Reminder] = []
        for r in v["reminders"]?.array ?? [] {
            let key = text(r, "key"), fire = text(r, "fire"), charge = text(r, "charge")
            guard !key.isEmpty, Days.isIso(fire), fire <= last, !told.contains(key) else { continue }
            var day = fire, at = minute
            if day < today || (day == today && at <= nowMinute) {
                day = today
                at = max(minute, nowMinute + 1)
                // the last minute of the day: tomorrow, while that is still before the charge
                if at >= 24 * 60 {
                    day = Days.add(today, 1)
                    at = minute
                    if day >= charge { continue }
                }
            }
            out.append(Reminder(id: key, kind: .paying, day: day, minute: at, title: text(r, "title"), body: text(r, "words"), taskIds: [], keys: [key]))
        }
        out.sort { ($0.day, $0.minute, $0.id) < ($1.day, $1.minute, $1.id) }
        return Array(out.prefix(most))
    }
}
