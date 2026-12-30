import SwiftUI
import NexusCore
import UniformTypeIdentifiers

// Today's parts, as the new laptop app draws them (nexus desktop/src/screens/Today.tsx and planning.css): the Key date countdowns,
// From Study, Next up, a row of your list, the day's hours, Slipped and the look at tomorrow.

/// Minutes and times as the new look says them (the laptop's dates.ts).
enum TimeWords {
    /// 90 as "1h 30m", 45 as "45m", 120 as "2h"; 0 as "".
    static func dur(_ min: Int) -> String {
        guard min > 0 else { return "" }
        let h = min / 60, m = min % 60
        return h > 0 ? (m > 0 ? "\(h)h \(m)m" : "\(h)h") : "\(m)m"
    }
    /// Rounded to the quarter hour: "6h 15m".
    static func about(_ min: Int) -> String {
        let r = Int((Double(min) / 15).rounded()) * 15
        return r > 0 ? dur(r) : "0m"
    }
    /// 630 as "10:30", 960 as "4:00": the day's own clock, no am/pm.
    static func clock(_ min: Int) -> String {
        let h = (min / 60) % 12
        return "\(h == 0 ? 12 : h):" + String(format: "%02d", min % 60)
    }
    /// 1170 as "7:30pm", 540 as "9am".
    static func clockAp(_ min: Int) -> String {
        let h24 = (min / 60) % 24, m = min % 60, h = h24 % 12
        return "\(h == 0 ? 12 : h)" + (m > 0 ? ":" + String(format: "%02d", m) : "") + (h24 < 12 ? "am" : "pm")
    }
    /// "HH:MM" for minutes.
    static func hm(_ min: Int) -> String { String(format: "%02d:%02d", (min / 60) % 24, min % 60) }
    /// Hours to the half hour: "4.5h".
    static func hours(_ min: Int) -> String {
        let h = (Double(min) / 30).rounded() / 2
        return (h == h.rounded() ? String(Int(h)) : String(h)) + "h"
    }
    /// "today", "tomorrow", "Sun", or "Thu 26 Nov" further out.
    static func dayName(_ iso: String, today: String) -> String { DaySays.name(iso, today: today) }
    /// A deadline as a list says it: "due Sun", "due today" (near), "2 days late" (late).
    static func due(_ iso: String, today: String) -> (text: String, late: Bool, near: Bool) {
        let n = Days.between(today, iso)
        return (DaySays.due(iso, today: today), n < 0, n == 0)
    }
}

/// A part's heading: "Key dates  starred, soonest first".
struct SectionHead: View {
    var title: String
    var note: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            if let note { Text(note).font(.nx(.subheadline)).foregroundStyle(Kit.faint) }
        }
    }
}

/// A subject's colour dot.
struct SubjectDot: View {
    var color: Color
    var size: CGFloat = 7
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

// MARK: From Study

/// A subject's practice due, the laptop's one list (nexus exams.rs `practice_of`, served as `practiceDue`): the Finals strip,
/// Practise now, Cram and Today all read it, so its mistakes to redo, questions to review later and cards due agree everywhere.
struct PracticeDue {
    var cards = 0
    /// the rest, as words: "1 question to redo", "2 questions to review later"
    var lines: [String] = []

    /// every subject's, by its id; nil when the backend couldn't be read (From Study then counts the decks itself)
    static func load(folder: URL) async -> [String: PracticeDue]? {
        let got = await Task.detached(priority: .utility) {
            try? SharedBackend.shared.call("practiceDue", [], folder: folder)
        }.value
        guard let v = got else { return nil }
        return parse(v)
    }

    static func parse(_ v: JSONValue) -> [String: PracticeDue] {
        var out: [String: PracticeDue] = [:]
        for s in v["subjects"]?.array ?? [] {
            guard let id = s["ws"]?["id"]?.string else { continue }
            var p = PracticeDue()
            for x in s["items"]?.array ?? [] {
                let n = Int(x["count"]?.number ?? 0)
                if x["kind"]?.string == "cards" {
                    p.cards = n
                } else {
                    p.lines.append("\(n) \(x["label"]?.string ?? "")")
                }
            }
            out[id] = p
        }
        return out
    }
}

struct StudyDue: Identifiable {
    var workstream: Workstream
    var count: Int
    var decks: [String]
    /// the subject's other practice due (its mistakes to redo, questions to review later), from the one list
    var practice: [String] = []
    /// Spanish oral practice (study/spanish/oral) rather than cards: days since the last oral, nil when there is none yet.
    var oral = false
    var lastDays: Int?
    var id: String { workstream.id + (oral ? "/oral" : "") }
}

/// A row of From Study: "12 cards due · Ions, Acids and bases · about 8 min" with Review, which opens the subject's Study.
struct StudyDueCard: View {
    @Environment(NexusStore.self) private var store
    let item: StudyDue
    var open: () -> Void

