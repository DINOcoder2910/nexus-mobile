import NexusCore
import SwiftUI

/// Habits on the iPad and iPhone, as the laptop's page of Dec 23 2026 (nexus `desktop/src/habits/Habits.tsx`): today's habits as large
/// rings under Morning, Any time and Evening on one surface that warms as the day fills (HabitsStage.swift), twelve weeks with a
/// day in the same place for every habit (HabitsHistory.swift), and the nights on a clock over the hours studied (HabitsClock.swift).
/// What is drawn is worked out in NexusCore (HabitBoard, HabitPicture); reading and writing is HabitsModel. On the iPhone, Read
/// Apple Health brings the Apple Watch's sleep in, and does it again each time Habits opens once it was allowed. This device logs
/// into its own `habits/<iphone|ipad>/` files, which add up with the laptop's.
struct HabitsView: View {
    var go: (Screen) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    @State private var model = HabitsModel()
    @State private var room: CGFloat = 0
    @State private var sheet: Sheet?

    enum Sheet: Identifiable {
        case new, sleep
        case change(HabitBoard.Habit)
        var id: String {
            switch self {
            case .new: return "new"
            case .sleep: return "sleep"
            case .change(let h): return "change-" + h.id
            }
        }
    }

    private var edge: CGFloat { room < 600 ? 16 : 28 }
    /// what the page's words and drawings have across
    private var width: CGFloat { max(0, min(1080, room - 2 * edge)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if width > 0 { page }
            }
            .frame(width: width, alignment: .leading)
            .padding(.top, 4)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .background(Kit.page)
        .navigationTitle("Habits")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sheet = .new } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New habit")
                    .accessibilityIdentifier("habit-new")
            }
        }
        .task(id: store.today) {
            await model.load(store)
            // once allowed, the Watch's nights come in each time Habits opens
            if HealthSleep.wasAllowed { await model.readHealth(quiet: true, store) }
        }
        .refreshable { await model.load(store) }
        .sheet(item: $sheet) { s in sheetView(s) }
    }

    @ViewBuilder
    private var page: some View {
        if let b = model.board {
            Text(HabitBoard.lede(b)).font(.nx(.callout)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, -18)
                .accessibilityIdentifier("habits-lede")
            if b.habits.isEmpty {
                HabitStarters(width: width) { model.save($0, $0.count == 1 ? "Added 1 habit" : "Added \($0.count) habits", store) }
            } else {
                HabitsStage(board: b, width: width, acts: acts)
                HabitsHistory(board: b, width: width, acts: acts)
            }
            HabitsClock(board: b, width: width, model: model, onLog: { sheet = .sleep })
            HabitsMore(board: b, width: width, model: model)
        } else if let p = model.problem {
            VStack(alignment: .leading, spacing: 12) {
                Text("Your habits didn't open: \(p)").font(.nx(.callout)).foregroundStyle(Theme.late)
                Button("Try again") { Task { await model.load(store) } }.softButton()
            }
        } else {
            ProgressView("Opening your habits").frame(maxWidth: .infinity).padding(.top, 80)
        }
    }

    private var acts: HabitActs {
        HabitActs(
            log: { h, set, add in model.log(h, set: set, add: add, store) },
            rest: { h in model.rest(h, !h.skipped, store) },
            change: { h in sheet = .change(h) },
            putAway: { h in model.putAway(h, store) },
            sleep: { sheet = .sleep },
            timers: { go(.time) }
        )
    }

    @ViewBuilder
    private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .new: HabitForm(habit: nil) { model.save([$0], nil, store) }
        case .change(let h): HabitForm(habit: h) { model.save([$0], nil, store) }
        case .sleep:
            SleepLogSheet(bed: model.board?.nights.last?.bed, wake: model.board?.nights.last?.wake) { bed, wake in
                model.logSleep(bed: bed, wake: wake, store)
            }
        }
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
    var change: @MainActor (HabitBoard.Habit) -> Void
    var putAway: @MainActor (HabitBoard.Habit) -> Void
    var sleep: @MainActor () -> Void
    var timers: @MainActor () -> Void
}

/// The foot of the page: the starters not taken yet, and the habits put away.
struct HabitsMore: View {
    let board: HabitBoard.Board
    let width: CGFloat
    let model: HabitsModel
    @Environment(NexusStore.self) private var store

    private var left: [HabitStarter] {
        let have = Set((board.habits.map(\.name) + board.away.map(\.name)).map { $0.lowercased() })
        return HabitStarter.all.filter { !have.contains($0.name.lowercased()) }
    }

    var body: some View {
        if !board.habits.isEmpty && !left.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "More to try")
                FlowRow(spacing: 8) {
                    ForEach(left) { s in
                        Button { model.save([s.habit], "Added \(s.name)", store) } label: { Label(s.name, systemImage: "plus") }
                            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                            .accessibilityLabel(s.name)
                            .accessibilityIdentifier("habit-starter")
                    }
                }
            }
            .frame(width: width, alignment: .leading)
        }
        if !board.away.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Put away. Press one to bring it back.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                FlowRow(spacing: 8) {
                    ForEach(board.away) { a in
                        Button(a.name) { model.bringBack(a.id, store) }
                            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                            .accessibilityIdentifier("habit-back-\(a.id)")
                    }
                }
            }
            .frame(width: width, alignment: .leading)
        }
    }
}
