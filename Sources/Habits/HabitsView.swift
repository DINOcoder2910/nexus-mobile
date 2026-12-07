import SwiftUI
import NexusCore

/// Habits on the iPad and iPhone, as the laptop's Habits (nexus desktop/src/habits/Habits.tsx, backend habits.rs through
/// SharedBackend): today's rings in their Morning / Any time / Evening groups, one press each (a yes/no flips, a count goes up
/// one, minutes ask how many), ⋯ › Rest day today (the streak holds), and Sleep and study: last night typed in beside the hours
/// the timers kept, two weeks of them. What is ticked here is this device's line (`habits/ipad/…`, `habits/iphone/…`), which adds
/// up with the laptop's; Undo on the bar puts that file back. A core older than the laptop's (no habits commands) shows the
/// habits' names from habits.yaml and says what's missing.
struct HabitsView: View {
    @Environment(NexusStore.self) private var store
    @State private var board: HabitBoard.Board?
    @State private var loaded = false
    /// this device's core has no habits commands yet: the names only
    @State private var olderCore = false
    @State private var names: [String] = []
    @State private var problem: String?
    /// a minutes habit whose press asks how many
    @State private var minutesFor: HabitBoard.Habit?
    @State private var sleepOpen = false
    @State private var bed = HabitsView.at(23, 0)
    @State private var wake = HabitsView.at(7, 0)

    private var device: String { Device.isPhone ? "iphone" : "ipad" }