    var body: some View {
        if item.oral { oral } else { cards }
    }

    /// "Oral practice · Spanish · last one 3 days ago": when the last oral was, and Open for the subject's Oral page (past orals,
    /// Add a recording, the listening test; the practice orals themselves run on the laptop, with its voice models).
    private var oral: some View {
        let color = store.color(workstream: item.workstream.id)
        let last = item.lastDays.map { $0 == 0 ? "last one today" : "last one \($0) day\($0 == 1 ? "" : "s") ago" } ?? "none yet"
        return HStack(spacing: 12) {
            Image(systemName: "mic")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Oral practice").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                Text((item.workstream.name.split(separator: " ").first.map(String.init) ?? item.workstream.name) + " · " + last)
                    .font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Open", action: open).buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("study-oral-open")
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study-oral")
    }

    /// "12 cards due", or the first other practice when no card is due
    private var title: String {
        if item.count > 0 { return "\(item.count) card\(item.count == 1 ? "" : "s") due" }
        return item.practice.first ?? item.workstream.name
    }

    /// the rest of the subject's practice, then its decks and the minutes they take
    private var sub: String {
        var parts: [String] = item.count > 0 ? item.practice : Array(item.practice.dropFirst())
        if item.count > 0 {
            let decks = item.decks.joined(separator: ", ")
            parts.append((decks.isEmpty ? "" : decks + " · ") + "about \((item.count * 2 + 2) / 3) min")
        } else {
            parts.append(item.workstream.name)
        }
        return parts.joined(separator: " · ")
    }

    private var cards: some View {
        let color = store.color(workstream: item.workstream.id)
        return HStack(spacing: 12) {
            Image(systemName: "rectangle.on.rectangle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 38, height: 38)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                Text(sub).font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(item.count > 0 ? "Review" : "Open", action: open).buttonStyle(KitButtonStyle(kind: .tone, small: true))
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study-cards")
    }
}

// MARK: Next up

/// The task on now or next, in its subject's wash: "NEXT UP · 10:30, IN 15 MIN", its title, and Start (a time now and the timer).
struct NextUpCard: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let v: TodayPlan.Day
    /// a half of Today's band (NowBandView): no surface of its own
    var band = false
    @Environment(\.space) private var space

    var body: some View {
        let color = store.color(task)
        let start = TodayPlan.clock(v.time(task))
        let running = TimeTracker.shared.isRunning(task.id)
        Group {
            if band { half(color, start, running) } else { card(color, start, running) }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.open(task) }
        .contextMenu { TaskMenu(task: task, day: v.today) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("next-up")
    }

    private func card(_ color: Color, _ start: Int?, _ running: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { words(color, start); Spacer(minLength: 8); HStack(spacing: 10) { actions(start, running) } }
            VStack(alignment: .leading, spacing: 12) { words(color, start); HStack(spacing: 10) { actions(start, running) } }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func half(_ color: Color, _ start: Int?, _ running: Bool) -> some View {
        let files = store.files(of: task)
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(when(start)).font(.nx(.footnote, .semibold)).foregroundStyle(color)
            Text(task.text).font(.nx(size: 20, .semibold, display: true)).foregroundStyle(Kit.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        return VStack(alignment: .leading, spacing: 4) {
            if !Device.isPhone { words } else { BandHead {
                words
            } full: {
                bandActions(start, running, named: true)
            } short: {
                bandActions(start, running, named: false)
            } }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { facts(color); if !files.isEmpty { TaskFileChips(files: files) } }
                VStack(alignment: .leading, spacing: 5) { facts(color); if !files.isEmpty { TaskFileChips(files: files) } }
            }
            if !Device.isPhone { bandActions(start, running, named: true).padding(.top, 6) }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, space.colPad - 6)
    }

    /// Write on it, and Start, which keeps its name whatever the room: the page's one green button
    private func bandActions(_ start: Int?, _ running: Bool, named: Bool) -> some View {
        HStack(spacing: 8) {
            if let pdf = store.files(of: task).first(where: { $0.kind == "pdf" }) {
                Button { store.writeOn(pdf: pdf.path) } label: { BandLabel(title: "Write on it", icon: "pencil.and.scribble", named: named) }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("write-on-it")
            }
            if store.canEdit(task) {
                if running {
                    Button { TimeTracker.shared.toggle(task, store: store) } label: { BandLabel(title: "Stop", icon: "stop.fill", named: true) }
                        .buttonStyle(.kit)
                } else {
                    Button { begin(start) } label: { BandLabel(title: "Start", icon: "play.fill", named: true) }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("next-start")
                }
            }
        }
    }

    /// A time now (to the five minutes) and the timer on it; one whose time has come keeps its time.
    private func begin(_ start: Int?) { Self.begin(task, v, store) }

    static func begin(_ task: NexusTask, _ v: TodayPlan.Day, _ store: NexusStore) {
        let start = TodayPlan.clock(v.time(task))
        if start == nil || start! > v.now { store.setTime(task, on: v.today, TimeWords.hm(v.now / 5 * 5)) }
        TimeTracker.shared.start(task, store: store)
    }

    /// its subject, how long it takes and when it is due
    private func facts(_ color: Color) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) { SubjectDot(color: color); Text(store.workstreamName(task)) }
            let m = TodayPlan.minutes(task)
            if m > 0 { Text(TimeWords.dur(m)) }
            if let d = task.due {
                let w = TimeWords.due(d, today: v.today)
                Text(w.text).foregroundStyle(w.late ? Theme.late : Kit.muted)
            }
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    private func words(_ color: Color, _ start: Int?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(when(start)).font(.nx(.footnote, .semibold)).foregroundStyle(color)
            Text(task.text).font(.nx(size: 22, .semibold, display: true)).foregroundStyle(Kit.ink).lineLimit(2)
            facts(color)
            let files = store.files(of: task)
            if !files.isEmpty { TaskFileChips(files: files).padding(.top, 3) }
        }
    }

    @ViewBuilder
    private func actions(_ start: Int?, _ running: Bool) -> some View {
        // a sheet it points at: write on it (its board beside the PDF)
        if let pdf = store.files(of: task).first(where: { $0.kind == "pdf" }) {
            Button { store.writeOn(pdf: pdf.path) } label: { Label("Write on it", systemImage: "pencil.and.scribble") }
                .buttonStyle(.kit)
                .accessibilityIdentifier("write-on-it")
        }
        if store.canEdit(task) {
            if running {
                Button { TimeTracker.shared.toggle(task, store: store) } label: { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(.kit)
            } else if start == nil || start! > v.now {
                Button { begin(start) } label: { Label("Start", systemImage: "play.fill") }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("next-start")
            }
        }
    }

    private func when(_ start: Int?) -> String {
        guard let s = start else { return "Next up" }
        let d = s - v.now
        if d <= 0 { return "Now · since \(TimeWords.clockAp(s))" }
        return "Next up · \(TimeWords.clockAp(s)), in " + (d < 60 ? "\(d) min" : TimeWords.dur(d))
    }
}

// MARK: a row of your list

/// One task of Today's list: tick, title and its deadline, then its subject, estimate and time (or Claude's suggested time).
struct TodayRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let v: TodayPlan.Day
    let suggestion: TodayPlan.Suggestion?
    var repeating = false
    /// the calm row (Today): its time before it, or first under it where the list is narrow
    var calm: TaskRow.Calm? = nil
    /// the one that is next on the iPhone, which has no Next up card: Start at its right
    var starts = false

    var body: some View {
        if let calm { quiet(calm) } else { line }
    }

    /// a time Claude suggests has Accept with it: before the facts in a wide list, else at the right
    private func quiet(_ c: TaskRow.Calm) -> some View {
        let take: (() -> Void)? = suggestion.map { s in { withAnimation(Kit.spring) { store.take(s, v) } } }
        let accept = store.canEdit(task) ? take.map { AnyView(AcceptTime(take: $0)) } : nil
        let end = starts && store.canEdit(task) ? AnyView(NextStart(task: task, v: v, suggested: suggestion.map { TimeWords.clockAp($0.span.start) }, take: take)) : accept
        return TaskRow(task: task, calm: c, when: when(take), day: v.today, showCrumb: false, showTime: false, acts: c.wide ? accept : nil, after: c.wide ? nil : end)
            .opacity(task.isDone(on: store.today) ? 0.55 : 1)
            .background(Kit.page)
    }

    private func when(_ take: (() -> Void)?) -> TaskRow.When? {
        if let t = TodayPlan.clock(v.time(task)) { return .init(text: TimeWords.clockAp(t)) }
        return suggestion.map { .init(text: TimeWords.clockAp($0.span.start), take: take) }
    }

    /// the one task row (TaskRow), with Today's time (or Claude's suggested one) at the right; its facts are its chips (Second screen)
    private var line: some View {
        TaskRow(task: task, day: v.today, showCrumb: false, showTime: false,
                note: task.isDone(on: store.today) ? .init(text: "done") : nil,
                after: AnyView(time.lineLimit(1).minimumScaleFactor(0.8).frame(minWidth: Device.isPhone ? 44 : 78, alignment: .trailing)))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(minHeight: 52)
            .opacity(task.isDone(on: store.today) ? 0.5 : 1)
            .background(Kit.page)
    }
}

/// Start on the row that is next (Stop while its timer runs). Held, it offers the time Claude suggests and the sheet to write on.
private struct NextStart: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let v: TodayPlan.Day
    let suggested: String?
    let take: (() -> Void)?

    var body: some View {
        let running = TimeTracker.shared.isRunning(task.id)
        let pdf = store.files(of: task).first { $0.kind == "pdf" }
        Group {
            if running {
                Button { TimeTracker.shared.toggle(task, store: store) } label: { face("Stop", "stop.fill") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("next-stop")
            } else {
                Button { NextUpCard.begin(task, v, store) } label: { face("Start", "play.fill") }
                    .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                    .accessibilityIdentifier("next-start")
            }
        }
        .contextMenu {
            if let take, let suggested { Button { take() } label: { Label("Accept \(suggested)", systemImage: "sparkles") } }
            if let pdf { Button { store.writeOn(pdf: pdf.path) } label: { Label("Write on it", systemImage: "pencil.and.scribble") } }
        }
        .frame(minHeight: 44)
    }

    private func face(_ words: String, _ icon: String) -> some View {
        Label(words, systemImage: icon).lineLimit(1).fixedSize().frame(minHeight: 28)
    }
}

private struct AcceptTime: View {
    @Environment(\.space) private var space
    let take: () -> Void

    var body: some View {
        Button(action: take) {
            Text("Accept").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.claude)
                .padding(.horizontal, 6).frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("row-accept")
    }
}

private extension TodayRow {
    var time: some View {
        Group {
            if let t = TodayPlan.clock(v.time(task)) {
                Text(TimeWords.clockAp(t)).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            } else if let s = suggestion {
                Label(TimeWords.clockAp(s.span.start), systemImage: "sparkles").labelStyle(.titleAndIcon)
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.claude)
            } else {
                Text("–").font(.nx(.subheadline)).foregroundStyle(.clear)
            }
        }
    }
}

// MARK: Slipped

/// What slipped from earlier days: tick it, or Today plans it again; Claude says when they would fit later today.
struct SlippedCard: View {
    @Environment(NexusStore.self) private var store
    let v: TodayPlan.Day
    /// calm rows on the page (Today), three until Show all, rather than on a surface
    var calm: TaskRow.Calm? = nil
    /// under this a row has room for Today only, and Tomorrow is in a menu beside it
    var width: CGFloat = 0
    /// the iPhone's Today: it folds, and isn't there with nothing slipped
    var folds = false
    @Environment(CalendarStore.self) private var cal
    @Environment(\.space) private var space
    @State private var all = false

