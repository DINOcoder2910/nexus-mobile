import NexusCore
import SwiftUI

// The Weekly review's parts (WeeklyReviewSheet.swift puts them in columns): what slipped, the hours, what was done, Roadmap, his
// check-ins, who he waits on, the people to see and the goals, each calm on the page's own tone.

/// A part of a column: its name, a few quiet words, what to do with all of it, and its rows.
struct ReviewPart<C: View, Act: View>: View {
    let title: String
    let says: String?
    let id: String
    @ViewBuilder let act: () -> Act
    @ViewBuilder let content: () -> C
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }

    init(_ title: String, says: String? = nil, id: String, @ViewBuilder act: @escaping () -> Act, @ViewBuilder content: @escaping () -> C) {
        self.title = title
        self.says = says
        self.id = id
        self.act = act
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 6) {
            if phone {
                PhoneFold(title, page: "review", id: id, count: says, named: "fold-\(id)", trail: { act() }) {
                    VStack(alignment: .leading, spacing: 6) { content() }.padding(.bottom, 8)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SectionHead(title: title, note: says).fixedSize(horizontal: false, vertical: true)
                    if Act.self != EmptyView.self { Spacer(minLength: 8) }
                    act()
                }
                content()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}

extension ReviewPart where Act == EmptyView {
    init(_ title: String, says: String? = nil, id: String, @ViewBuilder content: @escaping () -> C) {
        self.init(title, says: says, id: id, act: { EmptyView() }, content: content)
    }
}

/// Columns of one width with a hairline between them; they scroll as one page.
struct ReviewColumns<C: View>: View {
    let count: Int
    @ViewBuilder let content: () -> C

    var body: some View {
        HStack(alignment: .top, spacing: 0) { content() }
            .background {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        Color.clear.overlay(alignment: .leading) { if i > 0 { Rectangle().fill(Kit.line).frame(width: 1) } }
                    }
                }
                .accessibilityHidden(true)
            }
    }
}

struct ReviewColumn<C: View>: View {
    @ViewBuilder let content: () -> C
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        // (on the iPhone the parts fold, so they stand close)
        let phone: Bool = Device.isPhone && across == .compact
        VStack(alignment: .leading, spacing: phone ? 8 : space.partGap) { content() }
            .padding(.horizontal, space.colPad).padding(.vertical, phone ? 10 : space.partGap)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: what slipped

/// Each to tomorrow, a day he picks, or let go; or all of them to tomorrow with one Undo.
struct ReviewSlipped: View {
    let v: JSONValue
    /// in a column: the buttons under the words
    let under: Bool
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store

    private struct Slip: Identifiable { let task: NexusTask; let was: String?; let late: Bool; var id: String { task.id } }

    private var rows: [Slip] {
        (v["slipped"]?.array ?? []).compactMap { r -> Slip? in
            guard let t = store.task(r["id"]?.string), !t.done else { return nil }
            return Slip(task: t, was: r["was"]?.string, late: r["why"]?.string == "late")
        }
    }

    var body: some View {
        let rows: [Slip] = self.rows
        let can: [Slip] = rows.filter { store.canEdit($0.task) }
        let moves = WeekLook.toTomorrow(can.map { (task: $0.task, was: $0.was, late: $0.late) }, today: store.today)
        ReviewPart("What slipped", says: rows.isEmpty ? nil : "\(rows.count)", id: "review-slipped") {
            if moves.count > 1 {
                Button("All to tomorrow") {
                    withAnimation(Kit.spring) { _ = store.setPlans(moves, message: "Moved \(moves.count) tasks to tomorrow") }
                }
                .buttonStyle(KitTapStyle(kind: .plain))
                .accessibilityIdentifier("review-all-tomorrow")
            }
        } content: {
            if rows.isEmpty { QuietLine("Nothing slipped. Everything from earlier days is done or planned again.") }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { r in
                    if r.id != rows.first?.id { Divider().padding(.leading, 34) }
                    SlipLine(task: r.task, today: store.today, was: r.was, late: r.late, acts: [.tomorrow, .pick, .letGo], under: under, id: { "review-\($0)" }, open: open)
                        .accessibilityIdentifier("review-slip")
                }
            }
        }
    }
}

private struct QuietLine: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
}

// MARK: done, goals

