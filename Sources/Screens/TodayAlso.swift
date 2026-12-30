import SwiftUI
import NexusCore

/// Also today (Dec 28 2026, the laptop's TodayAlso.tsx; what stands here and its words: NexusCore TodayAlso): what the other places want
/// from him today, one line of small buttons under Slipped, only those that have something. A press opens that one's own list right
/// there under them, one at a time; a second press folds it.
struct TodayAlsoPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let v: TodayPlan.Day
    let study: [StudyDue]
    let stretches: StretchBoard
    var go: (Screen) -> Void
    /// the iPhone's Today: Study due and the rest, each folding
    var folds = false
    @State private var open: TodayAlso.Key?

    var body: some View {
        let things = TodayAlso.things(facts)
        if folds {
            studyFold
            alsoFold(things.filter { $0.key != .cards && $0.key != .study })
        } else if !things.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHead(title: "Also today")
                FlowRow(spacing: 8) { ForEach(things) { button($0) } }
                if let open, things.contains(where: { $0.key == open }) {
                    list(open)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("also-open")
                }
            }
            .padding(.horizontal, space.colPad)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("also-today")
        }
    }

    @ViewBuilder
    private var studyFold: some View {
        if !study.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold("Study due", page: "today", id: "study", count: PhoneToday.study(cards: cards.reduce(0) { $0 + $1.count }, practice: practice.count), startsOpen: false) {
                    studyList(study)
                }
            }
            .padding(.horizontal, space.colPad)
        }
    }

    @ViewBuilder
    private func alsoFold(_ things: [TodayAlso.Thing]) -> some View {
        if !things.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold("Also today", page: "today", id: "also", count: things.count == 1 ? things[0].say : "\(things.count) things", startsOpen: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        FlowRow(spacing: 8) { ForEach(things) { button($0) } }
                        if let open, things.contains(where: { $0.key == open }) {
                            list(open)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("also-open")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("also-today")
                }
            }
            .padding(.horizontal, space.colPad)
        }
    }

    private var next: [AlsoUpNextLibrary.Row] { AlsoUpNextLibrary.shared.rows }
    private var habits: [HabitBoard.Habit] { TodayHabitsLibrary.shared.board.map { HabitBoard.dueToday($0) } ?? [] }
    private var working: [Stretch] { Stretches.onToday(stretches.base, today: store.today) }
    private var cards: [StudyDue] {
        study.filter { $0.count > 0 }.map { var s = $0; s.practice = []; return s }
    }
    private var practice: [StudyDue] {
        study.filter { $0.oral || !$0.practice.isEmpty }.map { var s = $0; s.count = 0; return s }
    }

    private var facts: TodayAlso.Facts {
        var f = TodayAlso.Facts()
        f.lessons = next.filter { $0.kind == "learn" }.map(\.title)
        f.checks = next.filter { $0.kind == "learnChecks" }.count
        f.cards = cards.reduce(0) { $0 + $1.count }
        f.practice = practice.count
        f.oralOnly = practice.first?.oral == true
        f.replies = next.filter { $0.kind == "flag" }.map { .init(from: $0.from, call: $0.flag == "call") }
        f.mail = next.filter { $0.kind == "mail" }.count
        f.tabs = next.filter { $0.kind == "tab" }.count
        f.habits = habits.count
        f.habitsKept = habits.filter(\.kept).count
        f.wins = QuickWinsLibrary.shared.rows(store).count
        f.others = v.dueFromOthers.count
        f.sometime = v.sometime.count
        f.weeks = v.sometime.filter { $0.sometime.flatMap(Sometime.read)?.week == true }.count
        f.working = working.map(\.title)
        f.since = !WhatChangedModel.shared.sinceYesterday.isEmpty
        return f
    }

    private func icon(_ k: TodayAlso.Key) -> String {
        switch k {
        case .learn: "graduationcap"
        case .cards: "rectangle.on.rectangle"
        case .study: "arrow.counterclockwise"
        case .replies: "bubble.left"
        case .mail: "envelope"
        case .tabs: "globe"
        case .habits: "leaf"
        case .wins: "clock"
        case .others: "person.2"
        case .sometime: "calendar"
        case .working: "flag"
        case .since: "sparkle"
        }
    }

    private func button(_ t: TodayAlso.Thing) -> some View {
        let on = open == t.key
        return Button { withAnimation(Kit.snap) { open = on ? nil : t.key } } label: {
            HStack(spacing: 7) {
                Image(systemName: icon(t.key)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text(t.say).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(minHeight: 36)
            .background(on ? Kit.selected : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Folds its list" : "Opens its list here")
        .accessibilityIdentifier("also-\(t.key.rawValue)")
    }

    // MARK: their lists

    @ViewBuilder
    private func list(_ k: TodayAlso.Key) -> some View {
        switch k {
        case .learn: AlsoUpNextCard(open: true, kinds: ["learn", "learnChecks"])
        case .replies: AlsoUpNextCard(open: true, kinds: ["flag"])
        case .mail: AlsoUpNextCard(open: true, kinds: ["mail"])
        case .tabs: AlsoUpNextCard(open: true, kinds: ["tab"])
        case .cards: studyList(cards)
        case .study: studyList(practice)
        case .habits: TodayHabitsStrip(go: go)
        case .wins: QuickWinRows()
        case .others: others
        case .sometime: sometime
        case .working: StretchLines(board: stretches, rows: working, today: store.today, bare: true)
        case .since: SinceYesterdayRows(bare: true, go: go)
        }
    }

    private func studyList(_ rows: [StudyDue]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { s in
                if s.id != rows.first?.id { Rectangle().fill(Kit.line).frame(height: 1) }
                StudyDueCard(item: s) { go(s.oral ? .oralPage(s.workstream.id) : .studyPage(s.workstream.id)) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("from-study")
    }

    /// Promises due today that someone else owes him (NexusCore Planning.dueFromOthers): theirs, each opening its task.
    private var others: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(v.dueFromOthers) { t in
                Button { store.open(t) } label: {
                    Text(TodayPlan.otherWords(t)).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today-due-other")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-due-others")
    }

    /// Planned for this week or this month, no day yet (TodayPlan.Day.sometime), each with Today and Tomorrow; last week's or month's
    /// say so in amber.
    private var sometime: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(v.sometime) { t in
                if t.id != v.sometime.first?.id { Rectangle().fill(Kit.line).frame(height: 1) }
                AlsoTaskRow(task: t, sub: span(t)) {
                    Button("Today") { store.plan(t, on: v.today) }.buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("sometime-today")
                    if !t.plannedDays.contains(Days.add(v.today, 1)) {
                        Button("Tomorrow") { store.plan(t, on: Days.add(v.today, 1)) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    }
                }
                .accessibilityIdentifier("sometime-row")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sometime")
    }

    /// "Physics · this week", the span in amber once it has passed
    private func span(_ t: NexusTask) -> Text {
        let st = t.sometime.flatMap { Sometime.info($0, today: v.today) }
        return Text(store.workstreamName(t) + " · ") + Text((st?.label ?? "").lowercased()).foregroundColor(st?.state == "passed" ? Theme.soon : Kit.muted)
    }
}

/// A task in one of Also today's lists: its words, which open it, a line under them, and its buttons.
private struct AlsoTaskRow<Acts: View>: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask
    let sub: Text
    @ViewBuilder let acts: Acts

    var body: some View {
        HStack(spacing: 8) {
            Button { store.open(task) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    sub.font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            acts
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
    }
}

// MARK: quick wins

/// Short tasks for today's longest gap (the laptop's Quick wins, the backend's `quickWins`): fifteen minutes or less, on no day yet.
@MainActor @Observable final class QuickWinsLibrary {
    static let shared = QuickWinsLibrary()
    private(set) var gap = 0
    private var ids: [String] = []

    /// (one done or planned since it was read is gone from here at once)
    func rows(_ store: NexusStore) -> [NexusTask] {
        gap < 10 ? [] : ids.compactMap { store.task($0) }.filter { !$0.done && !$0.plannedDays.contains(store.today) }
    }

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { ids = []; return }
        let folder = store.folder
        guard let v = await Task.detached(priority: .utility, operation: { try? SharedBackend.shared.call("quickWins", [], folder: folder) }).value else { return }
        gap = Int(v["gap"]?.number ?? 0)
        ids = (v["items"]?.array ?? []).compactMap { $0["id"]?.string }
    }
}

private struct QuickWinRows: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        let rows = QuickWinsLibrary.shared.rows(store)
        VStack(alignment: .leading, spacing: 0) {
            Text("For your \(TimeWords.dur(QuickWinsLibrary.shared.gap)) gap").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            ForEach(rows) { t in
                if t.id != rows.first?.id { Rectangle().fill(Kit.line).frame(height: 1) }
                AlsoTaskRow(task: t, sub: Text(store.workstreamName(t) + " · " + TimeWords.dur(TodayPlan.minutes(t)))) {
                    if store.canEdit(t) {
                        Button("Today") { store.plan(t, on: store.today) }.buttonStyle(KitButtonStyle(kind: .tone, small: true))
                            .accessibilityIdentifier("quick-win-today")
                    }
                }
                .accessibilityIdentifier("quick-win")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quick-wins")
    }
}
