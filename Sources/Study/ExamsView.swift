import SwiftUI
import NexusCore

/// Exams on the iPad and iPhone, as the laptop's Exams panel (nexus `desktop/src/screens/Exams.tsx`, backend exams.rs through
/// SharedBackend): one row per class subject with its exam's paper, day, time and the days left, its readiness line (practice due,
/// the bank's marks, the week's time on it), and the papers already sat with how they went and the score. An exam is a starred
/// task tagged exam in its subject's tasks, so it also counts down in Key dates on Home and Today. Opened from Study and Go anywhere.
struct ExamsView: View {
    @Environment(NexusStore.self) private var store
    @State private var subjects: [Subject] = []
    @State private var loaded = false
    @State private var problem: String?
    /// The subject whose day is being picked (no exam yet), and the day shown in the picker.
    @State private var picking: Subject?
    @State private var pickDay = Date()

    struct Exam: Equatable {
        var id: String
        var paper: String
        var date: String
        var time: String?
        var days: Int
    }

    struct Sat: Equatable, Identifiable {
        var id: String
        var paper: String
        var date: String
        var felt: String?
        var score: String?
    }

    struct Subject: Equatable, Identifiable {
        var id: String
        var name: String
        var exam: Exam?
        var more: Int
        var sat: [Sat]
        var ready: String?
    }