/// "Problem set 5, Lab pre-read, 3 more": each name opens what it names, the more says the rest (the laptop's Names.tsx).
private struct NamesLine: View {
    struct Name: Identifiable { let id: String; let title: String }
    let items: [Name]
    let open: (String) -> Void
    @Environment(\.space) private var space
    @State private var whole = false

    var body: some View {
        let said = WeekLook.names(items, whole: whole)
        FlowRow(spacing: 5) {
            ForEach(Array(said.shown.enumerated()), id: \.offset) { i, x in
                let comma: String = i < said.shown.count - 1 || said.more > 0 ? "," : ""
                Button { open(x.id) } label: { word(x.title + comma, Kit.ink) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(x.title)
                    .accessibilityIdentifier("names-name")
            }
            if said.more > 0 {
                Button { withAnimation(Kit.spring) { whole = true } } label: { word("\(said.more) more", Kit.muted) }
                    .buttonStyle(.plain).accessibilityIdentifier("names-more")
            } else if whole {
                Button { withAnimation(Kit.spring) { whole = false } } label: { word("fewer", Kit.muted) }
                    .buttonStyle(.plain).accessibilityIdentifier("names-fewer")
            }
        }
    }

    private func word(_ s: String, _ ink: Color) -> some View {
        Text(s).font(.nx(.callout)).foregroundStyle(ink).multilineTextAlignment(.leading)
            .frame(minWidth: space.tap, minHeight: space.tap, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// What was ticked off, a line for each subject.
struct ReviewDone: View {
    let v: JSONValue
    let past: Bool
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        let groups: [JSONValue] = v["done"]?.array ?? []
        ReviewPart("\(v["doneCount"]?.int ?? 0) done", id: "review-done") {
            if groups.isEmpty { QuietLine(past ? "Nothing ticked off that week." : "Nothing ticked off this week yet.") }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in line(g) }
        }
    }

    private func line(_ g: JSONValue) -> some View {
        let names: [NamesLine.Name] = WeeklyReviewSheet.stars(g).map { NamesLine.Name(id: $0.star.id, title: $0.star.title) }
        return HStack(alignment: .top, spacing: 10) {
            SubjectDot(color: store.color(workstream: g["ws"]?["id"]?.string), size: 8).frame(minHeight: space.tap)
                .accessibilityElement()
                .accessibilityLabel("\(g["ws"]?["name"]?.string ?? ""), \(names.count) done")
            NamesLine(items: names, open: open)
        }
        .accessibilityElement(children: .contain)
    }
}

struct ReviewGoals: View {
    let v: JSONValue
    let past: Bool

    var body: some View {
        let goals: [JSONValue] = v["goals"]?.array ?? []
        let met: Int = goals.filter { $0["done"]?.bool == true }.count
        if !goals.isEmpty {
            ReviewPart(past ? "Goals that week" : "This week's goals", says: "\(met) of \(goals.count) met", id: "review-goals") {
                ForEach(Array(goals.enumerated()), id: \.offset) { _, g in
                    let done: Bool = g["done"]?.bool == true
                    Label(g["text"]?.string ?? "", systemImage: done ? "checkmark" : "flag").font(.nx(.callout)).foregroundStyle(done ? Theme.accent : Kit.ink)
                }
            }
        }
    }
}

// MARK: hours by subject

/// Each subject's hours with last week's as a mark on its bar; on the Report card (`full`) the change, the goal and what was planned too.
struct ReviewHours: View {
    let v: JSONValue
    let card: JSONValue?
    let past: Bool
    let full: Bool
    @Environment(NexusStore.self) private var store

    var body: some View {
        let rows: [JSONValue] = v["tracked"]?.array ?? []
        if !rows.isEmpty {
            let top: Double = Self.top(rows)
            ReviewPart(full ? "Hours by subject" : studied + " studied", says: full ? "the mark is \(before)" : change, id: "review-time") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, t in row(t, top: top) }
                if !full && rows.contains(where: { ($0["lastMs"]?.number ?? 0) > 0 }) {
                    Text("The mark is \(before)").font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
            }
        } else if past {
            ReviewPart("Nothing tracked", id: "review-time") { QuietLine("No timer ran that week.") }
        }
    }

    private var before: String { past ? "the week before" : "last week" }

    private var studied: String {
        let mins = Int(((v["trackedMs"]?.number ?? 0) / 60_000).rounded())
        return mins > 0 ? TimeWords.dur(mins) : "0m"
    }

    /// "35m more than this day last week"
    private var change: String? {
        let now: Double = card?["studyMs"]?.number ?? v["trackedMs"]?.number ?? 0
        let last: Double = card?["lastStudyMs"]?.number ?? v["lastWeekMs"]?.number ?? 0
        guard last > 0 else { return nil }
        let more = Int(((now - last) / 60_000).rounded())
        let than: String = !past && card?["toDay"]?.bool == true ? "this day last week" : before
        return more == 0 ? "the same as \(than)" : "\(TimeWords.dur(abs(more))) \(more > 0 ? "more" : "less") than \(than)"
    }

    /// The longest bar (this week's, last week's or the goal's), at least 1.
    static func top(_ rows: [JSONValue]) -> Double {
        var top: Double = 1
        for t in rows {
            let ms: Double = t["ms"]?.number ?? 0, last: Double = t["lastMs"]?.number ?? 0
            let goal: Double = (t["goalMin"]?.number ?? 0) * 60_000
            top = max(top, ms, last, goal)
        }
        return top
    }

    /// last week's time to set this week's against: the same days of it when the report card says so
    private func lastMs(_ t: JSONValue) -> Double {
        let id: String? = t["ws"]?["id"]?.string
        for h in card?["hours"]?.array ?? [] where id != nil && h["ws"]?["id"]?.string == id { return h["lastMs"]?.number ?? 0 }
        return t["lastMs"]?.number ?? 0
    }

    private func row(_ t: JSONValue, top: Double) -> some View {
        let ms: Double = t["ms"]?.number ?? 0, last: Double = t["lastMs"]?.number ?? 0
        let mins = Int((ms / 60_000).rounded())
        let more: Int = mins - Int((lastMs(t) / 60_000).rounded())
        let under: String = full ? Self.under(t) : ""
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                SubjectDot(color: store.color(workstream: t["ws"]?["id"]?.string), size: 8)
                Text(t["ws"]?["name"]?.string ?? "Tasks since deleted").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(mins > 0 ? TimeWords.dur(mins) : "0m").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                if full { Text(more == 0 ? "same" : (more > 0 ? "+" : "−") + TimeWords.dur(abs(more))).font(.nx(.caption, .medium)).monospacedDigit()
                    .foregroundStyle(more == 0 ? Kit.faint : more > 0 ? Theme.accent : Theme.late)
                    .frame(minWidth: 58, alignment: .trailing) }
            }
            bar(ms / top, last / top, store.color(workstream: t["ws"]?["id"]?.string))
            if !under.isEmpty { Text(under).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func bar(_ now: Double, _ last: Double, _ color: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.line).frame(height: 7)
                Capsule().fill(color).frame(width: g.size.width * CGFloat(now), height: 7)
                if last > 0 { Rectangle().fill(Kit.ink.opacity(0.7)).frame(width: 2, height: 13).offset(x: min(g.size.width - 2, g.size.width * CGFloat(last))) }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// "of 5h goal · 2h planned"
    static func under(_ t: JSONValue) -> String {
        let goal: Int = t["goalMin"]?.int ?? 0, planned: Int = t["plannedMin"]?.int ?? 0
        var out: [String] = []
        if goal > 0 { out.append("of \(TimeWords.dur(goal)) goal") }
        if planned > 0 { out.append("\(TimeWords.dur(planned)) planned") }
        return out.joined(separator: " · ")
    }
}

// MARK: Roadmap, check-ins, waiting, people

/// What moved on Roadmap, his evening check-ins in his own words, who he waits on and the people due a meeting: each a part of its own,
/// for the column it stands in.
@MainActor
struct ReviewMore {
    let v: JSONValue
    let past: Bool
    let open: (String) -> Void
    let go: (String) -> Void

    @ViewBuilder var roadmap: some View {
        let all: [JSONValue] = v["roadmap"]?.array ?? []
        if !all.isEmpty { ReviewRoadmap(all: all, past: past, go: go) }
    }

    @ViewBuilder var journal: some View {
        let rows: [JSONValue] = v["journal"]?.array ?? []
        if !rows.isEmpty {
            ReviewPart("In your words", says: "your evening check-ins", id: "review-journal") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, j in
                    let day: String = TodayView.weekday(j["day"]?.string ?? "", short: true)
                    ReviewLine(title: "\(day): \(j["summary"]?.string ?? "")", sub: j["mood"]?.string ?? "") { go("nexus://file/" + reviewPath(j["path"]?.string ?? "")) }
                }
            }
        }
    }

