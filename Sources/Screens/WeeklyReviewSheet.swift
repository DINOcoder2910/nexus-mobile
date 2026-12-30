import NexusCore
import SwiftUI

/// The weekly review (the laptop's WeeklyReview.tsx, backend review.rs `weekReview`; redrawn Dec 28 2026): close the week and set up the
/// next. One bar (The week or Report card, the arrows to weeks gone by, the film, Plan next week), the week as Home's skies right across
/// (WeekSkies.swift), and under them three columns: what slipped, who he waits on and the people to see; the hours, what was done, what
/// moved on Roadmap and his evening check-ins; next week (WeekReviewNext.swift), the goals and his own note. Two columns on a narrower
/// iPad, one on the iPhone. The parts are in WeekReviewParts.swift, the Report card in
/// WeekReviewCard.swift, the note in WeekReviewNote.swift, the rules in NexusCore WeekLook.
/// A week gone by has only what was: done, hours, goals and note. It opens from the Planner's tools and the evening shutdown.
struct WeeklyReviewSheet: View {
    /// closes the sheet this one stands on, when a row opens a place behind both
    var leaving: () -> Void = {}
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.space) private var space
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @State private var v: JSONValue?
    @State private var card: JSONValue?
    @State private var studied: [String: Int] = [:]
    @State private var width: CGFloat = 0
    @State private var opened: TaskOver?
    @State private var problem: String?
    @State private var tab = Tab.week
    /// the week asked for and the one on the page, as their Mondays (nil: this week)
    @State private var asked: String?
    @State private var shown: String?
    /// one plain line under the bar: why the arrow went nowhere
    @State private var notice: String?
    @State private var note = ReviewNoteKeeper()

    enum Tab: Hashable { case week, card }
    private struct Reading: Hashable { let at: Date; let week: String? }

    var body: some View {
        VStack(spacing: 0) {
            ReviewBar(name: weekName, past: shown != nil, tab: $tab, step: step, film: film, plan: { go("nexus://planner") }, done: done)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let notice {
                        Text(notice).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                            .padding(.horizontal, space.colPad).padding(.vertical, 10)
                            .accessibilityIdentifier("review-week-notice")
                    }
                    if let v { content(v) } else {
                        Group {
                            if let problem { ProblemNote(what: problem) } else { LoadingNote(what: "Looking back over your week") }
                        }
                        .padding(space.colPad)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.bottom, Device.isPhone ? 32 : space.partGap)
            }
        }
        .background(Kit.page)
        .modifier(SheetUndoBar(covered: opened != nil))
        .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
        // read again after every change to the folder: a move here, a tick, a task opened over the page
        .task(id: Reading(at: store.snapshot.loadedAt, week: asked)) { await load() }
        // a swipe down closes the sheet with no button pressed, and the app may be left with words just typed
        .onDisappear { note.save(store) }
        .onChange(of: phase) { _, now in if now != .active { note.save(store) } }
        .skySheet()
    }

    private var weekName: String {
        let from: String = v?["from"]?.string ?? WeekLook.monday(store.today)
        return WeekLook.words(from: from, to: Days.add(from, 6))
    }

    private func open(_ id: String) { if store.task(id) != nil { opened = TaskOver(id: id) } }

    private func done() { if note.save(store) { dismiss() } }

    private func film() {
        note.save(store)
        WeekFilmPage.open(store)
    }

    /// A place behind the sheet: both sheets close first, then it opens.
    private func go(_ link: String) {
        guard let url = URL(string: link), note.save(store) else { return }
        dismiss()
        leaving()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            WindowRouter.shared.link = url
        }
    }

    /// The arrows: what is typed is saved to its own week first. (a second press counts from the week asked for, not the one still shown)
    private func step(_ weeks: Int) {
        guard note.save(store) else { return }
        notice = nil
        tab = .week
        asked = WeekLook.step(asked, by: weeks, today: store.today)
    }

    // MARK: the page

    @ViewBuilder
    private func content(_ v: JSONValue) -> some View {
        let past: Bool = shown != nil
        let days: [DoneStars.Day] = Self.days(v, today: store.today)
        let best: String? = DoneStars.most(days)
        if tab == .card && !past {
            ReviewCardPage(v: v, card: card, best: best, busiest: busiest(v), wide: width >= 900)
                .padding(.horizontal, space.colPad).padding(.top, space.partGap)
        } else {
            WeekSkies(days: days, best: best, studied: studied, now: HomeClock.minute(Date()), width: width, open: open)
                .id(v["from"]?.string)
                .padding(.top, width < 560 ? 12 : 0)
            if past { pastColumns(v) } else { columns(v) }
        }
    }

    private func nextWeek(_ v: JSONValue) -> (week: WeekPlan.Week, events: [Int]) {
        let next: String = v["next"]?["from"]?.string ?? Days.add(store.today, 1)
        let events = PlanTools.spans(cal, from: next, through: Days.add(next, 6))
        let week = WeekPlan.week(store.planning, start: next, now: PlanTools.nowMinutes, days: 7, events: events)
        return (week, week.days.map { events($0.date).count })
    }

    private func busiest(_ v: JSONValue) -> WeekPlan.Day? { nextWeek(v).week.days.max { $0.load < $1.load } }

    /// how many columns have room; the largest text sizes read in one
    private var across: Int { type.isAccessibilitySize || width < 620 ? 1 : width < 900 ? 2 : 3 }

    @ViewBuilder
    private func columns(_ v: JSONValue) -> some View {
        let next = nextWeek(v)
        let slip = ReviewSlipped(v: v, under: across > 1, open: open)
        let ahead = ReviewNextWeek(v: v, week: next.week, events: next.events, open: open, plan: plan)
        let more = ReviewMore(v: v, past: false, open: open, go: go)
        switch across {
        case 3:
            ReviewColumns(count: 3) {
                ReviewColumn { slip; more.waiting; more.people }
                ReviewColumn { hours(v); doneList(v); more.roadmap; more.journal }
                ReviewColumn { ahead; goals(v); noteBox }
            }
        case 2:
            ReviewColumns(count: 2) {
                ReviewColumn { slip; more.waiting; more.people; hours(v); doneList(v); more.roadmap; more.journal }
                ReviewColumn { ahead; goals(v); noteBox }
            }
        default:
            ReviewColumn { slip; ahead; more.waiting; more.people; hours(v); doneList(v); more.roadmap; more.journal; goals(v); noteBox }
        }
    }

    /// A week gone by: what was done, where the hours went, its goals and note.
    @ViewBuilder
    private func pastColumns(_ v: JSONValue) -> some View {
        let more = ReviewMore(v: v, past: true, open: open, go: go)
        switch across {
        case 3:
            ReviewColumns(count: 3) {
                ReviewColumn { doneList(v); more.roadmap }
                ReviewColumn { hours(v); more.journal }
                ReviewColumn { goals(v); noteBox }
            }
        case 2:
            ReviewColumns(count: 2) {
                ReviewColumn { doneList(v); more.roadmap; more.journal }
                ReviewColumn { hours(v); goals(v); noteBox }
            }
        default:
            ReviewColumn { doneList(v); hours(v); more.roadmap; more.journal; goals(v); noteBox }
        }
    }

    private func hours(_ v: JSONValue) -> some View { ReviewHours(v: v, card: card, past: shown != nil, full: false) }
    private func doneList(_ v: JSONValue) -> some View { ReviewDone(v: v, past: shown != nil, open: open) }
    private func goals(_ v: JSONValue) -> some View { ReviewGoals(v: v, past: shown != nil) }
    private var noteBox: some View { ReviewNoteBox(note: note) }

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
        let folder = store.folder, week: String? = asked, saves: Int = note.note.saves
        do {
            let got = try await Task.detached(priority: .userInitiated) { () throws -> [JSONValue?] in
                let b = SharedBackend.shared
                if let week { return [try b.call("weekReview", [("week", .string(week))], folder: folder), nil, nil] }
                let review = try b.call("weekReview", [], folder: folder)
                // (only looked at: the laptop alone keeps the week's numbers in reviews/<Monday>.card.json)
                let card = try? b.call("weekCard", [("peek", .bool(true))], folder: folder)
                return [review, card, try? b.call("time", [], folder: folder)]
            }.value
            // a slow answer for a week he already left
            guard !Task.isCancelled, week == asked, let review = got[0] else { return }
            guard WeekLook.answers(from: review["from"]?.string, asked: week) else {
                stay("Earlier weeks need the next version of Nexus")
                return
            }
            guard note.take(review, asOf: saves, store) else { asked = shown; return }
            v = review
            card = got[1]
            studied = Self.minutes(week == nil ? got[2]?["week"]?["days"] : review["dayMs"])
            shown = week
            problem = nil
        } catch {
            guard !Task.isCancelled, week == asked else { return }
            let words: String = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            if v == nil { problem = words } else { stay("That week could not be read: \(words)") }
        }
    }

    /// The arrow went nowhere: the week on the page stays, with the reason in one line.
    private func stay(_ why: String) {
        notice = why
        asked = shown
    }

    private static func minutes(_ days: JSONValue?) -> [String: Int] {
        var by: [String: Int] = [:]
        for d in days?.array ?? [] { by[d["date"]?.string ?? ""] = Int((d["ms"]?.number ?? 0) / 60_000) }
        return by
    }
}

