import Foundation

/// Compare offers (nexus `desktop/src/screens/AppsOffers.tsx` Results, `logic.ts` compareList): the schools that admitted him side by
/// side, what each costs a year and over four, the aid, the reply day, and what the research already knows of each.
public enum OfferTable {
    public struct Cell: Equatable {
        public enum Tone: Equatable { case plain, best, near, none }
        public var text: String
        /// Said smaller under it ("12 days left, $500 deposit").
        public var note: String?
        public var tone: Tone
        public init(_ text: String, note: String? = nil, tone: Tone = .plain) { self.text = text; self.note = note; self.tone = tone }
        /// Nothing known.
        public static let none = Cell("·", tone: .none)
    }

    public struct Row: Equatable, Identifiable {
        public var id: String
        public var label: String
        public var cells: [Cell]
    }

    public static func isGoing(_ s: School) -> Bool { SchoolStretch.committed(s) != nil }

    /// Early decision and the like: an admit he said yes to by applying.
    public static func isBinding(_ s: School) -> Bool {
        (AppsResults.decision(s.raw)?.round ?? s.round).map { Apps.binding.contains($0) } ?? false
    }

    /// The admits: the one he is going to first, then the cheapest, then by name.
    public static func admits(_ schools: [School]) -> [School] {
        let net = { (s: School) -> Double in AppsResults.offer(s.raw)?.net ?? .greatestFiniteMagnitude }
        return schools.filter { $0.applying && AppsResults.decision($0.raw)?.result == "admitted" }.sorted { a, b in
            if isGoing(a) != isGoing(b) { return isGoing(a) }
            if net(a) != net(b) { return net(a) < net(b) }
            return a.short.localizedCaseInsensitiveCompare(b.short) == .orderedAscending
        }
    }

    /// The lowest cost a year, when two or more are known.
    public static func best(_ admits: [School]) -> Double? {
        let nets = admits.compactMap { AppsResults.offer($0.raw)?.net }
        return nets.count > 1 ? nets.min() : nil
    }

    /// The table's rows in the laptop's order, one cell a school. A row nobody has anything for stays away. `uni`: a school's row in
    /// the universities database; `notes`: its notes.md.
    public static func rows(_ admits: [School], today: String, uni: (School) -> UniRow, notes: (School) -> String) -> [Row] {
        let low = best(admits)
        func money(_ n: Double?) -> Cell { n.map { Cell(AppsResults.money($0)) } ?? .none }
        func row(_ id: String, _ label: String, _ cell: (School) -> Cell) -> Row { Row(id: id, label: label, cells: admits.map(cell)) }
        func offer(_ s: School) -> AppsResults.Offer? { AppsResults.offer(s.raw) }
        let all: [Row] = [
            row("net", "Net cost a year") { s in
                guard let n = offer(s)?.net else { return .none }
                return Cell(AppsResults.money(n), note: n == low ? "the lowest" : nil, tone: n == low ? .best : .plain)
            },
            row("four", "Over 4 years") { s in money(offer(s)?.net.map { $0 * 4 }) },
            row("cost", "Cost of attendance") { s in money(offer(s)?.cost) },
            row("grants", "Grants and scholarships") { s in
                guard let o = offer(s), let g = o.grants else { return .none }
                let both: Bool = (o.need ?? 0) > 0 && (o.merit ?? 0) > 0
                return Cell(AppsResults.money(g), note: both ? "need-based \(AppsResults.money(o.need ?? 0)), merit \(AppsResults.money(o.merit ?? 0))" : nil)
            },
            row("loans", "Loans") { s in money(offer(s)?.loans) },
            row("work", "Work-study") { s in money(offer(s)?.work) },
            row("reply", "Reply by") { s in
                let d = SchoolStretch.replyDay(s, today: today), n = Days.between(today, d)
                let deposit = offer(s)?.deposit.map { ", \(AppsResults.money($0)) deposit" } ?? ""
                return Cell(Days.label(d) + (offer(s)?.reply == nil ? " (usual)" : ""), note: left(n) + deposit, tone: n <= 7 && !isGoing(s) ? .near : .plain)
            },
            row("acc", "Admit rate") { s in Unis.accOf(uni(s)).map { Cell(JSONValue.format(($0 * 10).rounded() / 10) + "%") } ?? .none },
            row("rank", "US News engineering") { s in Unis.rankText(uni(s), "usnEngDoctorate").map { Cell($0) } ?? .none },
            row("price", "Average net price") { s in money(uni(s).u?.net) },
            row("earn", "Earnings after 10 years") { s in money(uni(s).u?.earn) },
            row("place", "Place") { s in
                guard let u = uni(s).u, let c = u.city else { return .none }
                return Cell(c + (u.st.map { ", \($0)" } ?? ""))
            },
            row("notes", "Your notes") { s in
                let t = notes(s).trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? .none : Cell(t)
            },
        ]
        // the cost, and the day to answer by, always stand: an empty one is something to fill in
        return all.filter { r in ["net", "reply"].contains(r.id) || r.cells.contains { $0.tone != .none } }
    }

    private static func left(_ n: Int) -> String {
        if n < 0 { return "\(-n) day\(n == -1 ? "" : "s") ago" }
        return n == 0 ? "today" : "\(n) day\(n == 1 ? "" : "s") left"
    }
}