    var body: some View {
        let rows = v.slipped.filter { $0.task.hasId }
        let few = calm == nil ? 4 : 3
        let shown = all ? rows : Array(rows.prefix(few))
        let side: CGFloat = calm == nil ? 0 : space.colPad
        let need = shown.reduce(0) { n, r in let m = TodayPlan.minutes(r.task); return n + (m > 0 ? m : 20) }
        let gap = v.gaps.map { TodayPlan.Span(max($0.start, v.now), $0.end) }.filter { need > 0 && $0.end - $0.start >= need }.max { $0.start < $1.start }
        if folds {
            // (open by itself when a deadline has passed)
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    PhoneFold("Slipped", page: "today", id: "slipped", count: "\(rows.count)", startsOpen: rows.contains(where: \.late)) {
                        spreadMenu(rows)
                    } content: {
                        list(rows, shown, gap)
                        if rows.count > few {
                            Button(all ? "Show fewer" : "Show all \(rows.count)") { withAnimation(Kit.snap) { all.toggle() } }
                                .font(.nx(.subheadline)).foregroundStyle(Kit.muted).buttonStyle(.plain)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .accessibilityIdentifier("slipped-all")
                        }
                    }
                }
                .padding(.horizontal, space.colPad)
            }
        } else {
            whole(rows, shown, few, side, gap)
        }
    }

