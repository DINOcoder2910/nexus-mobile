import NexusCore
import SwiftUI

/// Habits on the iPad and iPhone, in the laptop's layout of Dec 28 2026 (nexus `desktop/src/habits/Habits.tsx`): today's habits as large
/// rings on a dark ground across the top (HabitsStage.swift), under it twelve weeks with a day in the same place for every habit
/// (HabitsHistory.swift) beside the nights on a clock over the hours studied (HabitsClock.swift), one under the other where it is
/// narrow or a habit is open. A habit's name opens it at the side, or as the iPhone's page (Panes, HabitForm.swift), and New habit
/// uses the same place. The bar says where they stand; ⋯ has the evening check-in, the report card and the habits put away.
/// What is drawn is worked out in NexusCore (HabitBoard, HabitPicture); reading and writing is HabitsModel. On the iPhone, Read
/// Apple Health brings the Apple Watch's sleep in, and does it again each time Habits opens once it was allowed. This device logs
/// into its own `habits/<iphone|ipad>/` files, which add up with the laptop's.
struct HabitsView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @State private var model = HabitsModel()
    /// what the page has across, and the screen with what is open beside it
    @State private var room: CGFloat = 0
    @State private var width: CGFloat = 0
    private let pressed = PhoneFolds("habits")
    @State private var picked: Picked?
    @State private var sheet: Sheet?

    enum Picked: Hashable {
        case new
        case habit(String)
    }
    private enum Sheet: String, Identifiable { case sleep, report; var id: String { rawValue } }

    private var phone: Bool { Device.isPhone && across == .compact }
    private var slim: Bool { Device.isPhone || across == .compact }
    private var open: String? {
        if case .habit(let id) = picked { return id }
        return nil
    }

    var body: some View {
        Panes(picked: $picked) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if room > 0 { page }
                }
                .frame(width: room, alignment: .leading)
                .padding(.bottom, phone ? PhonePlus.room : 40)
            }
            .refreshable { await model.load(store) }
            // (a ScrollView is as wide as what it holds: nothing until its width is known, then never less than it was, so the least is said too)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        } side: { p in
            side(p)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
        .phoneName("Habits")
        .toolbar { bar }
        .task(id: store.today) {
            await model.load(store)
            // once allowed, the Watch's nights come in each time Habits opens
            if HealthSleep.wasAllowed { await model.readHealth(quiet: true, store) }
        }
        // (put away on another device: nothing to stand beside the page any more)
        .onChange(of: model.board?.habits.map(\.id)) { _, ids in
            if let open, let ids, !ids.contains(open) { picked = nil }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .sleep:
                SleepLogSheet(bed: model.board?.nights.last?.bed, wake: model.board?.nights.last?.wake) { bed, wake in
                    model.logSleep(bed: bed, wake: wake, store)
                }
            case .report: WeeklyReviewSheet()
            }
        }
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !phone { ToolbarItem(placement: .principal) { stands } }
        ToolbarItem(placement: .topBarTrailing) {
            Button { picked = .new } label: {
                if slim { Image(systemName: "plus") } else { Label("New habit", systemImage: "plus").labelStyle(.titleAndIcon) }
            }
            .accessibilityLabel("New habit")
            .accessibilityIdentifier("habit-new")
        }
        ToolbarItem(placement: .topBarTrailing) { more }
    }

    /// The page's name and where the habits stand: beside it where there is room, else under it, without the week.
    private var stands: some View {
        let wide: Bool = !slim && width >= 760
        let lines = wide ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14)) : AnyLayout(VStackLayout(spacing: 0))
        return lines {
            Text("Habits").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            if let b = model.board, !b.habits.isEmpty {
                Text(HabitBoard.stands(b, week: wide)).font(.nx(wide ? .subheadline : .caption)).foregroundStyle(Kit.muted).monospacedDigit()
                    .accessibilityIdentifier("habits-lede")
            }
        }
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var more: some View {
        Menu {
            Button { store.shutDown = true } label: { Label("Evening check-in", systemImage: "moon.stars") }.accessibilityIdentifier("habits-checkin")
            Button { sheet = .report } label: { Label("Weekly report card", systemImage: "chart.bar") }.accessibilityIdentifier("habits-report")
            if let away = model.board?.away, !away.isEmpty {
                Section("Put away: press one to bring it back") {
                    ForEach(away) { a in
                        Button { model.bringBack(a.id, store) } label: { Label(a.name, systemImage: "archivebox") }
                            .accessibilityIdentifier("habit-back-\(a.id)")
                    }
                }
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("habits-more")
    }

    // MARK: the page

    @ViewBuilder
    private var page: some View {
        if let b = model.board {
            if b.habits.isEmpty {
                HabitStarters(width: room) { model.save($0, $0.count == 1 ? "Added 1 habit" : "Added \($0.count) habits", store) }
                section(room) { HabitsClock(board: b, width: $0, model: model, onLog: { sheet = .sleep }) }
            } else {
                if phone {
                    Text(HabitBoard.stands(b, week: false)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                        .padding(.horizontal, phoneEdge).padding(.bottom, 8)
                        .accessibilityIdentifier("habits-lede")
                }
                HabitsStage(board: b, width: room, picked: open, acts: acts)
                under(b)
            }
        } else if let p = model.problem {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your habits didn't open: \(p)").font(.nx(.callout)).foregroundStyle(Theme.late)
                Button("Try again") { Task { await model.load(store) } }.softButton()
            }
            .padding(space.colPad)
        } else {
            ProgressView("Opening your habits").frame(maxWidth: .infinity).padding(.top, 80)
        }
    }

    /// Twelve weeks and the nights: side by side on a wide iPad with nothing open, a hairline between, else one under the other.
    private func under(_ b: HabitBoard.Board) -> some View {
        let beside: Bool = room >= 860 && picked == nil
        let left: CGFloat = beside ? (room * 14 / 25).rounded() : room
        // (one stack that turns, so six weeks turned back and a day tapped stay as they were)
        let lines = beside ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return lines {
            folds("Twelve weeks", "weeks") { section(left) { HabitsHistory(board: b, width: $0, open: open, acts: acts) } }
            folds("Sleep and study", "sleep") { section(beside ? room - left : room) { HabitsClock(board: b, width: $0, model: model, onLog: { sheet = .sleep }) } }
                .overlay(alignment: .top) { if !beside && !phone { Kit.line.frame(height: 1) } }
        }
        .overlay(alignment: .leading) { if beside { Kit.line.frame(width: 1).offset(x: left) } }
    }

    /// A piece of the page `wide` across, handed what its words and drawings have of it.
    private func section(_ wide: CGFloat, @ViewBuilder _ content: (CGFloat) -> some View) -> some View {
        content(max(0, wide - 2 * space.colPad))
            .padding(.horizontal, space.colPad)
            .padding(.vertical, phone ? 4 : space.partGap)
    }

    /// On the iPhone a piece folds under its name; elsewhere it says its name itself.
    @ViewBuilder
    private func folds(_ title: String, _ id: String, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        if phone {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold(title, page: "habits", id: id, held: pressed(id)) { EmptyView() }.padding(.horizontal, phoneEdge)
                if pressed(id).wrappedValue { content() }
            }
            .padding(.top, 6)
        } else {
            content()
        }
    }

    // MARK: what is open

    @ViewBuilder
    private func side(_ p: Picked) -> some View {
        switch p {
        case .new:
            HabitForm(habit: nil, starters: startersLeft, acts: acts, onSave: { await model.saved([$0], "Added", store) }, close: { picked = nil })
        case .habit(let id):
            if let h = model.board?.habits.first(where: { $0.id == id }) {
                HabitForm(habit: h, acts: acts, onSave: { await model.saved([$0], "Saved", store) }, close: { picked = nil })
            }
        }
    }

    /// the starters not taken yet; with no habits they are the page's own rings
    private var startersLeft: [HabitStarter] {
        guard let b = model.board, !b.habits.isEmpty else { return [] }
        let have = Set((b.habits.map(\.name) + b.away.map(\.name)).map { $0.lowercased() })
        return HabitStarter.all.filter { !have.contains($0.name.lowercased()) }
    }

    private var acts: HabitActs {
        HabitActs(
            log: { h, set, add in model.log(h, set: set, add: add, store) },
            rest: { h in model.rest(h, !h.skipped, store) },
            change: { h in picked = .habit(h.id) },
            putAway: { h in
                if open == h.id { picked = nil }
                model.putAway(h, store)
            },
            sleep: { sheet = .sleep },
            timers: { go(.time) }
        )
    }

    /// Minutes as "7h 25m" ("0m" for none), for the report card and the Siri answer.
    static func hm(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        let h = m / 60
        let r = m % 60
        if h == 0 { return "\(r)m" }
        return r == 0 ? "\(h)h" : "\(h)h \(r)m"
    }
}

/// What can be done to a habit, handed to the rings and the twelve weeks.
struct HabitActs {
    /// the habit, then a value to set or an amount to add
    var log: @MainActor (HabitBoard.Habit, Double?, Double) -> Void
    var rest: @MainActor (HabitBoard.Habit) -> Void
    /// opens it at the side
    var change: @MainActor (HabitBoard.Habit) -> Void
    var putAway: @MainActor (HabitBoard.Habit) -> Void
    var sleep: @MainActor () -> Void
    var timers: @MainActor () -> Void
}
