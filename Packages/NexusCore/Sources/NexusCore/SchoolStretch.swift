import Foundation

/// One school's own stretch of the season (Dec 23 2026; the laptop's desktop/src/apps/stretch.ts, on the shared cases in
/// Fixtures/shared/school-stretch): where it stands, the few days that matter for it in order, and that in words. The school page
/// (SchoolPage.swift) changes with `phase`. No drawing here (SchoolHero.swift).
public enum SchoolStretch {
    public enum Phase: String, CaseIterable, Sendable { case considering, before, sent, answered }

    public static func phase(_ s: School) -> Phase {
        if !s.applying { return .considering }
        if AppsResults.decision(s.raw) != nil { return .answered }
        return s.applied != nil ? .sent : .before
    }

    /// `maybe` a round's deadline while he only considers it; `soft` his school's own earlier deadline; `gate` the deadline he works
    /// to; `none` a day not known yet; `end` the last days that matter (reply, term starts).
    public enum Kind: String, CaseIterable, Sendable {
        case sent, today, maybe, soft, gate, answer, result, going, none, end
        /// How wide its mark is on the line.
        public var size: Double {
            switch self {
            case .sent, .going: return 26
            case .today: return 14
            case .maybe, .none: return 12
            case .soft, .end: return 10
            case .gate: return 48
            case .answer: return 17
            case .result: return 19
            }
        }
        /// The order on one day.
        var rank: Int {
            switch self {
            case .sent: return 0
            case .result: return 1
            case .going: return 2
            case .today: return 3
            default: return 4
            }
        }
    }

    public struct Stop: Identifiable, Equatable, Sendable {
        public var key: String
        public var kind: Kind
        public var day: String?
        public var label: String
        public var sub: String
        public var late: Bool
        public var id: String { key }
        public init(key: String, kind: Kind, day: String?, label: String, sub: String, late: Bool = false) {
            self.key = key; self.kind = kind; self.day = day; self.label = label; self.sub = sub; self.late = late
        }
    }

    /// Whether a yes there must be taken: an early decision round's promise, which a deferral or a waitlist lets go of.
    static func binds(_ s: School) -> Bool {
        let d = AppsResults.decision(s.raw)
        guard let round = d?.round ?? s.round, Apps.binding.contains(round) else { return false }
        return d?.result != "deferred" && d?.result != "waitlisted"
    }

    /// The day to reply by: the offer's, else a week after a binding round's answer, else 1 May.
    public static func replyDay(_ s: School, today: String) -> String {
        if let r = AppsResults.offer(s.raw)?.reply { return r }
        guard binds(s) else { return AppsSeason.mayAfter(today) }
        return max(today, Days.add(AppsResults.decision(s.raw)?.at ?? AppsResults.resultsDay(s.raw)?.on ?? today, 7))
    }

    /// The day that closes at the school, still ahead or yesterday (it may not be over there: Zones.stillThere): its deadline until it is sent, then, once he is in and has not said yes, the day
    /// to reply by. Nil once that is over, and for a school he only considers.
    public static func closesOn(_ s: School, today: String) -> String? {
        let since = Days.add(today, -1)
        switch phase(s) {
        case .before: return s.deadline.flatMap { $0 >= since ? $0 : nil }
        case .answered:
            guard AppsResults.decision(s.raw)?.result == "admitted", committed(s) == nil else { return nil }
            let reply = replyDay(s, today: today)
            return reply >= since ? reply : nil
        case .considering, .sent: return nil
        }
    }

    /// The day term starts: the offer's, else the next 20 August.
    public static func termDay(_ s: School, today: String) -> String {
        if let d = AppsResults.offer(s.raw)?.start { return d }
        let y = Int(today.prefix(4)) ?? 2027, aug = "\(y)-08-20"
        return aug >= today ? aug : "\(y + 1)-08-20"
    }

    static func committed(_ s: School) -> String? { s.raw["committed"]?.iso }

    // MARK: its days

