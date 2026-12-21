import SwiftUI
import NexusCore

/// The Planner's tools from the laptop (desktop PlanTools.tsx, WeeklyReview.tsx): Find time and the Weekly review, opened from the
/// Planner's toolbar and the evening shutdown. Free time is worked out here with this device's own calendars (EventKit), as the
/// Planner draws it, so it counts the events the iPad sees; the rest is the laptop's own backend over the data folder.
enum PlanTools {
    /// a day's timed events as busy stretches, as the Planner counts them
    @MainActor
    static func spans(_ cal: CalendarStore, from first: String, through last: String) -> (String) -> [TodayPlan.Span] {
        var byDay: [String: [TodayPlan.Span]] = [:]
        if cal.eventsOnPlan {
            for e in cal.events(from: first, through: last) where !e.allDay {
                for d in e.days where d >= first && d <= last {
                    if let c = DayLayout.clip(start: e.start, end: e.end, day: d) { byDay[d, default: []].append(TodayPlan.Span(c.start, max(c.end, c.start + 15))) }
                }
            }
        }
        return { byDay[$0] ?? [] }
    }

    static var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// to the quarter hour, "0m" for none (the laptop's about)
    static func about(_ min: Int) -> String {
        let q: Int = (min + 7) / 15 * 15
        let d = dur(q)
        return d.isEmpty ? "0m" : d
    }

    static func clock(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }

    /// "1h 30m", as the laptop's dur
    static func dur(_ min: Int) -> String {
        guard min > 0 else { return "" }
        let h = min / 60, m = min % 60
        return h > 0 ? (m > 0 ? "\(h)h \(m)m" : "\(h)h") : "\(m)m"
    }
}