    private func whole(_ rows: [TodayPlan.Slip], _ shown: [TodayPlan.Slip], _ few: Int, _ side: CGFloat, _ gap: TodayPlan.Span?) -> some View {
        VStack(alignment: .leading, spacing: calm == nil ? 10 : 2) {
            HStack(spacing: 6) {
                SectionHead(title: "Slipped", note: rows.isEmpty ? "nothing" : "\(rows.count) from earlier days").lineLimit(1)
                Spacer(minLength: 0)
                if calm != nil && !rows.isEmpty { acts(rows, few) }
            }
            .padding(.leading, side).padding(.trailing, max(0, side - 10))
            VStack(spacing: 0) {
                if rows.isEmpty {
                    Text("Nothing slipped. Everything from earlier days is done or planned again.")
                        .font(.nx(.callout)).foregroundStyle(Kit.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).padding(.horizontal, calm == nil ? 6 : side)
                }
                ForEach(Array(shown.enumerated()), id: \.element.task.id) { i, r in
                    if i > 0 { if let calm { CalmHairline(timed: calm.timed && calm.wide) } else { Divider().overlay(Kit.ink.opacity(0.06)) } }
                    if let calm { quiet(r, calm) } else { row(r) }
                }
                if calm == nil && rows.count > 4 {
                    Button(all ? "Show fewer" : "\(rows.count - 4) more") { withAnimation(Kit.spring) { all.toggle() } }
                        .font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).padding(.horizontal, 6)
                }
                claudeFits(shown, gap, side)
            }
            .padding(.horizontal, calm == nil ? 10 : 0).padding(.vertical, calm == nil ? 6 : 0)
            .kitSurface(calm == nil ? Kit.rests : .clear, radius: 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("slipped")
        }
    }