    @ViewBuilder var waiting: some View {
        let rows: [JSONValue] = v["waiting"]?.array ?? []
        if !rows.isEmpty {
            ReviewPart("Waiting on others", says: "\(rows.count)", id: "review-waiting") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, w in
                    HStack(spacing: 8) {
                        ReviewLine(title: w["title"]?.string ?? "", sub: Self.since(w)) { open(w["id"]?.string ?? "") }
                        if let from = w["replied"]?["from"]?.string {
                            Chip(text: "\(from) replied", color: Theme.accent).accessibilityIdentifier("review-replied")
                        } else { Text("no answer yet").font(.nx(.caption)).foregroundStyle(Kit.faint).fixedSize() }
                    }
                }
            }
        }
    }

    @ViewBuilder var people: some View {
        let rows: [JSONValue] = v["seeDue"]?.array ?? []
        if !rows.isEmpty {
            ReviewPart("People to see", says: "by how often you meet", id: "review-see") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 8) {
                        ReviewLine(title: p["name"]?.string ?? "", sub: Self.meets(p)) { go("nexus://subject/" + reviewPath(p["ws"]?.string ?? "")) }
                        dueWords(p["due"]?.string ?? "")
                    }
                }
            }
        }
    }

    private func dueWords(_ due: String) -> some View {
        let late: Int = Days.between(due, (v["today"]?.string ?? Days.today()))
        let words: String = late > 0 ? "due \(DayWords.plural(late, "day")) ago" : late == 0 ? "due today" : "by \(DayWords.day(due))"
        return Text(words).font(.nx(.caption)).foregroundStyle(late > 0 ? Theme.soon : Kit.faint).fixedSize()
    }

    private static func since(_ w: JSONValue) -> String {
        let on: String = w["on"]?.string ?? ""
        guard let s = w["since"]?.string else { return on }
        return on.isEmpty ? "since \(DayWords.day(s))" : "\(on), since \(DayWords.day(s))"
    }

    private static func meets(_ p: JSONValue) -> String {
        let often: String = p["cadence"]?.string ?? ""
        guard let seen = p["seen"]?.string else { return often }
        return often.isEmpty ? "last seen \(DayWords.day(seen))" : "\(often), last seen \(DayWords.day(seen))"
    }

}

