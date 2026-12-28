import NexusCore
import SwiftUI

/// The weekly review (the laptop's WeeklyReview.tsx, backend review.rs `weekReview`; the week as seven skies since Dec 23 2026): close
/// the week and set up the next on one calm page: the week behind as Home's skies (WeekSkies.swift), what slipped as one list, each to
/// a day or let go, next week's load by day (with this device's calendars) and its deadlines, hours by subject against last week, the
/// report card (ReportCard.swift), what was done by subject, what moved on Roadmap, his evening check-ins, who he waits on, the people
/// to see, and a note of his own in reviews/<Monday>.md. It opens from the Planner's tools and the evening shutdown.
struct WeeklyReviewSheet: View {
    /// closes the sheet this one stands on, when a row opens a place behind both
    var leaving: () -> Void = {}
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @State private var v: JSONValue?
    @State private var card: JSONValue?
    @State private var studied: [String: Int] = [:]
    @State private var width: CGFloat = 0
    @State private var opened: TaskOver?
    @State private var problem: String?
    @State private var note = ""
    /// the note as the file has it
    @State private var noteKept = ""
    @State private var noteState = ""
    @State private var saving: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let v { content(v) } else if let problem {
                        ProblemNote(what: problem)
                    } else { LoadingNote(what: "Looking back over your week") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(Device.isPhone ? 16 : 24)
            }
            .background(Kit.page)
            // the page says it in large: the bar keeps the name for VoiceOver and shows only Done
            .navigationTitle("Weekly review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { saveNow(); dismiss() }.accessibilityIdentifier("review-done-button") }
            }
            .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
        }
        // read again after every change to the folder: a move here, a tick, a task opened over the page
        .task(id: store.snapshot.loadedAt) { await load() }
        .skySheet()
    }

    private func open(_ id: String) { if store.task(id) != nil { opened = TaskOver(id: id) } }

    /// A place behind the sheet: both sheets close first, then it opens.
    private func go(_ link: String) {
        guard let url = URL(string: link) else { return }
        saveNow()
        dismiss()
        leaving()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            WindowRouter.shared.link = url
        }
    }

    // MARK: the page

    @ViewBuilder
    private func content(_ v: JSONValue) -> some View {
        let next: String = v["next"]?["from"]?.string ?? Days.add(store.today, 1)
        let events = PlanTools.spans(cal, from: next, through: Days.add(next, 6))
        let week = WeekPlan.week(store.planning, start: next, now: PlanTools.nowMinutes, days: 7, events: events)
        let days: [DoneStars.Day] = Self.days(v, today: store.today)
        let best: String? = DoneStars.most(days)
        VStack(alignment: .leading, spacing: 12) {
            ReviewHead(v: v, card: card, best: best, busiest: week.days.max { $0.load < $1.load }, wide: width >= 620)
            WeekSkies(days: days, best: best, studied: studied, now: HomeClock.minute(Date()), width: width, open: open)
        }
        goals(v)
        slipped(v)
        ReviewNextWeek(v: v, week: week, events: week.days.map { events($0.date).count }, open: open, plan: plan, planner: { go("nexus://planner") })
        ReviewHours(v: v, card: card)
        // the rest of the report card (the laptop's): mastery gained, grades this week, time and grade, habits and sleep
        if let card { ReportCardParts(card: card) }
        done(v)
        ReviewMore(v: v, open: open, go: go)
        ReviewSection(title: "Your note", note: "what went well, what to change, next week's focus") {
            // the one text part (RichTextField), saved a moment after typing stops
            RichTextField(text: $note, placeholder: "Went well… · To change… · Next week I'll focus on…", minHeight: 110, id: "review-note")
                .onChange(of: note) { _, _ in noteChanged() }
            Text(noteState).font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("review-note-state")
        }
    }

    static func days(_ v: JSONValue, today: String) -> [DoneStars.Day] {
        var rows: [(star: DoneStars.Star, on: String)] = []
        for g in v["done"]?.array ?? [] {
            for s in stars(g) { rows.append(s) }
        }
        return DoneStars.week(from: v["from"]?.string ?? today, today: today, done: rows)
    }

    /// One subject's done tasks, each with its day.
    static func stars(_ g: JSONValue) -> [(star: DoneStars.Star, on: String)] {
        let ws: String? = g["ws"]?["id"]?.string
        return (g["items"]?.array ?? []).map { x in
            (star: DoneStars.Star(id: x["id"]?.string ?? "", title: x["title"]?.string ?? "", workstream: ws), on: x["on"]?.string ?? "")
        }
    }

    @ViewBuilder
    private func goals(_ v: JSONValue) -> some View {
        let goals: [JSONValue] = v["goals"]?.array ?? []
        let met: Int = goals.filter { $0["done"]?.bool == true }.count
        if !goals.isEmpty {
            ReviewSection(title: "This week's goals", note: "\(met) of \(goals.count) met") {
                ForEach(Array(goals.enumerated()), id: \.offset) { _, g in
                    let done: Bool = g["done"]?.bool == true
                    Label(g["text"]?.string ?? "", systemImage: done ? "checkmark" : "flag").font(.nx(.callout)).foregroundStyle(done ? Theme.accent : Kit.ink)
                }
            }
        }
    }

    // MARK: what slipped

    private struct Slip: Identifiable { let task: NexusTask; let was: String?; let late: Bool; var id: String { task.id } }

    @ViewBuilder
    private func slipped(_ v: JSONValue) -> some View {
        let rows: [Slip] = (v["slipped"]?.array ?? []).compactMap { r -> Slip? in
            guard let t = store.task(r["id"]?.string), !t.done else { return nil }
            return Slip(task: t, was: r["was"]?.string, late: r["why"]?.string == "late")
        }
        if !rows.isEmpty {
            ReviewSection(title: "What slipped", note: "to a day, or let go") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { r in
                        if r.id != rows.first?.id { Divider().padding(.leading, 34) }
                        SlipLine(task: r.task, today: store.today, was: r.was, late: r.late, acts: [.today, .tomorrow, .letGo], id: { "review-\($0)" }, open: open)
                            .accessibilityIdentifier("review-slip")
                    }
                }
            }
            .accessibilityIdentifier("review-slipped")
        }
    }

    @ViewBuilder
    private func done(_ v: JSONValue) -> some View {
        let groups: [JSONValue] = v["done"]?.array ?? []
        ReviewSection(title: "Done this week", note: "by subject") {
            if groups.isEmpty { Text("Nothing ticked off this week yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                let stars: [DoneStars.Star] = Self.stars(g).map(\.star)
                if i > 0 { Divider() }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        SubjectDot(color: store.color(workstream: g["ws"]?["id"]?.string), size: 8)
                        Text(g["ws"]?["name"]?.string ?? "").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        Text("\(stars.count)").font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    DoneNames(items: stars, ink: Kit.ink, open: open)
                }
            }
        }
        .accessibilityIdentifier("review-done")
    }

    // MARK: the folder

    /// Plan it: a day of its own for a big deadline, the one with the most room before it (the backend's `planFit`, as the laptop's).
    private func plan(_ id: String) {
        let folder = store.folder
        Task {
            let got = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("planFit", [("id", .string(id))], folder: folder) }.value
            guard let got, let t = store.task(id), store.canEdit(t) else { return }
            withAnimation(Kit.spring) { store.plan(t, on: got["day"]?.string ?? store.today) }
        }
    }

    private func load() async {
        let folder = store.folder, first = v == nil
        do {
            let got = try await Task.detached(priority: .userInitiated) { () throws -> [JSONValue?] in
                let b = SharedBackend.shared
                let review = try b.call("weekReview", [], folder: folder)
                // (only looked at: the laptop alone keeps the week's numbers in reviews/<Monday>.card.json)
                let card = try? b.call("weekCard", [("peek", .bool(true))], folder: folder)
                return [review, card, try? b.call("time", [], folder: folder)]
            }.value
            v = got[0]
            card = got[1]
            var by: [String: Int] = [:]
            for d in got[2]?["week"]?["days"]?.array ?? [] { by[d["date"]?.string ?? ""] = Int((d["ms"]?.number ?? 0) / 60_000) }
            studied = by
            problem = nil
            if first {
                noteKept = got[0]?["note"]?["text"]?.string ?? ""
                note = noteKept
                noteState = "Kept in \(got[0]?["note"]?["path"]?.string ?? "reviews")"
            }
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }

    private func noteChanged() {
        guard v != nil, note != noteKept || noteState == "Saving…" else { return }
        noteState = "Saving…"
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { saveNow() } }
    }

    private func saveNow() {
        guard let path = v?["note"]?["path"]?.string, noteState == "Saving…", store.snapshot.readOnlyReason == nil else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(path), note)
            noteKept = note
            store.didWrite(touched: [path])
            noteState = "Kept in \(path)"
        } catch { noteState = "Couldn't keep it: \(error.localizedDescription)" }
    }
}