    @ViewBuilder
    private func claudeFits(_ shown: [TodayPlan.Slip], _ gap: TodayPlan.Span?, _ side: CGFloat) -> some View {
        if let gap, !shown.isEmpty {
            let at = (gap.start + 14) / 15 * 15
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.claude)
                (Text("Claude: ").fontWeight(.semibold) + Text("\(shown.count == 1 ? "it fits" : shown.count == 2 ? "both fit" : "they fit") in your \(TimeWords.clockAp(at)) gap."))
                    .font(.nx(.footnote)).foregroundStyle(Kit.ink)
                Spacer(minLength: 6)
                Button("Put \(shown.count == 1 ? "it" : "them") there") { putThere(shown, at: at) }
                    .buttonStyle(KitButtonStyle(kind: .claude, small: true))
                    .accessibilityIdentifier("slipped-put")
            }
            .padding(10)
            .background(Theme.claude.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.vertical, 8).padding(.horizontal, side)
        }
    }

    /// The iPhone's: the rows under the fold's heading, which has the column's sides already
    private func list(_ rows: [TodayPlan.Slip], _ shown: [TodayPlan.Slip], _ gap: TodayPlan.Span?) -> some View {
        var c = calm ?? TaskRow.Calm()
        c.inset = 0
        return VStack(spacing: 0) {
            ForEach(shown, id: \.task.id) { quiet($0, c) }
            claudeFits(shown, gap, 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slipped")
    }

    @ViewBuilder
    private func spreadMenu(_ rows: [TodayPlan.Slip]) -> some View {
        if rows.filter({ store.canEdit($0.task) }).count > 1 {
            Menu {
                Button { withAnimation(Kit.spring) { store.spreadSlipped(rows, calendar: cal) } } label: { Label("Spread them out", systemImage: "rectangle.split.2x1") }
                    .accessibilityIdentifier("slipped-spread")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for Slipped")
            .accessibilityIdentifier("slipped-more")
        }
    }

    /// Show all, and Spread them out; in a narrow list they are in one menu
    @ViewBuilder
    private func acts(_ rows: [TodayPlan.Slip], _ few: Int) -> some View {
        let more = rows.count > few, spread = rows.filter { store.canEdit($0.task) }.count > 1
        let showAll = Button(all ? "Show fewer" : "Show all \(rows.count)") { withAnimation(Kit.snap) { all.toggle() } }
            .accessibilityIdentifier("slipped-all")
        let spreadOut = Button { withAnimation(Kit.spring) { store.spreadSlipped(rows, calendar: cal) } } label: { Label("Spread them out", systemImage: "rectangle.split.2x1") }
            .accessibilityHint("Plans each on its roomiest day before its deadline")
            .accessibilityIdentifier("slipped-spread")
        if width >= 520 {
            HStack(spacing: 4) {
                if more { showAll }
                if spread { spreadOut }
            }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
        } else {
            if more { showAll.buttonStyle(KitButtonStyle(kind: .plain, small: true)) }
            if spread {
                Menu { spreadOut } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.ink)
                        .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
                }
                .accessibilityLabel("More for Slipped")
                .accessibilityIdentifier("slipped-more")
            }
        }
    }

    private func was(_ r: TodayPlan.Slip) -> TaskRow.Note {
        let day: String = Days.past(r.was, today: v.today)
        return .init(text: r.late ? "was due \(day)" : "was \(day)", tone: calm == nil ? Theme.late : Theme.soon)
    }

    private func move(_ r: TodayPlan.Slip, to day: String) {
        withAnimation(Kit.spring) { store.move(r.task, from: r.late ? nil : r.was, to: day) }
    }

    /// Today and Tomorrow, side by side or the second in a menu beside the first
    private func again(_ r: TodayPlan.Slip, both: Bool) -> some View {
        HStack(spacing: both ? 6 : 0) {
            Button("Today") { move(r, to: v.today) }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .frame(minHeight: space.tap)
                .accessibilityIdentifier("to-today")
            if both {
                Button("Tomorrow") { move(r, to: Days.add(v.today, 1)) }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("to-tomorrow")
            } else {
                Menu { Button("Tomorrow") { move(r, to: Days.add(v.today, 1)) }.accessibilityIdentifier("to-tomorrow") } label: {
                    Image(systemName: "chevron.down").font(.nx(.caption)).foregroundStyle(Kit.muted)
                        .frame(width: 34, height: space.tap).contentShape(Rectangle())
                }
                .accessibilityLabel("Another day")
                .accessibilityIdentifier("slip-more")
            }
        }
    }

    private func quiet(_ r: TodayPlan.Slip, _ c: TaskRow.Calm) -> some View {
        let buttons = store.canEdit(r.task) ? AnyView(again(r, both: width >= 520)) : nil
        var c = c
        c.picked = c.picked && store.openTaskId == r.task.id
        return TaskRow(task: r.task, calm: c, showCrumb: false, note: was(r), acts: c.wide ? buttons : nil, after: c.wide ? nil : buttons)
    }

    private func row(_ r: TodayPlan.Slip) -> some View {
        // the one task row, with when it slipped as its own chip and Today / Tomorrow beside it
        TaskRow(task: r.task, showCrumb: false, note: was(r), acts: store.canEdit(r.task) ? AnyView(again(r, both: true)) : nil)
            .padding(.vertical, 6).padding(.horizontal, 6)
    }

    private func putThere(_ rows: [TodayPlan.Slip], at start: Int) {
        var at = start
        withAnimation(Kit.spring) {
            for r in rows where store.canEdit(r.task) {
                store.planToday(r.task, at: TimeWords.hm(at), from: r.late ? nil : r.was)
                let m = TodayPlan.minutes(r.task)
                at += m > 0 ? m : 20
            }
        }
    }
}