    var body: some View {
        let setCount: Int = subjects.filter { ($0.exam?.days ?? -1) >= 0 }.count
        List {
            Section {
                Text(setCount > 0 ? "\(setCount) of \(subjects.count) subjects have their exam set. Each one counts down on Home and Today as a key date, with that subject's practice due."
                             : "No exam set yet. Each one you set counts down on Home and Today as a key date, with that subject's practice due.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            ForEach(subjects) { s in
                Section {
                    examRow(s)
                    if let r = s.ready, s.exam != nil {
                        Text(r).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("exam-ready")
                    }
                    ForEach(s.sat) { x in satRow(x) }
                } header: {
                    HStack(spacing: 8) {
                        Circle().fill(store.color(workstream: s.id)).frame(width: 9, height: 9)
                        SectionTitle(title: s.name)
                    }
                }
            }
            if loaded && subjects.isEmpty {
                Section { Text("Your class subjects show here.").foregroundStyle(.secondary) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Exams")
        .task { await load() }
        .sheet(item: $picking) { s in daySheet(s) }
    }

    // MARK: rows

    @ViewBuilder
    private func examRow(_ s: Subject) -> some View {
        if let e = s.exam {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Paper", text: Binding(get: { e.paper }, set: { p in update(s.id) { $0.exam?.paper = p } }))
                        .font(.nx(.body, .semibold))
                        .submitLabel(.done)
                        .onSubmit { save(s.id) }
                        .accessibilityIdentifier("exam-paper")
                    Spacer()
                    Text(Self.left(e.days)).font(.nx(.body, .semibold)).foregroundStyle(e.days <= 3 ? Theme.accent : Kit.ink)
                        .accessibilityIdentifier("exam-left")
                    if s.more > 0 { Text("· \(s.more) more").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                HStack(spacing: 12) {
                    DatePicker("Day", selection: dayBinding(s.id, e), displayedComponents: .date)
                        .labelsHidden()
                        .accessibilityIdentifier("exam-date")
                    if e.time != nil {
                        DatePicker("Time", selection: timeBinding(s.id, e), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityIdentifier("exam-time")
                    } else {
                        Button("Add time") {
                            update(s.id) { $0.exam?.time = "09:00" }
                            save(s.id)
                        }
                        .buttonStyle(.borderless)
                    }
                    Spacer()
                    Menu {
                        if e.time != nil {
                            Button { update(s.id) { $0.exam?.time = nil }; save(s.id) } label: { Label("No time", systemImage: "clock.badge.xmark") }
                        }
                        Button(role: .destructive) { clear(s) } label: { Label("Take this exam away", systemImage: "xmark") }
                    } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Kit.muted) }
                    .accessibilityLabel("More for \(s.name)'s exam")
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("exam-row")
        } else {
            HStack {
                Text("No exam set").foregroundStyle(Kit.muted)
                Spacer()
                Button("Set the day") {
                    pickDay = Days.date(Days.add(store.today, 7)) ?? Date()
                    picking = s
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("exam-set")
            }
        }
    }

    private func satRow(_ x: Sat) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(x.paper), sat \(Days.label(x.date))").font(.nx(.subheadline))
                Text(x.felt.map { "Went \($0)" } ?? "How did it go?").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer()
            Menu {
                ForEach([("well", "Well"), ("okay", "Okay"), ("badly", "Badly")], id: \.0) { f in
                    Button(f.1) { Task { await sat(x.id, felt: f.0) } }
                }
                if x.felt != nil { Button("Not noted") { Task { await sat(x.id, felt: nil) } } }
            } label: { Text(x.felt == nil ? "It went…" : "Change").font(.nx(.caption)) }
            TextField("Score", text: Binding(get: { x.score ?? "" }, set: { v in updateSat(x.id) { $0.score = v } }))
                .font(.nx(.subheadline)).multilineTextAlignment(.trailing).frame(width: 90)
                .submitLabel(.done)
                .onSubmit { Task { await score(x.id) } }
                .accessibilityIdentifier("exam-score")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-sat")
    }

    private func daySheet(_ s: Subject) -> some View {
        NavigationStack {
            DatePicker("Day", selection: $pickDay, in: Date()..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("\(s.name)'s exam")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Set") {
                            let day = Days.iso(pickDay)
                            picking = nil
                            Task { await set(s.id, id: nil, date: day, time: nil, paper: "Paper 1") }
                        }
                        .accessibilityIdentifier("exam-set-ok")
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: editing

    private func update(_ id: String, _ f: (inout Subject) -> Void) {
        guard let i = subjects.firstIndex(where: { $0.id == id }) else { return }
        var s = subjects[i]
        f(&s)
        subjects[i] = s
    }

    private func updateSat(_ id: String, _ f: (inout Sat) -> Void) {
        for i in subjects.indices {
            if let k = subjects[i].sat.firstIndex(where: { $0.id == id }) {
                var x = subjects[i].sat[k]
                f(&x)
                subjects[i].sat[k] = x
            }
        }
    }

    private func dayBinding(_ id: String, _ e: Exam) -> Binding<Date> {
        Binding(get: { Days.date(e.date) ?? Date() }, set: { d in
            update(id) { $0.exam?.date = Days.iso(d) }
            save(id)
        })
    }

    private func timeBinding(_ id: String, _ e: Exam) -> Binding<Date> {
        Binding(get: { Self.time(e.time ?? "09:00") }, set: { d in
            update(id) { $0.exam?.time = Self.clock(d) }
            save(id)
        })
    }

    private func save(_ id: String) {
        guard let s = subjects.first(where: { $0.id == id }), let e = s.exam else { return }
        let paper = e.paper.trimmingCharacters(in: .whitespaces)
        Task { await set(id, id: e.id, date: e.date, time: e.time, paper: paper.isEmpty ? "Paper 1" : paper) }
    }

    private func set(_ subject: String, id: String?, date: String, time: String?, paper: String) async {
        var args: [(String, JSONValue)] = [("subject", .string(subject)), ("date", .string(date)), ("paper", .string(paper)), ("time", .string(time ?? ""))]
        if let id { args.append(("id", .string(id))) }
        await run("examSet", args)
    }

    private func clear(_ s: Subject) {
        guard let e = s.exam else { return }
        Task {
            await run("examClear", [("id", .string(e.id))])
            store.toast = .init(message: "Took away \(s.name)'s exam")
        }
    }

    private func sat(_ id: String, felt: String?) async {
        await run("examSat", [("id", .string(id)), ("felt", felt.map { JSONValue.string($0) } ?? .null)])
    }

    private func score(_ id: String) async {
        let x = subjects.flatMap(\.sat).first { $0.id == id }
        await run("examScore", [("id", .string(id)), ("score", .string(x?.score ?? ""))])
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        let folder = store.folder
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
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
        let v = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("exams", [], folder: folder) }.value
        var out: [Subject] = []
        for s in v?["subjects"]?.array ?? [] {
            guard let id = s["id"]?.string else { continue }
            var exam: Exam? = nil
            if let e = s["exam"], let eid = e["id"]?.string {
                exam = Exam(id: eid, paper: e["paper"]?.string ?? "Paper 1", date: e["date"]?.string ?? store.today,
                            time: e["time"]?.string, days: Int(e["days"]?.number ?? 0))
            }
            var sat: [Sat] = []
            for x in s["sat"]?.array ?? [] {
                guard let xid = x["id"]?.string else { continue }
                sat.append(Sat(id: xid, paper: x["paper"]?.string ?? "Paper", date: x["date"]?.string ?? "", felt: x["felt"]?.string, score: x["score"]?.string))
            }
            var ready: String? = nil
            if let r = s["ready"], r["due"]?.number != nil {
                let due = Int(r["due"]?.number ?? 0)
                let done = Int(r["done"]?.number ?? 0)
                let hard = Int(r["hard"]?.number ?? 0)
                let minutes = Int(r["minutes"]?.number ?? 0)
                ready = ExamReadinessSection.line(due: due, done: done, hard: hard, minutes: minutes)
            }
            out.append(Subject(id: id, name: s["name"]?.string ?? id, exam: exam, more: Int(s["more"]?.number ?? 0), sat: sat, ready: ready))
        }
        subjects = out
        loaded = true
    }

    // MARK: words

    /// the laptop's `left`: "Today", "Tomorrow", "5 days", "past"
    static func left(_ n: Int) -> String {
        if n < 0 { return "past" }
        if n == 0 { return "Today" }
        if n == 1 { return "Tomorrow" }
        return "\(n) days"
    }

    static func time(_ hhmm: String) -> Date {
        let parts: [Int] = hhmm.split(separator: ":").compactMap { Int($0) }
        let h: Int = parts.first ?? 9
        let m: Int = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let h: Int = c.hour ?? 9
        let m: Int = c.minute ?? 0
        return String(format: "%02d:%02d", h, m)
    }
}

/// The way into Exams from Study.
struct ExamsRow: View {
    var body: some View {
        NavigationLink(destination: { ExamsView() }) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Exams").font(.nx(.body))
                    Text("Each subject's paper, day and time, and how the ones sat went").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "calendar.badge.clock") }
        }
        .accessibilityIdentifier("study-exams")
    }
}