// MARK: the bar

/// One line where it fits, else the name and Done over the week's arrows and the switch.
private struct ReviewBar: View {
    let name: String
    let past: Bool
    @Binding var tab: WeeklyReviewSheet.Tab
    let step: (Int) -> Void
    let film: () -> Void
    let plan: () -> Void
    let done: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Group {
            if Device.isPhone { onPhone } else {
                ViewThatFits(in: .horizontal) {
                    line(words: true)
                    line(words: false)
                    stacked
                }
            }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, Device.isPhone ? 4 : 10)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-bar")
    }

    private func line(words: Bool) -> some View {
        HStack(spacing: 12) {
            title
            if !past { tabs }
            Spacer(minLength: 12)
            arrows
            Spacer(minLength: 12)
            Button(action: film) {
                if words { Label("Watch it as a film", systemImage: "film") } else { Image(systemName: "film") }
            }
            .buttonStyle(KitTapStyle())
            .accessibilityLabel("Watch it as a film")
            .accessibilityIdentifier("review-film")
            Button(action: plan) { Text("Plan next week").fixedSize() }
                .buttonStyle(KitTapStyle(kind: .primary))
                .accessibilityIdentifier("review-open-planner")
            doneButton
        }
    }

    private var more: some View {
        Menu {
            Button(action: plan) { Label("Plan next week", systemImage: "calendar") }.accessibilityIdentifier("review-open-planner")
            Button(action: film) { Label("Watch it as a film", systemImage: "film") }.accessibilityIdentifier("review-film")
        } label: {
            Image(systemName: "ellipsis").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("review-more")
    }

    /// The iPhone's: the week is the page's name, between its arrows, and one row under it for the two pages.
    private var onPhone: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                arrow("chevron.left", "The week before", "review-week-back") { step(-1) }.padding(.leading, -12)
                Text(short).font(.nx(size: 22, .bold, display: true)).foregroundStyle(Kit.ink).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(name).accessibilityHint("Weekly review").accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("review-week-name")
                arrow("chevron.right", "The week after", "review-week-next") { step(1) }
                    .disabled(!past)
                    .opacity(past ? 1 : 0.35)
                Spacer(minLength: 0)
                more
                doneButton.padding(.trailing, -8)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            if !past { tabs.padding(.bottom, 6) } else { Text("Weekly review").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.bottom, 6) }
        }
    }
    /// "28 Dec to 3 Jan"
    private var short: String { name.split(separator: " ").map { $0.count > 4 ? String($0.prefix(3)) : String($0) }.joined(separator: " ") }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                title
                Spacer(minLength: 8)
                more
                doneButton
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    if !past { tabs }
                    Spacer(minLength: 12)
                    arrows
                }
                VStack(alignment: .leading, spacing: 8) {
                    arrows.frame(maxWidth: .infinity)
                    if !past { tabs }
                }
            }
        }
    }

    private var title: some View {
        Text("Weekly review").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    private var tabs: some View {
        KitSwitch(items: [(WeeklyReviewSheet.Tab.week, "The week"), (.card, "Report card")], selection: $tab, tall: true, ids: ["review-tab-week", "review-tab-card"])
            .fixedSize()
    }

    private var arrows: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", "The week before", "review-week-back") { step(-1) }
            Text(name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).monospacedDigit().fixedSize()
                .accessibilityIdentifier("review-week-name")
            arrow("chevron.right", "The week after", "review-week-next") { step(1) }
                .disabled(!past)
                .opacity(past ? 1 : 0.35)
        }
    }

    private func arrow(_ icon: String, _ words: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    private var doneButton: some View {
        Button(action: done) { Text("Done").fixedSize() }
            .buttonStyle(KitTapStyle(kind: .plain))
            .accessibilityIdentifier("review-done-button")
    }
}
