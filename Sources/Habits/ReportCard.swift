import SwiftUI
import NexusCore

/// The week's report card on the iPad and iPhone (Dec 2026, the laptop's desktop/src/habits/ReportCard.tsx): mastery gained per
/// class (against last week's card), grades this week (against the marks before), and habits and sleep, from the backend's
/// `weekCard`. Shown in Close the week (WeeklyReviewSheet), whose own sections already give hours by subject and what slipped.
/// It reads with `peek`, so only the laptop keeps the week's numbers in reviews/<Monday>.card.json (one writer, no clash).
struct ReportCardParts: View {
    @Environment(NexusStore.self) private var store
    @State private var card: JSONValue?

    var body: some View {
        // (the loader sits on a view that is always there: an empty Group would never run it, docs/ci-lessons.md)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if let c = card, Self.hasAny(c) { parts(c) }
        }
        .task { await load() }
    }

    static func hasAny(_ c: JSONValue) -> Bool {
        let m: Int = c["mastery"]?.array?.count ?? 0
        let g: Int = c["grades"]?.array?.count ?? 0
        let h: Int = c["habits"]?["rows"]?.array?.count ?? 0
        let nights: Double = c["habits"]?["sleepNights"]?.number ?? 0
        return m > 0 || g > 0 || h > 0 || nights > 0 || !payRows(c).isEmpty
    }

    private func parts(_ c: JSONValue) -> some View {
        let mastery: [Row] = Self.masteryRows(c)
        let grades: [Row] = Self.gradeRows(c)
        let habits: [Row] = Self.habitRows(c)
        let pay: [Pay] = Self.payRows(c)
        let ready: Bool = c["ready"]?.bool == true
        return VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: ready ? "How the week went" : "The week so far", note: "report card")
            if !mastery.isEmpty { box("Mastery gained", Self.lessonWords(c), id: "rc-mastery", mastery) }
            if !grades.isEmpty { box("Grades this week", "", id: "rc-grades", grades) }
            if !pay.isEmpty { payBox(pay) }
            if !habits.isEmpty || Self.sleepWords(c["habits"]) != "" { box("Habits and sleep", Self.sleepWords(c["habits"]), id: "rc-habits", habits) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-report-card")
    }

    struct Row {
        var name: String
        var value: String
        var move: String
        var color: Color
    }

    static func masteryRows(_ c: JSONValue) -> [Row] {
        var out: [Row] = []
        for m in c["mastery"]?.array ?? [] {
            let strong: Int = Int(m["strong"]?.number ?? 0)
            let score: Int = Int(m["score"]?.number ?? 0)
            let mv = move(m["score"]?.number, m["was"]?.number)
            out.append(Row(name: m["name"]?.string ?? "", value: "\(score)% · \(strong) strong unit\(strong == 1 ? "" : "s")", move: mv.0, color: mv.1))
        }
        return out
    }

    static func gradeRows(_ c: JSONValue) -> [Row] {
        var out: [Row] = []
        for g in c["grades"]?.array ?? [] {
            let k: Int = g["items"]?.array?.count ?? 0
            let avg: Int = Int(g["avg"]?.number ?? 0)
            let mv = move(g["avg"]?.number, g["before"]?.number)
            out.append(Row(name: g["name"]?.string ?? "", value: "\(avg)% · \(k) mark\(k == 1 ? "" : "s")", move: mv.0, color: mv.1))
        }
        return out
    }

    /// Time and grade (Dec 10 2026, the laptop's TimeAndGrade): each class's study time over 4 weeks beside its grade forecast,
    /// and whether that time is paying off (`weekCard`'s `payoff`, shown once any subject has a forecast)
    struct Pay {
        var name: String
        var value: String
        var verdict: String
        var why: String
    }

    static let verdictWords: [String: String] = ["paying": "Paying off", "notPaying": "Not paying off yet", "needsTime": "Needs time"]

    static func payRows(_ c: JSONValue) -> [Pay] {
        let rows: [JSONValue] = c["payoff"]?.array ?? []
        guard rows.contains(where: { $0["grade"]?.number != nil }) else { return [] }
        var out: [Pay] = []
        for r in rows {
            let ms: Double = r["monthMs"]?.number ?? 0
            let mo: Int = Int(ms / 60000)
            let hours: Int = mo / 60
            let mins: Int = mo % 60
            let time: String = mo >= 60 ? "\(hours)h \(String(format: "%02d", mins))m" : "\(mo)m"
            var grade: String = "–"
            if let g = r["grade"]?.number { grade = String(Int(g)) }
            let name: String = r["name"]?.string ?? ""
            let verdict: String = r["verdict"]?.string ?? ""
            let why: String = r["why"]?.string ?? ""
            out.append(Pay(name: name, value: "\(time) in 4 weeks · Forecast \(grade)", verdict: verdict, why: why))
        }
        return out
    }

    private func payBox(_ rows: [Pay]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Time and grade").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text("study time over 4 weeks beside each forecast").font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(r.name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(r.value).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                        if let w = Self.verdictWords[r.verdict] {
                            Text(w).font(.nx(.caption, .semibold)).foregroundStyle(r.verdict == "paying" ? Theme.accent : Theme.late).fixedSize()
                                .accessibilityIdentifier("rc-verdict-\(r.verdict)")
                        }
                    }
                    if !r.why.isEmpty { Text(r.why).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.rests, radius: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rc-payoff")
    }

    static func habitRows(_ c: JSONValue) -> [Row] {
        var out: [Row] = []
        for r in c["habits"]?["rows"]?.array ?? [] {
            let done: Int = Int(r["thisWeek"]?["done"]?.number ?? 0)
            let due: Int = Int(r["thisWeek"]?["due"]?.number ?? 0)
            let mv = streak(Int(r["streak"]?.number ?? 0), week: r["per"]?.string == "week")
            out.append(Row(name: r["name"]?.string ?? "", value: "\(done) of \(due)", move: mv.0, color: mv.1))
        }
        return out
    }

    static func lessonWords(_ c: JSONValue) -> String {
        let n: Int = Int(c["lessons"]?.number ?? 0)
        return n > 0 ? "\(n) Learn lesson\(n == 1 ? "" : "s") finished" : ""
    }

    private func load() async {
        let folder = store.folder
        card = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("weekCard", [("peek", .bool(true))], folder: folder) }.value
    }

    private func box(_ title: String, _ note: String, id: String, _ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                if !note.isEmpty { Text(note).font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in row(r) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.rests, radius: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private func row(_ r: Row) -> some View {
        HStack(spacing: 8) {
            Text(r.name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 6)
            Text(r.value).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            if !r.move.isEmpty {
                Text(r.move).font(.nx(.caption, .semibold)).foregroundStyle(r.color).fixedSize()
            }
        }
    }

    /// up or down against before, in points; "new" with nothing before
    static func move(_ now: Double?, _ was: Double?) -> (String, Color) {
        guard let now else { return ("", Kit.faint) }
        guard let was else { return ("new", Kit.faint) }
        let d = Int((now - was).rounded())
        if d == 0 { return ("same", Kit.faint) }
        return d > 0 ? ("+\(d) pts", Theme.accent) : ("\(d) pts", Theme.late)
    }

    static func streak(_ n: Int, week: Bool) -> (String, Color) {
        guard n > 0 else { return ("", Kit.faint) }
        let unit = week ? (n == 1 ? "week" : "weeks") : (n == 1 ? "day" : "days")
        return ("\(n) \(unit) in a row", Kit.faint)
    }

    static func sleepWords(_ h: JSONValue?) -> String {
        let nights = Int(h?["sleepNights"]?.number ?? 0)
        guard nights > 0 else { return "" }
        let plural: String = nights == 1 ? "" : "s"
        guard let avg = h?["sleepAvg"]?.number else { return "\(nights) night\(plural) logged" }
        return "\(nights) night\(plural) logged · \(HabitsView.hm(avg)) a night"
    }
}