// MARK: Tomorrow

/// A look at tomorrow: how full it is, in words and a ring, its hours in a strip, its tasks, and one to start tonight.
struct TomorrowCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    let v: TodayPlan.Day
    /// the iPhone's Today: it folds, and Close the day stands under it
    var folds = false
    @State private var stripWidth: CGFloat = 0
    @State private var closing = false

    var body: some View {
        let t = v.tomorrow
        let events = TodayEvents.spans(cal, t.date, past: Days.dayStartHour * 60)
        let ratio = t.free > 0 ? Double(t.planned) / Double(t.free) : t.planned > 0 ? 1 : 0
        let mood = t.planned == 0 && events.isEmpty ? "A clear day." : ratio < 0.5 ? "A lighter day." : ratio < 0.9 ? "A steady day." : "A full day."
        let said = events.prefix(2).map { "\($0.event.title) at \(TimeWords.clockAp($0.start))" }
        let line = (said.isEmpty ? "No events" : said.joined(separator: " and ")) + (t.planned > 0 ? ", with \(TimeWords.about(t.planned)) planned." : ", nothing planned yet.")
        let untimed = t.list.filter { $0.time(on: t.date) == nil && $0.hasId }
        let pick = untimed.first
        // the evening shutdown (ShutdownSheet): done, still open, tomorrow, what's on your mind
        let close = Button { closing = true } label: { Label("Close the day", systemImage: "moon") }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .accessibilityIdentifier("shutdown-open")
        let evening = EveningShutdownSheet.due(today: v.today)
        let card = VStack(alignment: .leading, spacing: 10) {
            if !folds {
                HStack(alignment: .firstTextBaseline) {
                    SectionHead(title: "Tomorrow", note: TodayView.weekday(t.date, short: true))
                    Spacer(minLength: 8)
                    close
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 0) {
                        Text(TodayView.weekday(t.date, short: true).uppercased()).font(.nx(size: 11.5, .semibold)).tracking(0.7).foregroundStyle(Theme.claude)
                        Text(String(Int(t.date.suffix(2)) ?? 0)).font(.nx(size: 28, .bold, display: true)).foregroundStyle(Kit.ink)
                    }
                    .frame(width: 64).padding(.top, 6).padding(.bottom, 8)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                    VStack(alignment: .leading, spacing: 4) {
                        (Text(mood).fontWeight(.semibold) + Text(" " + line)).font(.nx(size: 15)).foregroundStyle(Kit.ink)
                        if let l = t.longest {
                            Text("Your longest free stretch is \(TimeWords.clockAp(l.start)) to \(TimeWords.clockAp(l.end))." + (pick.map { " A good time for \($0.text)." } ?? ""))
                                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ring(t, ratio)
                }
                strip(t, events)
                chips(t, pick)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
            .background {
                Kit.rests
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tomorrow")
            // from 9 pm until the day is closed on this device: the evening's line
            if evening {
                Button { closing = true } label: {
                    Label("It's evening. Close the day: what got done, what moves to tomorrow.", systemImage: "moon.stars")
                        .font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Theme.claude.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("shutdown-strip")
            }
            if folds {
                close.frame(minHeight: 44)
            }
        }
        Group {
            if folds {
                VStack(alignment: .leading, spacing: 0) {
                    PhoneFold("Tomorrow", page: "today", id: "tomorrow", count: PhoneToday.tomorrow(TodayView.weekday(t.date, short: true), things: t.list.count + events.count),
                              startsOpen: evening) { card }
                }
            } else {
                card
            }
        }
        .sheet(isPresented: $closing) { EveningShutdownSheet() }
    }

    private func ring(_ t: TodayPlan.Tomorrow, _ ratio: Double) -> some View {
        ZStack {
            Circle().stroke(Kit.selected, lineWidth: 6)
            Circle().trim(from: 0, to: min(1, ratio)).stroke(ratio >= 0.9 ? Theme.soon : Theme.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(TimeWords.hours(t.planned)).font(.nx(size: 15, .semibold, display: true)).foregroundStyle(Kit.ink)
                Text("of \(TimeWords.hours(t.free))").font(.nx(size: 10)).foregroundStyle(Kit.faint)
            }
        }
        .frame(width: 58, height: 58).padding(3)
        .animation(.easeOut(duration: 0.6), value: ratio)
    }

    private struct Mini: Identifiable { var id: String; var a: Int; var b: Int; var event: Bool; var color: Color; var label: String; var level = 0; var labelX: CGFloat = 0 }

    private func strip(_ t: TodayPlan.Tomorrow, _ events: [(start: Int, end: Int, event: CalEvent)]) -> some View {
        // 8 am to the end of the app's day (4 am), as the day's hours
        let span = Double(DayCard.h1 * 60 - TodayPlan.dayFrom)
        let x = { (m: Int) -> CGFloat in CGFloat(max(0, min(1, Double(m - TodayPlan.dayFrom) / span))) }
        var blocks: [Mini] = events.enumerated().map { Mini(id: "e\($0.offset)", a: $0.element.start, b: $0.element.end, event: true, color: Kit.selected, label: String($0.element.event.title.split(separator: " ").first ?? "")) }
        for r in t.list {
            if let s = TodayPlan.clock(r.time(on: t.date)) {
                let m = TodayPlan.minutes(r)
                blocks.append(Mini(id: r.id, a: s, b: s + (m > 0 ? m : TodayPlan.defaultBlock), event: false, color: store.color(r), label: r.text.split(separator: " ").prefix(2).joined(separator: " ")))
            }
        }
        blocks.sort { $0.a < $1.a }
        // Each label on the first of two rows where it clears the one before by 8 points, measured in the strip's real width; one that fits neither is left out (its block stays).
        let w = max(stripWidth - 4, 200), font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont.nx(11.5, .medium))
        var ends: [CGFloat] = [-.infinity, -.infinity]
        for i in blocks.indices {
            let lw = ceil((blocks[i].label as NSString).size(withAttributes: [.font: font]).width)
            let from = min(2 + x(blocks[i].a) * w, w + 4 - lw)
            guard let row = ends.firstIndex(where: { from >= $0 + 8 }) else { blocks[i].level = -1; continue }
            blocks[i].level = row
            blocks[i].labelX = from
            ends[row] = from + lw
        }
        let two = blocks.contains { $0.level == 1 }
        return VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width - 4
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Kit.page)
                        .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                    ForEach(blocks) { b in
                        let bx = 2 + x(b.a) * w, bw = max((x(b.b) - x(b.a)) * w, 0.02 * w) - 3
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(b.event ? Kit.selected : b.color.opacity(0.55))
                            .frame(width: bw, height: 22).offset(x: bx, y: 6)
                        if b.level >= 0 {
                            Text(b.label).font(.nx(size: 11.5, .medium)).foregroundStyle(b.event ? Kit.muted : Kit.ink).fixedSize()
                                .offset(x: b.labelX, y: b.level == 0 ? -22 : -38)
                                .accessibilityIdentifier("tomorrow-label")
                        }
                    }
                }
            }
            .frame(height: 34)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
            .padding(.top, two ? 52 : 34)
            HStack {
                ForEach(Array(stride(from: 8, through: DayCard.h1, by: 4)), id: \.self) { h in
                    Text(h == 8 ? "8am" : "\(h % 12 == 0 ? 12 : h % 12)")
                    if h + 4 <= DayCard.h1 { Spacer(minLength: 0) }
                }
            }
            .font(.nx(size: 10.5)).foregroundStyle(Kit.faint).padding(.horizontal, 2)
        }
    }

    private func chips(_ t: TodayPlan.Tomorrow, _ pick: NexusTask?) -> some View {
        FlowRow(spacing: 8) {
            ForEach(t.list.prefix(4), id: \.id) { r in
                let tm = TodayPlan.clock(r.time(on: t.date))
                HStack(spacing: 7) {
                    // the ring in its subject's colour is the dot, and ticks it (for tomorrow, so a repeat comes back)
                    TickRing(task: r, day: t.date, size: 15)
                    Text(r.text).lineLimit(1)
                    Text(tm.map(TimeWords.clockAp) ?? TimeWords.dur(TodayPlan.minutes(r))).font(.nx(size: 12)).foregroundStyle(Kit.faint)
                }
                .font(.nx(size: 13)).foregroundStyle(Kit.ink)
                .padding(.horizontal, 11).frame(height: 30)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                .onTapGesture { store.open(r) }
                .draggable(r.id)
            }
            if t.list.count > 4 {
                Text("+\(t.list.count - 4)").font(.nx(size: 13)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, 11).frame(height: 30)
                    .background(Kit.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if let p = pick, store.canEdit(p) {
                Button { withAnimation(Kit.spring) { store.move(p, from: t.date, to: v.today) } } label: {
                    Label("Start one tonight?", systemImage: "sparkles").font(.nx(size: 13, .medium))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.claude)
                .padding(.horizontal, 11).frame(height: 30)
                .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier("start-tonight")
            }
        }
        .padding(.top, 12)
    }
}