/// Find time (the laptop's FindTime): free stretches of 30 minutes, an hour or two hours in the next week; a stretch opens its day.
struct FindTimeSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    var onDay: (String) -> Void
    @State private var want = 60

    var body: some View {
        let today = store.today
        let slots = WeekPlan.findTime(store.planning, start: today, now: PlanTools.nowMinutes, minutes: want, days: 7,
                                      events: PlanTools.spans(cal, from: today, through: Days.add(today, 6)))
        let days = slots.reduce(into: [String]()) { if $0.last != $1.day { $0.append($1.day) } }
        NavigationStack {
            List {
                Section {
                    Picker("How long", selection: $want) {
                        Text("30m").tag(30); Text("1h").tag(60); Text("2h").tag(120)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("find-time-want")
                } footer: {
                    Text("Between your events and timed tasks, 8 am to 10 pm, from now. Tap one to open its day in the Planner.")
                }
                if slots.isEmpty {
                    Text("No free \(PlanTools.dur(want)) in the next week.").foregroundStyle(.secondary).accessibilityIdentifier("find-time-none")
                }
                ForEach(days, id: \.self) { d in
                    Section(DayWords.day(d)) {
                        ForEach(slots.filter { $0.day == d }, id: \.span) { s in
                            Button { onDay(d); dismiss() } label: {
                                HStack {
                                    Text("\(PlanTools.clock(s.span.start)) – \(PlanTools.clock(s.span.end))").monospacedDigit().foregroundStyle(Kit.ink)
                                    Spacer()
                                    Text(PlanTools.dur(s.span.minutes)).foregroundStyle(.secondary)
                                }
                                .font(.nx(.callout))
                            }
                            .accessibilityIdentifier("find-time-slot")
                        }
                    }
                }
            }
            .navigationTitle("Find time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The weekly review (the laptop's WeeklyReview.tsx, backend review.rs `weekReview`): close the week and set up the next on one calm
/// page: done by subject, time by subject against last week, what slipped (each to today or tomorrow, or let go), who you wait on and
/// who answered, the coming week's deadlines and busiest days (with this device's calendars), and a note of your own in
/// reviews/<Monday>.md.
struct WeeklyReviewSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @State private var v: JSONValue?
    @State private var problem: String?
    @State private var note = ""
    @State private var noteState = ""
    @State private var saving: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let v { content(v) } else if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.late)
                    } else { ProgressView().frame(maxWidth: .infinity) }
                }
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle("Close the week")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { saveNow(); dismiss() }.accessibilityIdentifier("review-done-button") } }
        }
        .task { await load(first: true) }
    }

    private func n(_ k: Int, _ w: String) -> String { "\(k) \(w)\(k == 1 ? "" : "s")" }
    private func spent(_ ms: Double) -> String { PlanTools.dur(Int(ms / 60_000)) }

    /// the review's first lines, as the laptop's: done, time against last week, slipped, deadlines, next week's busiest day
    private func summary(_ v: JSONValue, slipped: Int, coming: Int, busiest: WeekPlan.Day?) -> String {
        let trackedMs: Double = v["trackedMs"]?.number ?? 0
        let lastMs: Double = v["lastWeekMs"]?.number ?? 0
        let more: Double = trackedMs - lastMs
        var out = "\(n(Int(v["doneCount"]?.number ?? 0), "task")) done"
        if trackedMs > 0 {
            out += ", \(spent(trackedMs)) tracked"
            if lastMs > 0 {
                let diff = more >= 0 ? (spent(more).isEmpty ? "0m" : spent(more)) + " more" : spent(-more) + " less"
                out += " (\(diff) than last week)"
            }
        }
        out += ". "
        out += slipped == 0 ? "Nothing slipped. " : "\(n(slipped, "task")) slipped. "
        out += coming == 0 ? "No deadlines in the coming week" : "\(n(coming, "deadline")) in the coming week"
        if let b = busiest, b.load > 0 { out += "; next week's busiest day is \(DayWords.day(b.date))" }
        return out + "."
    }

    /// the longest bar of the Time section (this week's or last week's), at least 1
    static func top(_ tracked: [JSONValue]) -> Double {
        var top: Double = 1
        for t in tracked {
            let ms: Double = t["ms"]?.number ?? 0
            let last: Double = t["lastMs"]?.number ?? 0
            top = max(top, ms, last)
        }
        return top
    }

    static func deadline(_ c: JSONValue) -> String {
        let exam = c["exam"]?.bool == true ? "Exam: " : ""
        let star = c["key"]?.bool == true ? " ★" : ""
        return "\(exam)\(c["title"]?.string ?? "")\(star)"
    }

    @ViewBuilder private func content(_ v: JSONValue) -> some View {
        let today = store.today
        let next = v["next"]?["from"]?.string ?? Days.add(today, 1)
        let week = WeekPlan.week(store.planning, start: next, now: PlanTools.nowMinutes, days: 7,
                                 events: PlanTools.spans(cal, from: next, through: Days.add(next, 6)))
        let busiest = week.days.max { $0.load < $1.load }
        let done = v["done"]?.array ?? [], tracked = v["tracked"]?.array ?? [], slipped = v["slipped"]?.array ?? []
        let waiting = v["waiting"]?.array ?? [], coming = v["coming"]?.array ?? [], goals = v["goals"]?.array ?? []
        Text("Weekly review · \(DayWords.day(v["from"]?.string ?? "")) to \(DayWords.day(v["to"]?.string ?? ""))")
            .font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
        Text(summary(v, slipped: slipped.count, coming: coming.count, busiest: busiest))
            .font(.nx(.body)).foregroundStyle(Kit.ink)
            .accessibilityIdentifier("review-sum")
        // the report card (the laptop's): mastery gained, grades this week, habits and sleep
        ReportCardParts()

        if !goals.isEmpty {
            section("This week's goals", "\(goals.filter { $0["done"]?.bool == true }.count) of \(goals.count) met") {
                ForEach(Array(goals.enumerated()), id: \.offset) { _, g in
                    Label(g["text"]?.string ?? "", systemImage: g["done"]?.bool == true ? "checkmark" : "flag").font(.nx(.callout))
                }
            }
        }
        section("Done this week", "by subject") {
            if done.isEmpty { Text("Nothing ticked off this week yet.").font(.nx(.callout)).foregroundStyle(Kit.faint) }
            ForEach(Array(done.enumerated()), id: \.offset) { _, g in
                let items = (g["items"]?.array ?? []).compactMap { $0["title"]?.string }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle().fill(store.color(workstream: g["ws"]?["id"]?.string)).frame(width: 8, height: 8)
                        Text(g["ws"]?["name"]?.string ?? "").font(.nx(.subheadline, .semibold))
                        Text("\(items.count)").font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    DoneChips(items: items)
                }
            }
        }
        .accessibilityIdentifier("review-done")
        if !tracked.isEmpty {
            section("Time", "this week against last") {
                let top = Self.top(tracked)
                ForEach(Array(tracked.enumerated()), id: \.offset) { _, t in
                    let ms = t["ms"]?.number ?? 0, last = t["lastMs"]?.number ?? 0
                    HStack(spacing: 8) {
                        Text(t["ws"]?["name"]?.string ?? "").font(.nx(.callout)).frame(width: 120, alignment: .leading).lineLimit(1)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Kit.line).frame(height: 6)
                                Capsule().fill(store.color(workstream: t["ws"]?["id"]?.string)).frame(width: geo.size.width * ms / top, height: 6)
                                Rectangle().fill(Kit.muted).frame(width: 2, height: 12).offset(x: geo.size.width * last / top)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .frame(height: 14)
                        Text(spent(ms).isEmpty ? "0m" : spent(ms)).font(.nx(.caption)).monospacedDigit().frame(width: 56, alignment: .trailing)
                    }
                }
            }
            .accessibilityIdentifier("review-time")
        }
        if !slipped.isEmpty {
            section("Slipped", "to a day, or let go") {
                ForEach(Array(slipped.enumerated()), id: \.offset) { _, r in slipRow(r, today: today) }
            }
            .accessibilityIdentifier("review-slipped")
        }
        if !waiting.isEmpty {
            section("Waiting on", nil) {
                ForEach(Array(waiting.enumerated()), id: \.offset) { _, w in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w["title"]?.string ?? "").font(.nx(.callout)).foregroundStyle(Kit.ink)
                            Text([w["on"]?.string, w["since"]?.string.map { "since \(DayWords.day($0))" }].compactMap { $0 }.joined(separator: ", "))
                                .font(.nx(.caption)).foregroundStyle(Kit.muted)
                        }
                        Spacer()
                        if let from = w["replied"]?["from"]?.string {
                            Chip(text: "\(from) replied", color: Theme.accent).accessibilityIdentifier("review-replied")
                        } else { Text("no answer yet").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                    }
                }
            }
            .accessibilityIdentifier("review-waiting")
        }
        section("Next week", "\(DayWords.day(next)) to \(DayWords.day(Days.add(next, 6))), and the deadlines by then") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(week.days, id: \.date) { d in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DayWords.day(d.date)).font(.nx(.caption, .semibold))
                            Text(d.load > 0 ? PlanTools.dur(d.load) : "–").font(.nx(.callout, .medium)).foregroundStyle(d.over ? Theme.late : Kit.ink)
                            Text("\(PlanTools.about(d.free)) free").font(.nx(.caption2)).foregroundStyle(Kit.muted)
                        }
                        .padding(8)
                        .frame(minWidth: 84, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .accessibilityIdentifier("review-days")
            if coming.isEmpty { Text("No deadlines in the coming week.").font(.nx(.callout)).foregroundStyle(Kit.faint) }
            ForEach(Array(coming.enumerated()), id: \.offset) { _, c in
                HStack(spacing: 6) {
                    Circle().fill(store.color(workstream: c["ws"]?["id"]?.string)).frame(width: 8, height: 8)
                    Text(Self.deadline(c)).font(.nx(.callout))
                    Spacer()
                    Text(DayWords.day(c["due"]?.string ?? "")).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
        }
        section("Your note", "what went well, what to change, next week's focus") {
            // the one text part (RichTextField), saved a moment after typing stops
            RichTextField(text: $note, placeholder: "How the week went", minHeight: 110, id: "review-note")
                .onChange(of: note) { _, _ in noteChanged() }
            Text(noteState).font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("review-note-state")
        }
    }

    private func section<C: View>(_ title: String, _ sub: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: title, note: sub)
            VStack(alignment: .leading, spacing: 8) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface(Kit.rests, radius: 14)
        }
        .accessibilityElement(children: .contain)
    }

    /// a row still open from earlier (the laptop's SlipRow with Today, Tomorrow and Let go)
    private func slipRow(_ r: JSONValue, today: String) -> some View {
        let t = r["id"]?.string.flatMap { store.task($0) }
        let carry = r["why"]?.string == "carry", was = r["was"]?.string
        let planned = r["planned"]?.bool == true, repeats = r["repeat"]?.bool == true
        let from: String? = carry ? was : (planned && was == nil ? today : nil)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r["title"]?.string ?? "").font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                if let was { Text("was \(DayWords.day(was))").font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 6)
            if let t, store.canEdit(t) {
                Button("Today") { act { store.move(t, from: carry ? was : nil, to: today) } }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("review-today")
                if !repeats {
                    Button("Tomorrow") { act { store.move(t, from: from, to: Days.add(today, 1)) } }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("review-tomorrow")
                }
                if planned && !repeats && was == nil {
                    Button("Let go") { act { store.unplan(t, from: today) } }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("review-letgo")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-slip")
    }

    private func act(_ f: () -> Void) {
        withAnimation(Kit.spring) { f() }
        Task { await load(first: false) }
    }

    private func load(first: Bool) async {
        let folder = store.folder
        do {
            let got = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("weekReview", [], folder: folder) }.value
            v = got
            if first {
                note = got["note"]?["text"]?.string ?? ""
                noteState = "Kept in \(got["note"]?["path"]?.string ?? "reviews")"
            }
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }

    private func noteChanged() {
        guard v != nil else { return }
        noteState = "Saving…"
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { saveNow() } }
    }

    private func saveNow() {
        guard let path = v?["note"]?["path"]?.string, noteState == "Saving…", store.snapshot.readOnlyReason == nil else { return }
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(path), note)
            store.didWrite(touched: [path])
            noteState = "Kept in \(path)"
        } catch { noteState = "Couldn't keep it: \(error.localizedDescription)" }
    }
}