    var body: some View {
        List {
            Section {
                Text(lede).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("habits-lede")
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            if olderCore { olderSection }
            if let b = board {
                ForEach(HabitBoard.groups(b)) { g in
                    Section {
                        ForEach(g.habits) { h in habitRow(h) }
                    } header: {
                        SectionTitle(title: g.label)
                    }
                }
                sleepSection(b)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Habits")
        .task(id: store.snapshot.loadedAt) { await load() }
        .confirmationDialog(minutesFor?.name ?? "", isPresented: Binding(get: { minutesFor != nil }, set: { if !$0 { minutesFor = nil } }), titleVisibility: .visible) {
            if let h = minutesFor {
                ForEach([10, 15, 30], id: \.self) { m in
                    Button("+\(m) min") { log(h, [("add", .number(Double(m)))], words: "\(h.name): \(m) min logged") }
                }
                Button("Clear today", role: .destructive) { log(h, [("set", .number(0))], words: "\(h.name): cleared") }
            }
        }
        .sheet(isPresented: $sleepOpen) { sleepSheet }
    }

    private var lede: String {
        if olderCore { return "Your habits, as the laptop keeps them." }
        guard let b = board else { return loaded ? "" : "Reading your habits…" }
        return HabitBoard.lede(b)
    }

    // MARK: a core older than the laptop's

    private var olderSection: some View {
        Section {
            ForEach(names, id: \.self) { n in Text(n) }
            Text(names.isEmpty
                 ? "This \(Device.isPhone ? "iPhone" : "iPad")'s Nexus is older than the laptop's: Habits works here once the app is updated. Make habits on the laptop meanwhile."
                 : "This \(Device.isPhone ? "iPhone" : "iPad")'s Nexus is older than the laptop's: tick these on the laptop until the app is updated.")
                .font(.nx(.caption)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("habits-older-core")
        }
    }

    // MARK: a habit

    private func habitRow(_ h: HabitBoard.Habit) -> some View {
        HStack(spacing: 12) {
            Button { press(h) } label: { ring(h) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(h.name): \(HabitBoard.valueWords(h))")
                .accessibilityIdentifier("habit-press-\(h.id)")
            VStack(alignment: .leading, spacing: 2) {
                Text(h.avoid ? "Not: \(h.name)" : h.name).font(.nx(.body))
                Text(HabitBoard.meta(h)).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("habit-meta-\(h.id)")
            }
            Spacer(minLength: 8)
            Text(HabitBoard.streakWords(h)).font(.nx(.caption, .semibold)).foregroundStyle(h.streak > 0 ? Theme.accent : Kit.faint)
                .accessibilityIdentifier("habit-streak-\(h.id)")
            Menu {
                if h.kind == "count" && h.value > 0 {
                    Button { log(h, [("add", .number(-1))], words: "\(h.name): one less") } label: { Label("One less", systemImage: "minus") }
                }
                if h.due {
                    Button { skip(h) } label: {
                        Label(h.skipped ? "Not a rest day" : "Rest day today", systemImage: h.skipped ? "arrow.uturn.backward" : "moon.zzz")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Kit.muted).frame(width: 30, height: 30)
            }
            .accessibilityLabel("More for \(h.name)")
            .accessibilityIdentifier("habit-more-\(h.id)")
        }
        .opacity(h.due && !h.skipped ? 1 : 0.6)
    }

    /// the ring: how full today is, with the count, a tick when kept, or a cross when a habit to stay off slipped
    private func ring(_ h: HabitBoard.Habit) -> some View {
        let f: Double = HabitBoard.fraction(h)
        let count: Bool = h.kind == "count" && !h.avoid
        let mark: String? = h.avoid ? (h.value > 0 ? "xmark" : "checkmark") : (h.met ? "checkmark" : nil)
        return ZStack {
            Circle().stroke(Kit.line, lineWidth: 4)
            Circle().trim(from: 0, to: CGFloat(f))
                .stroke(h.avoid && h.value > 0 ? Theme.late : Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if count {
                Text("\(Int(h.value.rounded()))").font(.nx(.caption, .semibold)).foregroundStyle(Kit.ink)
            } else if let mark {
                Image(systemName: mark).font(.nx(.caption, .bold)).foregroundStyle(Theme.accent)
            }
        }
        .frame(width: 36, height: 36)
        .contentShape(Circle())
        .animation(.snappy, value: f)
    }

    // MARK: sleep and study

    private func sleepSection(_ b: HabitBoard.Board) -> some View {
        let last: HabitBoard.Night? = b.nights.last
        return Section {
            Text(HabitBoard.sleepStudyLine(b.week)).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("habit-ss-sum")
            SleepStudyBars(nights: b.nights, today: b.today)
            Button(last?.sleepMin != nil ? "Change last night" : "Log last night") { openSleep(last) }
                .accessibilityIdentifier("habit-sleep-log")
        } header: {
            SectionTitle(title: "Sleep and study")
        }
    }

    private var sleepSheet: some View {
        NavigationStack {
            Form {
                DatePicker("Went to bed", selection: $bed, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-bed")
                DatePicker("Woke up", selection: $wake, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-wake")
                if let m = HabitBoard.slept(bed: ExamsView.clock(bed), wake: ExamsView.clock(wake)) {
                    Text("Slept \(HabitBoard.dur(m))").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            }
            .navigationTitle("Last night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sleepOpen = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveSleep() }.accessibilityIdentifier("habit-sleep-save")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func openSleep(_ last: HabitBoard.Night?) {
        bed = Self.at(last?.bed ?? "23:00")
        wake = Self.at(last?.wake ?? "07:00")
        sleepOpen = true
    }

    private func saveSleep() {
        guard let args = HabitBoard.sleepArgs(bed: ExamsView.clock(bed), wake: ExamsView.clock(wake)) else {
            problem = "Going to bed and waking up can't be the same time."
            return
        }
        sleepOpen = false
        write("sleepLog", args, words: "Last night logged")
    }

    // MARK: pressing and writing

    private func press(_ h: HabitBoard.Habit) {
        switch HabitBoard.press(h) {
        case .setTo(let v): log(h, [("set", .number(v))], words: v > 0 ? "\(h.name): done" : "\(h.name): not done")
        case .add(let v): log(h, [("add", .number(v))], words: "\(h.name): logged")
        case .minutes: minutesFor = h
        case .sleep: openSleep(board?.nights.last)
        case .timers: store.toast = .init(message: "\(h.name) fills from your timers")
        }
    }

    private func log(_ h: HabitBoard.Habit, _ args: [(String, JSONValue)], words: String) {
        write("habitLog", [("id", .string(h.id))] + args, words: words)
    }

    private func skip(_ h: HabitBoard.Habit) {
        let on: Bool = !h.skipped
        write("habitSkip", [("id", .string(h.id)), ("skip", .bool(on))], words: on ? "\(h.name): rest day, the streak holds" : "\(h.name): back on today")
    }

    /// One write through the laptop's backend on this device's line, off the main thread; Undo on the bar puts the file back.
    private func write(_ cmd: String, _ args: [(String, JSONValue)], words: String) {
        let folder = store.folder
        let rel = "habits/\(device)/\(String(store.today.prefix(7))).yaml"
        let url = folder.appendingPathComponent(rel)
        let all: [(String, JSONValue)] = args + [("device", .string(device))]
        Task {
            let before: String? = try? FolderAccess.read(url)
            do {
                _ = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call(cmd, all, folder: folder)
                }.value
                let after: String = (try? FolderAccess.read(url)) ?? ""
                problem = nil
                store.reload()
                store.didWrite(touched: [rel])
                var change = Change(file: rel, before: before ?? "", after: after, message: words)
                change.created = before == nil
                store.toast = .init(message: words, change: after == (before ?? "") ? nil : change)
            } catch {
                problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            await load()
        }
    }

    // MARK: reading

    private func load() async {
        let folder = store.folder
        let touched = Self.habitFiles(folder)
        let got: Result<JSONValue, Error> = await Task.detached(priority: .userInitiated) { () -> Result<JSONValue, Error> in
            SharedBackend.shared.changed(touched)
            return Result { try SharedBackend.shared.call("habits", [("days", .number(14))], folder: folder) }
        }.value
        switch got {
        case .success(let v):
            board = HabitBoard.read(v)
            olderCore = false
        case .failure(let e):
            let words = (e as? SharedBackend.Failure)?.description ?? e.localizedDescription
            if words.hasPrefix("unknown command") {
                olderCore = true
                names = HabitBoard.names(habitsFile: (try? FolderAccess.read(folder.appendingPathComponent("habits/habits.yaml"))) ?? "")
            } else {
                problem = words
            }
        }
        loaded = true
    }

    /// Every file under habits/ and time/ (relative), told to the backend before it reads them: sync or this app's timers may
    /// have written them since.
    static func habitFiles(_ root: URL) -> [String] {
        var out: [String] = ["habits/habits.yaml"]
        let fm = FileManager.default
        for top in ["habits", "time"] {
            let base = root.appendingPathComponent(top, isDirectory: true)
            for d in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] {
                let dir = base.appendingPathComponent(d, isDirectory: true)
                for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasSuffix(".yaml") {
                    out.append("\(top)/\(d)/\(f)")
                }
            }
        }
        return out
    }

    // MARK: times

    static func at(_ h: Int, _ m: Int) -> Date {
        Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func at(_ hhmm: String) -> Date { ExamsView.time(hhmm) }
}

/// Two weeks of nights and days: each day a pair of bars, the sleep that ended that morning and the hours the timers kept
/// (the laptop's SleepStudy).
struct SleepStudyBars: View {
    var nights: [HabitBoard.Night]
    var today: String

    var body: some View {
        let top: Double = Self.top(nights)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(nights, id: \.date) { n in
                VStack(spacing: 3) {
                    HStack(alignment: .bottom, spacing: 2) {
                        bar(n.sleepMin ?? 0, top, Theme.accent.opacity(0.55))
                        bar(n.studyMin, top, Theme.accent)
                    }
                    .frame(height: 64, alignment: .bottom)
                    Text(Self.weekday(n.date)).font(.nx(.caption2)).foregroundStyle(n.date == today ? Kit.ink : Kit.faint)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep and study, the last two weeks")
    }

    private func bar(_ min: Double, _ top: Double, _ color: Color) -> some View {
        let h: Double = Self.height(min, top)
        return RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 5, height: CGFloat(h))
    }

    static func top(_ nights: [HabitBoard.Night]) -> Double {
        var t: Double = 600
        for n in nights {
            let s: Double = n.sleepMin ?? 0
            if s > t { t = s }
            if n.studyMin > t { t = n.studyMin }
        }
        return t
    }

    static func height(_ min: Double, _ top: Double) -> Double {
        let f: Double = min / top
        return Swift.max(1, f * 64)
    }

    /// "Mo", "Tu" for a day
    static func weekday(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return "" }
        let i: Int = Calendar.current.component(.weekday, from: d)
        let names: [String] = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
        return names[(i - 1) % 7]
    }
}