private func reviewPath(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s }

/// A row that opens what it names: its words, and quieter ones under them.
private struct ReviewLine: View {
    let title: String
    let sub: String
    let run: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                if !sub.isEmpty { Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            .frame(maxWidth: .infinity, minHeight: max(space.tap, 40), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ReviewRoadmap: View {
    let all: [JSONValue]
    let past: Bool
    let go: (String) -> Void

    /// what shipped first, then what waits on him
    private static let order = ["shipped", "built", "waiting", "building", "asked", "later", "parked"]
    private static let status: [String: String] = ["waiting": "Waits on you", "asked": "Nobody on it", "building": "Being built", "built": "Built, ships by itself",
                                                   "later": "Later", "parked": "Parked", "shipped": "Shipped"]

    /// its name, and who is on it where someone is
    private static func title(_ x: JSONValue) -> String {
        let owner: String = x["owner"]?.string ?? "", name: String = x["title"]?.string ?? ""
        return owner.isEmpty ? name : "\(name) (\(owner))"
    }

    var body: some View {
        ReviewPart("Roadmap", says: past ? "what moved that week" : "what moved this week", id: "review-roadmap") {
            ForEach(Self.order, id: \.self) { s in
                let rows: [NamesLine.Name] = all.filter { $0["status"]?.string == s }.map { NamesLine.Name(id: $0["id"]?.string ?? "", title: Self.title($0)) }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(Self.status[s] ?? s) \(rows.count)").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                        NamesLine(items: rows) { go("nexus://idea/" + reviewPath($0)) }
                    }
                }
            }
        }
    }
}