    public static func stops(_ s: School, today: String) -> [Stop] {
        let phase = phase(s), decision = AppsResults.decision(s.raw), result = decision?.result
        var dated: [Stop] = [], after: [Stop] = []
        func put(_ kind: Kind, _ day: String, _ label: String, _ sub: String? = nil, late: Bool = false) {
            dated.append(Stop(key: "\(kind.rawValue)-\(day)", kind: kind, day: day, label: label, sub: sub ?? Apps.short(day), late: late))
        }
        func answer() {
            guard let d = AppsSeason.answerDay(s), d >= today else {
                after.append(Stop(key: "answer", kind: .answer, day: nil, label: "Answer", sub: "no day yet"))
                return
            }
            let time = AppsResults.resultsDay(s.raw)?.at.map { ", " + AppsResults.clockAp($0) } ?? ""
            put(.answer, d, "Answer", Apps.short(d) + time)
        }
        switch phase {
        case .considering:
            var days: [String] = [], on: [String: [String]] = [:]
            for k in Apps.roundKeys {
                guard let d = s.research.rounds[k]?.dl, d >= today else { continue }
                if on[d] == nil { days.append(d) }
                on[d, default: []].append(Apps.roundNames[k] ?? k.uppercased())
            }
            for d in days { put(.maybe, d, (on[d] ?? []).joined(separator: ", ")) }
            if days.isEmpty { after.append(Stop(key: "none", kind: .none, day: nil, label: "Deadline", sub: "not known yet")) }
        case .before:
            let dl = s.deadline
            if let i = s.internalDate, i != dl { put(.soft, i, "School deadline", late: i < today) }
            if let dl { put(.gate, dl, "Due", late: dl < today) } else { after.append(Stop(key: "gate", kind: .gate, day: nil, label: "Due", sub: "no deadline yet")) }
            answer()
        case .sent:
            if let a = s.applied { put(.sent, a, "Sent") }
            answer()
        case .answered:
            if let a = s.applied { put(.sent, a, "Sent") }
            put(.result, decision?.at ?? today, AppsResults.label(result ?? ""))
            if result == "deferred" || result == "waitlisted" { answer() }
        }
        if let c = committed(s) { put(.going, c, "Going", "since \(Apps.short(c))") }
        // what is after the answer: the day to reply by, and for an admit the day it starts; nothing once it is closed
        let closed = result == "denied" || result == "withdrawn"
        if !closed {
            // an early decision is replied to a week after its answer: no day for that until the answer has one
            let open: Bool = binds(s) && result == nil && AppsResults.offer(s.raw)?.reply == nil && AppsResults.resultsDay(s.raw) == nil
            let reply = replyDay(s, today: today)
            if !open && reply >= today { put(.end, reply, "Reply by") }
            if result == "admitted" { put(.end, termDay(s, today: today), "Term starts") }
            put(.today, today, "Today")
        }
        var out = dated.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.day != y.day { return (x.day ?? "") < (y.day ?? "") }
            return x.kind.rank != y.kind.rank ? x.kind.rank < y.kind.rank : a.offset < b.offset
        }.map(\.element)
        // an undated day stands before the reply day, after everything that is dated earlier
        out.insert(contentsOf: after, at: out.firstIndex { $0.kind == .end } ?? out.count)
        return out
    }

    /// Where each stop's left edge goes on a line `w` wide, by the Tracker's own spacing (near days get the room), and how wide the
    /// line came out: wider than `w` when the days don't fit (the page then stands it upright). `scale` is the text's size.
    public static func place(_ stops: [Stop], w: Double, scale: Double = 1) -> (xs: [Double], w: Double) {
        var last = stops.first { $0.day != nil }?.day ?? ""
        var widths: [String: Double] = [:]
        let points = stops.map { x -> AppsSeason.Point in
            last = x.day ?? last
            widths[x.key] = max((AppsSeason.dayW(x.label, x.sub) + 10) * scale, x.kind.size + 12)
            return AppsSeason.Point(kind: x.kind == .sent || x.kind == .result ? .sent : .gate, key: x.key, day: last, to: last)
        }
        let l = AppsSeason.place(points, w: w, width: { _ in 0 }, rows: { _ in 0 }, day: { widths[$0.key] ?? 0 })
        return (l.at.map(\.x), l.w)
    }

    // MARK: where it stands, in words

    /// As the laptop's page writes them, in a sentence's case.
    public static let roundLong = ["ed": "Early decision", "ed2": "Early decision II", "ea": "Early action", "rd": "Regular decision"]

    public struct Words: Equatable, Sendable {
        /// The first words, in bold.
        public var lead: String
        public var rest: String
        public var late: Bool
        public init(lead: String, rest: String = "", late: Bool = false) { self.lead = lead; self.rest = rest; self.late = late }
    }

    public static func stands(_ s: School, today: String) -> Words {
        func away(_ d: String) -> String { "\(Days.label(d)), \(AppsSeason.inDays(Days.between(today, d)))" }
        let round = s.round.flatMap { roundLong[$0] } ?? ""
        if s.dropped { return Words(lead: "Removed from your list") }
        switch phase(s) {
        case .considering:
            let first = Apps.roundKeys.compactMap { s.research.rounds[$0]?.dl }.filter { $0 >= today }.min()
            return Words(lead: "Considering", rest: first.map { ", first deadline \(away($0))" } ?? "")
        case .before:
            let lead = round.isEmpty ? "No round picked yet" : round
            guard let dl = s.deadline else { return Words(lead: lead, rest: round.isEmpty ? "" : ", no deadline yet") }
            return Words(lead: lead, rest: ", \(dl < today ? "was due" : "due") \(away(dl))", late: dl < today)
        case .sent:
            return Words(lead: "Sent \(Days.label(s.applied ?? today))", rest: round.isEmpty ? "" : ", \(lower(round))")
        case .answered:
            let d = AppsResults.decision(s.raw), going = committed(s) != nil
            let k = (d?.round ?? s.round).flatMap { roundLong[$0] }
            return Words(lead: AppsResults.label(d?.result ?? "") + (going ? ", and you are going" : ""), rest: going ? "" : k.map { ", \(lower($0))" } ?? "")
        }
    }

    private static func lower(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// The second line: what that means for him now (the laptop's AppsSchoolHero.tsx). Empty when there is nothing to add.
    public static func means(_ s: School, done: Int, total: Int, hours: Double, today: String) -> String {
        func away(_ d: String) -> String { "\(Days.label(d)), \(AppsSeason.inDays(Days.between(today, d)))" }
        let result = AppsResults.decision(s.raw)?.result, phase = phase(s)
        var out: [String] = []
        if s.dropped { return "" }
        if phase == .before {
            if total > 0 { out.append(done == total ? "everything on the list is done" : "\(done) of \(total) things done") }
            if hours > 0 { out.append("about \(Apps.dur(hours)) of work left") }
            if let i = s.internalDate { out.append("school deadline \(away(i))") }
        } else if phase == .sent || result == "deferred" || result == "waitlisted" {
            if let d = AppsSeason.answerDay(s) {
                let time = AppsResults.resultsDay(s.raw)?.at.map { " at " + AppsResults.clockAp($0) } ?? ""
                out.append("answer \(Days.label(d))\(time), \(AppsSeason.inDays(Days.between(today, d)))")
            } else {
                out.append("the day of the answer is not set yet")
            }
        } else if result == "admitted" {
            out.append(AppsResults.offer(s.raw)?.net.map { "\(AppsResults.money($0)) a year after grants" } ?? "add the offer to see what it costs")
            out.append("reply by \(away(replyDay(s, today: today)))")
        }
        let line = out.joined(separator: " · ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// The rounds worth a row: something is known of it, or he applies in it. The rest wait under Add a round.
    public static func rounds(_ s: School, _ u: UniSchool?) -> (shown: [String], rest: [String]) {
        let shown = Apps.roundKeys.filter { k in
            let i = Apps.roundInfo(s, u, k)
            return i?.dl != nil || i?.rate != nil || (s.applying && s.round == k)
        }
        return (shown, Apps.roundKeys.filter { !shown.contains($0) })
    }
}

extension AppsModel {
    /// The school's application as the Tracker counts it (a system's campuses as one), or nil when he isn't applying.
    public func mark(of id: String) -> AppsSeason.Mark? {
        AppsSeason.marks(schools: schools, essays: essays, items: items.filter { $0.step == nil }).first { $0.campuses.contains { $0.id == id } }
    }
}