/// A part of the review: its heading and its rows on the resting tone.
struct ReviewSection<C: View>: View {
    let title: String
    var note: String?
    /// something at the heading's end (Open the Planner)
    var act: (words: String, id: String, run: () -> Void)?
    @ViewBuilder let content: () -> C

    init(title: String, note: String? = nil, act: (words: String, id: String, run: () -> Void)? = nil, @ViewBuilder content: @escaping () -> C) {
        self.title = title
        self.note = note
        self.act = act
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHead(title: title, note: note)
                if let act {
                    Spacer(minLength: 8)
                    Button(act.words, action: act.run).buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier(act.id)
                }
            }
            VStack(alignment: .leading, spacing: 9) { content() }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface(Kit.rests, radius: 16)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: the head

/// The week in a sentence and three figures: studied (against the same days last week), done and slipped.
private struct ReviewHead: View {
    let v: JSONValue
    let card: JSONValue?
    let best: String?
    let busiest: WeekPlan.Day?
    let wide: Bool

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 24) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                figures(.trailing).fixedSize()
            }
        } else {
            VStack(alignment: .leading, spacing: 14) { words; figures(.leading) }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            // the week beside the title, or under it where the two don't fit
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { title.fixedSize(); dates.fixedSize() }
                VStack(alignment: .leading, spacing: 2) { title; dates }
            }
            sentence.font(.nx(wide ? .body : .subheadline)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("review-sum")
        }
    }

    private var title: some View {
        Text("Weekly review").font(.nx(size: wide ? 32 : 28, .bold, display: true, relativeTo: .largeTitle)).foregroundStyle(Kit.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var dates: some View {
        Text("\(DayWords.day(v["from"]?.string ?? "")) to \(DayWords.day(v["to"]?.string ?? ""))").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
    }

    private var sentence: Text {
        let done: Int = v["doneCount"]?.int ?? 0
        let coming: Int = v["coming"]?.array?.count ?? 0
        var a: String = done > 0 ? DayWords.plural(done, "task") + " done" : "Nothing ticked off this week yet"
        if done > 0, let best { a += ", the most on " + TodayView.weekday(best) }
        var b: String = coming > 0 ? DayWords.plural(coming, "deadline") + " by " + DayWords.day(v["next"]?["to"]?.string ?? "") : "No deadlines by next Sunday"
        if let d = busiest, d.load > 0 { b += ", and next week's busiest day is " + TodayView.weekday(d.date) }
        return Text(a + ". ").fontWeight(.semibold) + Text(b + ".")
    }

    /// "+5m on this day last week"
    private var change: String? {
        let toDay: Bool = card?["toDay"]?.bool == true
        let now: Double = card?["studyMs"]?.number ?? v["trackedMs"]?.number ?? 0
        let last: Double = card?["lastStudyMs"]?.number ?? v["lastWeekMs"]?.number ?? 0
        guard last > 0 else { return nil }
        let more = Int(((now - last) / 60_000).rounded())
        let by: String = more == 0 ? "0m" : TimeWords.dur(abs(more))
        return (more >= 0 ? "+" : "−") + by + (toDay ? " on this day last week" : " on last week")
    }

    private func figures(_ side: HorizontalAlignment) -> some View {
        let mins = Int(((v["trackedMs"]?.number ?? 0) / 60_000).rounded())
        return HStack(alignment: .top, spacing: 24) {
            figure(mins > 0 ? TimeWords.dur(mins) : "0m", "studied", change, side)
            figure("\(v["doneCount"]?.int ?? 0)", "done", nil, side)
            figure("\(v["slipped"]?.array?.count ?? 0)", "slipped", nil, side)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-figs")
    }

    private func figure(_ n: String, _ word: String, _ small: String?, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            Text(n).font(.nx(size: 26, .bold, display: true, relativeTo: .title)).foregroundStyle(Kit.ink)
            Text(word).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
            if let small { Text(small).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: next week

/// Next week's load by day against its free time, and the deadlines by then; a big one with no time planned offers Plan it.
private struct ReviewNextWeek: View {
    let v: JSONValue
    let week: WeekPlan.Week
    let events: [Int]
    let open: (String) -> Void
    let plan: (String) -> Void
    let planner: () -> Void
    @Environment(NexusStore.self) private var store

    var body: some View {
        let coming: [JSONValue] = v["coming"]?.array ?? []
        let top: Int = max(1, week.days.map { max($0.load, $0.free) }.max() ?? 1)
        ReviewSection(title: "Next week", note: "\(DayWords.day(week.start)) to \(DayWords.day(Days.add(week.start, 6)))", act: ("Open the Planner", "review-open-planner", planner)) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(week.days.enumerated()), id: \.element.date) { i, d in
                    day(d, events: i < events.count ? events[i] : 0, top: top)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-days")
            Divider()
            if coming.isEmpty { Text("No deadlines in the coming week.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(Array(coming.enumerated()), id: \.offset) { _, c in deadline(c) }
        }
    }

    private func day(_ d: WeekPlan.Day, events: Int, top: Int) -> some View {
        let load: String = d.load > 0 ? TimeWords.dur(d.load) : "–"
        let free: String = "\(TimeWords.about(d.free)) free" + (events > 0 ? " · " + DayWords.plural(events, "event") : "")
        return HStack(spacing: 10) {
            Text(TodayView.weekday(d.date, short: true)).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).frame(width: 38, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.line)
                    Capsule().fill(d.over ? Theme.late : Kit.muted).frame(width: g.size.width * CGFloat(d.load) / CGFloat(top))
                }
            }
            .frame(height: 6)
            Text(load).font(.nx(.subheadline, .medium)).foregroundStyle(d.over ? Theme.late : Kit.ink).monospacedDigit().frame(width: 58, alignment: .trailing)
            Text(free).font(.nx(.caption)).foregroundStyle(Kit.muted).frame(width: Device.isPhone ? 104 : 130, alignment: .leading)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TodayView.weekday(d.date)): \(d.load > 0 ? load + " planned" : "nothing planned"), \(free)")
        .accessibilityIdentifier("review-day")
    }

    static func title(_ c: JSONValue) -> String {
        let exam: String = c["exam"]?.bool == true ? "Exam: " : ""
        let star: String = c["key"]?.bool == true ? " ★" : ""
        return "\(exam)\(c["title"]?.string ?? "")\(star)"
    }

    private func deadline(_ c: JSONValue) -> some View {
        let id: String = c["id"]?.string ?? ""
        let big: Bool = (c["est"]?.number ?? 0) >= 60 || c["key"]?.bool == true
        let unplanned: Bool = c["planned"]?.bool == false && big
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            SubjectDot(color: store.color(workstream: c["ws"]?["id"]?.string))
            VStack(alignment: .leading, spacing: 4) {
                Button { open(id) } label: {
                    Text(Self.title(c)).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if unplanned && store.snapshot.readOnlyReason == nil {
                    Button { plan(id) } label: {
                        Text("not planned · Plan it").font(.nx(.caption, .medium)).foregroundStyle(Theme.soon)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plans it on the day with the most room before it")
                    .accessibilityIdentifier("review-plan-it")
                }
            }
            Text(DayWords.day(c["due"]?.string ?? "")).font(.nx(.caption)).foregroundStyle(Kit.muted).fixedSize()
        }
        .padding(.vertical, 2)
    }
}

// MARK: hours by subject

/// Each subject's hours this week, last week's as a mark on its bar, the change, and under it the goal and what was planned.
private struct ReviewHours: View {
    let v: JSONValue
    let card: JSONValue?
    @Environment(NexusStore.self) private var store

    var body: some View {
        let rows: [JSONValue] = v["tracked"]?.array ?? []
        if !rows.isEmpty {
            let top: Double = Self.top(rows)
            ReviewSection(title: "Hours by subject", note: "the mark is last week") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, t in row(t, top: top) }
            }
            .accessibilityIdentifier("review-time")
        }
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
    private func before(_ t: JSONValue) -> Double {
        let id: String? = t["ws"]?["id"]?.string
        for h in card?["hours"]?.array ?? [] where id != nil && h["ws"]?["id"]?.string == id { return h["lastMs"]?.number ?? 0 }
        return t["lastMs"]?.number ?? 0
    }

    private func row(_ t: JSONValue, top: Double) -> some View {
        let ms: Double = t["ms"]?.number ?? 0, last: Double = t["lastMs"]?.number ?? 0
        let mins = Int((ms / 60_000).rounded())
        let more: Int = mins - Int((before(t) / 60_000).rounded())
        let under: String = Self.under(t)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                SubjectDot(color: store.color(workstream: t["ws"]?["id"]?.string), size: 8)
                Text(t["ws"]?["name"]?.string ?? "Tasks since deleted").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 8)
                Text(mins > 0 ? TimeWords.dur(mins) : "0m").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                Text(more == 0 ? "same" : (more > 0 ? "+" : "−") + TimeWords.dur(abs(more))).font(.nx(.caption, .medium)).monospacedDigit()
                    .foregroundStyle(more == 0 ? Kit.faint : more > 0 ? Theme.accent : Theme.late)
                    .frame(minWidth: 58, alignment: .trailing)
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

/// What moved on Roadmap, his evening check-ins in his own words, who he waits on and the people due a meeting.
private struct ReviewMore: View {
    let v: JSONValue
    let open: (String) -> Void
    let go: (String) -> Void
    @Environment(NexusStore.self) private var store

    /// what shipped first, then what waits on him
    private static let order = ["shipped", "built", "waiting", "building", "asked", "later", "parked"]
    private static let status: [String: String] = ["waiting": "Waits on you", "asked": "Nobody on it", "building": "Being built", "built": "Built, ships by itself",
                                                   "later": "Later", "parked": "Parked", "shipped": "Shipped"]

    var body: some View {
        roadmap(v["roadmap"]?.array ?? [])
        journal(v["journal"]?.array ?? [])
        waiting(v["waiting"]?.array ?? [])
        people(v["seeDue"]?.array ?? [])
    }

    @ViewBuilder
    private func roadmap(_ all: [JSONValue]) -> some View {
        if !all.isEmpty {
            ReviewSection(title: "Roadmap", note: "what shipped and what moved this week") {
                ForEach(Self.order, id: \.self) { s in
                    let rows: [JSONValue] = all.filter { $0["status"]?.string == s }
                    if !rows.isEmpty {
                        Text("\(Self.status[s] ?? s) \(rows.count)").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, x in
                            line(x["title"]?.string ?? "", x["owner"]?.string ?? "") { go("nexus://idea/" + Self.path(x["id"]?.string ?? "")) }
                        }
                    }
                }
            }
            .accessibilityIdentifier("review-roadmap")
        }
    }

    @ViewBuilder
    private func journal(_ rows: [JSONValue]) -> some View {
        if !rows.isEmpty {
            ReviewSection(title: "In your words", note: "your evening check-ins this week") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, j in
                    let day: String = TodayView.weekday(j["day"]?.string ?? "", short: true)
                    line("\(day): \(j["summary"]?.string ?? "")", j["mood"]?.string ?? "") { go("nexus://file/" + Self.path(j["path"]?.string ?? "")) }
                }
            }
            .accessibilityIdentifier("review-journal")
        }
    }

    @ViewBuilder
    private func waiting(_ rows: [JSONValue]) -> some View {
        if !rows.isEmpty {
            ReviewSection(title: "Waiting on") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, w in
                    HStack(spacing: 8) {
                        line(w["title"]?.string ?? "", Self.since(w)) { open(w["id"]?.string ?? "") }
                        if let from = w["replied"]?["from"]?.string {
                            Chip(text: "\(from) replied", color: Theme.accent).accessibilityIdentifier("review-replied")
                        } else { Text("no answer yet").font(.nx(.caption)).foregroundStyle(Kit.faint).fixedSize() }
                    }
                }
            }
            .accessibilityIdentifier("review-waiting")
        }
    }

    @ViewBuilder
    private func people(_ rows: [JSONValue]) -> some View {
        if !rows.isEmpty {
            ReviewSection(title: "People to see", note: "by how often you meet") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 8) {
                        line(p["name"]?.string ?? "", Self.meets(p)) { go("nexus://subject/" + Self.path(p["ws"]?.string ?? "")) }
                        dueWords(p["due"]?.string ?? "")
                    }
                }
            }
            .accessibilityIdentifier("review-see")
        }
    }

    private func dueWords(_ due: String) -> some View {
        let late: Int = Days.between(due, store.today)
        let words: String = late > 0 ? "due \(DayWords.plural(late, "day")) ago" : late == 0 ? "due today" : "by \(DayWords.day(due))"
        return Text(words).font(.nx(.caption)).foregroundStyle(late > 0 ? Theme.soon : Kit.faint).fixedSize()
    }

    private func line(_ title: String, _ sub: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                if !sub.isEmpty { Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

    private static func path(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s }
}
