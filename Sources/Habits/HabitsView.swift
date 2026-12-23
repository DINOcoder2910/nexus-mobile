import SwiftUI
import NexusCore

/// Habits on the iPad and iPhone, as the laptop's Habits screen (nexus `desktop/src/habits/Habits.tsx`, backend `habits.rs` through
/// SharedBackend): a few habits for a healthy day, one press each, with streaks a rest day doesn't break, goals a day or a few days
/// a week, habits to stay off, and the last two weeks of sleep beside the hours studied. On the iPhone, Read Apple Health brings
/// the Apple Watch's sleep in (HealthSleep), and does it again each time Habits opens once it was allowed. This device logs into
/// its own `habits/<iphone|ipad>/` files, which add up with the laptop's.
struct HabitsView: View {
    @Environment(NexusStore.self) private var store
    @State private var habits: [Habit] = []
    @State private var nights: [Night] = []
    @State private var head = ""
    @State private var loaded = false
    @State private var problem: String?
    @State private var healthWords: String?
    @State private var reading = false
    @State private var sleepOpen = false
    @State private var minutesFor: Habit?
    @State private var adding = false

    struct Habit: Identifiable, Equatable {
        var id: String
        var name: String
        var kind: String
        var goal: Double
        var unit: String
        var when: String
        var avoid: Bool
        var value: Double
        var met: Bool
        var due: Bool
        var skipped: Bool
        var streak: Int
        var perWeek: Bool
        var weekDone: Int
        var weekDue: Int
        /// the last 14 days, oldest first: true done, false missed, nil not due (or a rest day)
        var days: [Bool?]
    }

    struct Night: Identifiable, Equatable {
        var date: String
        var sleepMin: Double?
        var studyMin: Double
        var id: String { date }
    }

    /// The starters, as the laptop's (HabitForm.tsx STARTERS).
    struct Starter: Identifiable {
        var id: String
        var habit: [(String, JSONValue)]
        init(_ id: String, _ habit: [(String, JSONValue)]) { self.id = id; self.habit = habit }
    }

    static let starters: [Starter] = [
        Starter("Sleep 8 hours", [("name", .string("Sleep 8 hours")), ("kind", .string("sleep")), ("goal", .number(480)), ("when", .string("morning"))]),
        Starter("Drink water", [("name", .string("Drink water")), ("kind", .string("count")), ("goal", .number(8)), ("unit", .string("glasses"))]),
        Starter("Move 30 minutes", [("name", .string("Move")), ("kind", .string("minutes")), ("goal", .number(30))]),
        Starter("Fruit and veg", [("name", .string("Fruit and veg")), ("kind", .string("count")), ("goal", .number(5))]),
        Starter("Outside 20 minutes", [("name", .string("Outside")), ("kind", .string("minutes")), ("goal", .number(20))]),
        Starter("Screens off by 11", [("name", .string("Screens off by 11")), ("kind", .string("check")), ("when", .string("evening"))]),
        Starter("Study 3 hours", [("name", .string("Study 3 hours")), ("kind", .string("study")), ("goal", .number(180))]),
        Starter("Stretch", [("name", .string("Stretch")), ("kind", .string("check")), ("when", .string("morning"))]),
        Starter("Phone in bed (stay off)", [("name", .string("Phone in bed")), ("kind", .string("check")), ("avoid", .bool(true)), ("when", .string("evening"))]),
    ]

