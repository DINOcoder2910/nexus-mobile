import Foundation

/// A school's result, its applicant portal and an admit's offer, as the laptop's Applications keep them in the school's
/// workstream.yaml (nexus desktop/src/apps/logic.ts `decision`, `portal`, `offer`). The writes go through the laptop's backend
/// (SharedBackend: `appDecisionSet`, `appsOffer`, `appsSet`); this reads what they wrote and turns what was typed into their values.
public enum AppsResults {
    /// The results, in the laptop's order, with its words ("denied" shows as Not admitted).
    public static let results: [(id: String, label: String)] = [
        ("admitted", "Admitted"), ("deferred", "Deferred"), ("waitlisted", "Waitlisted"), ("denied", "Not admitted"), ("withdrawn", "Withdrawn"),
    ]
    public static func label(_ id: String) -> String { results.first { $0.id == id }?.label ?? id }

    public struct Decision: Equatable {
        public var result: String
        public var at: String?
        public var round: String?
        public init(result: String, at: String? = nil, round: String? = nil) { self.result = result; self.at = at; self.round = round }
    }

    /// The school's `decision:`, or nil when there is none or its result is not one of the five ("rejected" reads as denied).
    public static func decision(_ raw: JSONValue) -> Decision? {
        guard let d = raw["decision"], d.object != nil else { return nil }
        var r = (d["result"]?.text1 ?? "").lowercased()
        if r == "rejected" || r == "not admitted" { r = "denied" }
        guard results.contains(where: { $0.id == r }) else { return nil }
        let round = (d["round"]?.text1 ?? "").lowercased()
        return Decision(result: r, at: d["at"]?.iso, round: Apps.roundKeys.contains(round) ? round : nil)
    }

    /// The applicant portal's address: a web link, else nil.
    public static func portal(_ raw: JSONValue) -> String? {
        let p = (raw["portal"]?.text1 ?? "").trimmingCharacters(in: .whitespaces)
        let low = p.lowercased()
        return low.hasPrefix("https://") || low.hasPrefix("http://") ? p : nil
    }

    /// An admit's offer, each amount a year in US dollars.
    public struct Offer: Equatable {
        public var cost: Double?
        public var need: Double?
        public var merit: Double?
        public var loans: Double?
        public var work: Double?
        public var reply: String?
        public var deposit: Double?
        public var start: String?
        public var note = ""
        public init() {}
        /// Grants and scholarships a year: need-based plus merit.
        public var grants: Double? { need == nil && merit == nil ? nil : (need ?? 0) + (merit ?? 0) }
        /// The cost of attendance less grants (loans and work-study are never taken off, as on the laptop).
        public var net: Double? {
            guard let c = cost else { return nil }
            let g: Double = grants ?? 0
            return max(0, c - g)
        }
        /// The amount typed for a field ("" when there is none), for the offer sheet.
        public func typed(_ key: String) -> String {
            switch key {
            case "cost": return cost.map { JSONValue.format($0) } ?? ""
            case "need": return need.map { JSONValue.format($0) } ?? ""
            case "merit": return merit.map { JSONValue.format($0) } ?? ""
            case "loans": return loans.map { JSONValue.format($0) } ?? ""
            case "work": return work.map { JSONValue.format($0) } ?? ""
            case "deposit": return deposit.map { JSONValue.format($0) } ?? ""
            case "reply": return reply ?? ""
            case "start": return start ?? ""
            case "note": return note
            default: return ""
            }
        }
    }

    /// The school's `offer:`, or nil.
    public static func offer(_ raw: JSONValue) -> Offer? {
        guard let o = raw["offer"], o.object != nil else { return nil }
        var x = Offer()
        x.cost = o["cost"]?.num
        x.need = o["need"]?.num
        x.merit = o["merit"]?.num
        x.loans = o["loans"]?.num
        x.work = o["work"]?.num
        x.reply = o["reply"]?.iso
        x.deposit = o["deposit"]?.num
        x.start = o["start"]?.iso
        x.note = o["note"]?.text1 ?? ""
        return x
    }

    /// The offer sheet's fields, in the laptop's order, with their names.
    public static let offerFields: [(key: String, label: String)] = [
        ("cost", "Cost of attendance a year"), ("need", "Need-based grant a year"), ("merit", "Merit scholarship a year"),
        ("loans", "Loans a year"), ("work", "Work-study a year"), ("reply", "Reply by"), ("deposit", "Deposit"), ("start", "Starts"), ("note", "Note"),
    ]

    /// An amount as typed ("$45,000", "45000", "12 500"), else nil.
    public static func amount(_ text: String) -> Double? {
        var t = text
        for c in [",", "$", " "] { t = t.replacingOccurrences(of: c, with: "") }
        guard !t.isEmpty, let n = Double(t), n >= 0 else { return nil }
        return n.rounded()
    }

    /// "$45,000".
    public static func money(_ n: Double) -> String {
        let whole = Int(n.rounded())
        let digits = String(abs(whole))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out += "," }
            out.append(ch)
        }
        return (whole < 0 ? "-$" : "$") + out
    }

    /// What the offer sheet typed, as `appsOffer`'s values (an empty field takes that one away), or the first field that isn't
    /// readable. Only the fields that changed from `was` go.
    public static func offerValues(_ typed: [(key: String, text: String)], was: Offer?, today: String) -> (values: [(String, JSONValue)], problem: String?) {
        var out: [(String, JSONValue)] = []
        for (k, raw) in typed {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if t == (was?.typed(k) ?? "") { continue }
            let name = offerFields.first { $0.key == k }?.label ?? k
            if t.isEmpty { out.append((k, .null)); continue }
            switch k {
            case "reply", "start":
                guard let d = Apps.parseDateInput(t, today: today) else { return ([], "\(name): \"\(t)\" is not a date Nexus can read.") }
                out.append((k, .string(d)))
            case "note":
                out.append((k, .string(t)))
            default:
                guard let n = amount(t) else { return ([], "\(name): \"\(t)\" is not an amount in dollars.") }
                out.append((k, .number(n)))
            }
        }
        return (out, nil)
    }
}