    var body: some View {
        List {
            Section {
                Text(head.isEmpty ? "A few habits for a healthy day. Press one when it's done." : head)
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            ForEach(["morning", "anytime", "evening"], id: \.self) { part in
                let rows = habits.filter { Self.part($0.when) == part }
                if !rows.isEmpty {
                    Section {
                        ForEach(rows) { h in row(h) }
                    } header: { SectionTitle(title: part == "morning" ? "Morning" : part == "evening" ? "Evening" : "Any time") }
                }
            }
            if loaded && habits.isEmpty { starterSection }
            sleepSection
            if loaded && !habits.isEmpty { starterSection }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Habits")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New habit")
                    .accessibilityIdentifier("habit-new")
            }
        }
        .task {
            await load()
            // once allowed, the Watch's nights come in each time Habits opens
            if HealthSleep.wasAllowed { await readHealth(quiet: true) }
        }
        .sheet(isPresented: $sleepOpen) { SleepLogSheet { bed, wake in Task { await logSleep(bed, wake) } } }
        .sheet(item: $minutesFor) { h in minutesSheet(h) }
        .sheet(isPresented: $adding) { NewHabitSheet { args in Task { await save(args) } } }
    }

    /// The starters not taken yet: first on an empty page, under the rest once there are habits.
    private var starterSection: some View {
        Section {
            ForEach(Self.starters.filter { s in !habits.contains { $0.name.lowercased() == Self.nameOf(s.habit).lowercased() } }) { s in
                Button { Task { await save(s.habit) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: Self.symbol(name: s.id, kind: "")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
                            .frame(width: 34, height: 34).background(Kit.accentWash, in: Circle())
                        Text(s.id).font(.nx(.body)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 8)
                        Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.id)
                .accessibilityIdentifier("habit-starter")
            }
        } header: { SectionTitle(title: habits.isEmpty ? "Start with one" : "More to try") }
    }

    // MARK: rows

    private func row(_ h: Habit) -> some View {
        HStack(spacing: 12) {
            Button { press(h) } label: { ring(h) }
                .buttonStyle(.plain)
                .accessibilityLabel(h.met ? "\(h.name), done" : "\(h.name), press when done")
                .accessibilityIdentifier("habit-press-\(h.id)")
            VStack(alignment: .leading, spacing: 3) {
                Text(h.name).font(.nx(.body, .semibold))
                Text(sub(h)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("habit-sub-\(h.id)")
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                dots(h)
                Text(streakWords(h)).font(.nx(.caption, .semibold)).foregroundStyle(h.streak > 0 ? Theme.accent : Kit.muted)
                    .accessibilityIdentifier("habit-streak-\(h.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing) {
            Button(h.skipped ? "Not a rest day" : "Rest day") { Task { await skip(h) } }.tint(.indigo)
            Button("Put away", role: .destructive) { Task { await putAway(h) } }
        }
        .contextMenu {
            Button(h.skipped ? "Not a rest day" : "Rest day today") { Task { await skip(h) } }
            Button("Put away", role: .destructive) { Task { await putAway(h) } }
        }
    }

    private func ring(_ h: Habit) -> some View {
        let part = fill(h)
        return ZStack {
            Circle().stroke(Kit.muted.opacity(0.22), lineWidth: 3.5)
            Circle().trim(from: 0, to: part).stroke(h.avoid ? Color.orange : Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if h.skipped { Image(systemName: "moon.zzz").font(.nx(.caption)).foregroundStyle(.indigo) }
            else if h.met && h.kind == "check" { Image(systemName: "checkmark").font(.nx(.subheadline, .bold)).foregroundStyle(Theme.accent) }
            else if h.kind == "count" && h.value > 0 { Text("\(Int(h.value))").font(.nx(.subheadline, .semibold)) }
            else {
                Image(systemName: Self.symbol(name: h.name, kind: h.kind)).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(h.met ? Theme.accent : Kit.muted)
            }
        }
        .frame(width: 38, height: 38)
        .contentShape(Rectangle())
        .animation(Kit.spring, value: part)
        .sensoryFeedback(.success, trigger: h.met) { was, now in !was && now }
    }

    /// a habit's sign, from its words (then from what it counts)
    static func symbol(name: String, kind: String) -> String {
        let n = name.lowercased()
        let signs: [(String, String)] = [("sleep", "bed.double"), ("water", "drop"), ("drink", "drop"), ("stretch", "figure.flexibility"), ("move", "figure.walk"),
                                         ("walk", "figure.walk"), ("run", "figure.run"), ("gym", "dumbbell"), ("fruit", "carrot"), ("veg", "carrot"),
                                         ("outside", "sun.max"), ("screen", "moon"), ("phone", "iphone"), ("study", "book"), ("read", "book"), ("write", "pencil")]
        for (word, sign) in signs where n.contains(word) { return sign }
        switch kind {
        case "sleep": return "bed.double"
        case "study": return "book"
        case "minutes": return "timer"
        case "count": return "number"
        default: return "checkmark"
        }
    }

    private func fill(_ h: Habit) -> CGFloat {
        if h.avoid { return h.value > 0 ? 1 : 0 }
        let goal: Double = max(h.goal, 1)
        let part: Double = min(h.value / goal, 1)
        return CGFloat(part)
    }

    private func dots(_ h: Habit) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(h.days.enumerated()), id: \.offset) { _, d in
                Circle().fill(dotColor(d, avoid: h.avoid)).frame(width: 5, height: 5)
            }
        }
    }

    private func dotColor(_ d: Bool?, avoid: Bool) -> Color {
        guard let d else { return Kit.muted.opacity(0.15) }
        return d ? (avoid ? Color.orange : Theme.accent) : Kit.muted.opacity(0.4)
    }

    private func sub(_ h: Habit) -> String {
        if h.skipped { return "Rest day: the streak waits" }
        if h.avoid { return h.value > 0 ? "Slipped today" : "Not today, so far" }
        var s: String
        switch h.kind {
        case "sleep": s = h.value > 0 ? "\(Self.hm(h.value)) last night" : "no night logged"
        case "study": s = "\(Self.hm(h.value)) of \(Self.hm(h.goal)), from your timers"
        case "minutes": s = "\(Int(h.value))m of \(Int(h.goal))m"
        case "count": s = "\(Int(h.value)) of \(Int(h.goal))" + (h.unit.isEmpty ? "" : " \(h.unit)")
        default: s = h.met ? "done" : "not yet"
        }
        if h.perWeek { s += " · \(h.weekDone) of \(h.weekDue) this week" }
        return s
    }

    private func streakWords(_ h: Habit) -> String {
        if h.streak <= 0 { return "" }
        if h.perWeek { return h.streak == 1 ? "1 week" : "\(h.streak) weeks" }
        return h.streak == 1 ? "1 day" : "\(h.streak) days"
    }

    static func hm(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        let h = m / 60
        let r = m % 60
        if h == 0 { return "\(r)m" }
        return r == 0 ? "\(h)h" : "\(h)h \(r)m"
    }

    static func part(_ when: String) -> String { when == "morning" || when == "evening" ? when : "anytime" }

    static func nameOf(_ args: [(String, JSONValue)]) -> String { args.first { $0.0 == "name" }?.1.string ?? "" }

    // MARK: sleep beside study

    private var sleepSection: some View {
        Section {
            if nights.contains(where: { $0.sleepMin != nil || $0.studyMin > 0 }) {
                bars
            } else {
                Text("Each night's sleep and that day's study show here side by side.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            Button { sleepOpen = true } label: { Label("Log last night", systemImage: "bed.double") }
                .accessibilityIdentifier("habit-sleep-log")
            if HealthSleep.available {
                Button { Task { await readHealth(quiet: false) } } label: {
                    HStack {
                        Label("Read Apple Health", systemImage: "heart.text.square")
                        Spacer()
                        if reading { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(reading)
                .accessibilityIdentifier("habit-health")
            }
            if let healthWords { Text(healthWords).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("habit-health-words") }
        } header: { SectionTitle(title: "Sleep and study") } footer: {
            Text("Violet: hours slept that night. Green: hours studied that day.")
        }
    }

    private var bars: some View {
        let topStudy: Double = max(180, nights.map(\.studyMin).max() ?? 0)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(nights) { n in
                VStack(spacing: 3) {
                    HStack(alignment: .bottom, spacing: 1) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.purple.opacity(0.7)).frame(width: 6, height: barHeight(n.sleepMin ?? 0, top: 600))
                        RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 6, height: barHeight(n.studyMin, top: topStudy))
                    }
                    .frame(height: 64, alignment: .bottom)
                    Text(String(n.date.suffix(2))).font(.nx(.caption2)).foregroundStyle(n.date == store.today ? Theme.accent : Kit.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(barsWords)
        .accessibilityIdentifier("habit-bars")
    }

    private func barHeight(_ v: Double, top: Double) -> CGFloat {
        let part: Double = min(max(v, 0) / max(top, 1), 1)
        let h: Double = part * 60
        return CGFloat(max(h, v > 0 ? 2 : 0))
    }

    private var barsWords: String {
        guard let last = nights.last else { return "" }
        let slept = last.sleepMin.map { Self.hm($0) } ?? "no sleep logged"
        return "Last night \(slept), today \(Self.hm(last.studyMin)) studied"
    }

    // MARK: minutes

    private func minutesSheet(_ h: Habit) -> some View {
        NavigationStack {
            List {
                Section {
                    ForEach([10, 15, 20, 30, 45, 60], id: \.self) { m in
                        Button("Add \(m) minutes") { minutesFor = nil; Task { await log(h, [("add", .number(Double(m)))]) } }
                            .accessibilityIdentifier("habit-add-\(m)")
                    }
                    if h.value > 0 { Button("Clear today", role: .destructive) { minutesFor = nil; Task { await log(h, [("set", .number(0))]) } } }
                } footer: { Text("\(Int(h.value)) of \(Int(h.goal)) minutes today") }
            }
            .navigationTitle(h.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { minutesFor = nil } } }
        }
        .presentationDetents([.medium])
    }

    // MARK: changing

    /// One press: a yes/no flips, a count goes up one, minutes ask how many; sleep opens Log last night; study fills from the timers.
    private func press(_ h: Habit) {
        switch h.kind {
        case "sleep": sleepOpen = true
        case "study": store.toast = .init(message: "Study fills from your timers: start one on a task.")
        case "minutes" where !h.avoid: minutesFor = h
        case "count" where !h.avoid: Task { await log(h, [("add", .number(1))]) }
        default: Task { await log(h, [("set", .number(h.value > 0 ? 0 : 1))]) }
        }
    }

    private func log(_ h: Habit, _ args: [(String, JSONValue)]) async {
        await run("habitLog", [("id", .string(h.id))] + args)
    }

    private func skip(_ h: Habit) async {
        await run("habitSkip", [("id", .string(h.id)), ("skip", .bool(!h.skipped))])
    }

    private func putAway(_ h: Habit) async {
        await run("habitRemove", [("id", .string(h.id))])
        store.toast = .init(message: "Put \(h.name) away. Its days are kept.")
    }

    private func save(_ habit: [(String, JSONValue)]) async {
        await run("habitSave", [("habit", .object(habit))])
    }

    private func logSleep(_ bed: String, _ wake: String) async {
        await run("sleepLog", [("bed", .string(bed)), ("wake", .string(wake))])
    }

    private func readHealth(quiet: Bool) async {
        reading = true
        defer { reading = false }
        do {
            let got = try await HealthSleep.read(days: 14)
            if got.isEmpty {
                if !quiet { healthWords = "No sleep in Apple Health for the last two weeks. In the Health app, check that Nexus may read Sleep (your profile › Apps › Nexus)." }
                return
            }
            let rows: [JSONValue] = got.map { n in
                .object([("day", .string(n.day)), ("bed", .string(n.bed)), ("wake", .string(n.wake)), ("min", .number(Double(n.minutes))), ("from", .string("health"))])
            }
            await run("sleepImport", [("nights", .array(rows))])
            healthWords = "\(got.count) night\(got.count == 1 ? "" : "s") from Apple Health."
        } catch {
            if !quiet { healthWords = HealthSleep.words(error) }
        }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        let folder = store.folder
        let device: [(String, JSONValue)] = [("device", .string(Device.isPhone ? "iphone" : "ipad"))]
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args + device, folder: folder) }.value
            problem = nil
            store.reload()
        } catch {
            problem = "Couldn't save that: \(error.localizedDescription)"
        }
        await load()
    }

    // MARK: reading

    private func load() async {
        let folder = store.folder
        let v = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("habits", [("days", .number(14))], folder: folder) }.value
        var out: [Habit] = []
        for h in v?["habits"]?.array ?? [] {
            guard let id = h["id"]?.string else { continue }
            let t = h["today"]
            let w = h["thisWeek"]
            var days: [Bool?] = []
            for g in (h["grid"]?.array ?? []).suffix(14) {
                if g["due"]?.bool != true || g["skipped"]?.bool == true { days.append(nil) } else { days.append(g["done"]?.bool == true) }
            }
            out.append(Habit(id: id, name: h["name"]?.string ?? id, kind: h["kind"]?.string ?? "check", goal: h["goal"]?.number ?? 1,
                             unit: h["unit"]?.string ?? "", when: h["when"]?.string ?? "anytime", avoid: h["avoid"]?.bool == true,
                             value: t?["value"]?.number ?? 0, met: t?["met"]?.bool == true, due: t?["due"]?.bool == true,
                             skipped: t?["skipped"]?.bool == true, streak: Int(h["streak"]?.number ?? 0), perWeek: h["per"]?.string == "week",
                             weekDone: Int(w?["done"]?.number ?? 0), weekDue: Int(w?["due"]?.number ?? 0), days: days))
        }
        var ns: [Night] = []
        for n in v?["nights"]?.array ?? [] {
            guard let d = n["date"]?.string else { continue }
            ns.append(Night(date: d, sleepMin: n["sleepMin"]?.number, studyMin: n["studyMin"]?.number ?? 0))
        }
        habits = out
        nights = ns
        head = headWords(v?["week"])
        loaded = true
    }

    private func headWords(_ w: JSONValue?) -> String {
        guard !habits.isEmpty else { return "" }
        let doneToday = habits.filter { $0.due && $0.met && !$0.avoid }.count
        let dueToday = habits.filter { $0.due && !$0.avoid }.count
        var s = "\(doneToday) of \(dueToday) today"
        if let kept = w?["kept"]?.number, let due = w?["due"]?.number, due > 0 { s += " · \(Int(kept)) of \(Int(due)) kept this week" }
        if let avg = w?["sleepAvg"]?.number { s += " · sleep \(Self.hm(avg)) a night" }
        return s
    }
}

/// Log last night: when you went to bed and woke up (the laptop's SleepStudy form).
struct SleepLogSheet: View {
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var bed = SleepLogSheet.at(23, 0)
    @State private var wake = SleepLogSheet.at(7, 0)

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Went to bed", selection: $bed, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-bed")
                DatePicker("Woke up", selection: $wake, displayedComponents: .hourAndMinute).accessibilityIdentifier("habit-sleep-wake")
            }
            .navigationTitle("Last night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(Self.hhmm(bed), Self.hhmm(wake)); dismiss() }.accessibilityIdentifier("habit-sleep-save")
                }
            }
        }
        .presentationDetents([.medium])
    }

    static func at(_ h: Int, _ m: Int) -> Date {
        Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// A new habit: its name, what counts, a goal, how often, and whether it is one to stay off.
struct NewHabitSheet: View {
    let onSave: ([(String, JSONValue)]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = "check"
    @State private var goal = 8
    @State private var week = 0
    @State private var avoid = false
    @State private var when = "anytime"

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (Drink water, Stretch…)", text: $name).accessibilityIdentifier("habit-form-name")
                Picker("Counts", selection: $kind) {
                    Text("Done or not").tag("check")
                    Text("A count").tag("count")
                    Text("Minutes").tag("minutes")
                    Text("Hours slept").tag("sleep")
                    Text("Hours studied").tag("study")
                }
                if kind != "check" {
                    Stepper(goalWords, value: $goal, in: 1...999)
                }
                Stepper(week == 0 ? "Every day" : "\(week) times a week", value: $week, in: 0...6)
                Picker("When", selection: $when) {
                    Text("Morning").tag("morning")
                    Text("Any time").tag("anytime")
                    Text("Evening").tag("evening")
                }
                Toggle("One to stay off (a day counts when nothing is logged)", isOn: $avoid)
            }
            .navigationTitle("New habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(args); dismiss() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("habit-form-save")
                }
            }
        }
    }

    private var goalWords: String {
        switch kind {
        case "minutes": return "Goal: \(goal) minutes"
        case "sleep", "study": return "Goal: \(goal) hours"
        default: return "Goal: \(goal) a day"
        }
    }

    private var args: [(String, JSONValue)] {
        var a: [(String, JSONValue)] = [("name", .string(name.trimmingCharacters(in: .whitespaces))), ("kind", .string(kind)), ("when", .string(when))]
        let hours = kind == "sleep" || kind == "study"
        if kind != "check" { a.append(("goal", .number(Double(hours ? goal * 60 : goal)))) }
        if week > 0 { a.append(("week", .number(Double(week)))) }
        if avoid { a.append(("avoid", .bool(true))) }
        return a
    }
}
