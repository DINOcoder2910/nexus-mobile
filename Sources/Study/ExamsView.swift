import SwiftUI
import NexusCore

/// Exams on the iPad and iPhone, as the laptop's Exams panel (nexus `desktop/src/screens/Exams.tsx`, backend exams.rs through
/// SharedBackend): a section per class subject with a row per paper not sat yet (paper, day, time and the days left) and + Paper
/// for another (examSet with new, named by the next number), its readiness line (practice due,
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
    /// The picked day is for another paper of the subject (+ Paper), not its first exam.
    @State private var addingPaper = false
    /// Where each subject is heading (the laptop's gradeForecast; empty on a core without it)
    @State private var forecast: [GradeForecast.Row] = []
    /// every bank's papers (the laptop's allPapers; nil on a core without it, and All papers stays away)
    @State private var papers: AllPapers.Listing?
    @Environment(\.pushPage) private var pushPage

    struct Exam: Equatable, Identifiable {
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
        /// the next paper (Home, At a glance and Time read this one)
        var exam: Exam?
        var more: Int
        /// every paper not sat yet, soonest first (the laptop's `exams`; IB subjects sit two or three)
        var exams: [Exam]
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
                if let papers { allPapersRow(papers) }
            }
            if forecast.contains(where: { $0.grade != nil }) { forecastSection }
            ForEach(subjects) { s in
                Section {
                    if s.exams.isEmpty { noExamRow(s) }
                    ForEach(s.exams) { e in examRow(s, e) }
                    if !s.exams.isEmpty { addPaperRow(s) }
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

    // MARK: All papers

    /// the way into All papers: every paper of every subject's bank in one list (round 6, as the laptop's Exams has it)
    private func allPapersRow(_ l: AllPapers.Listing) -> some View {
        NavigationLink { AllPapersView() } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All papers").font(.nx(.body))
                    Text(AllPapers.lede(l)).font(.nx(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "doc.on.doc") }
        }
        .accessibilityIdentifier("exams-all-papers")
    }

    // MARK: the grade forecast

    /// Where each class subject is heading on the 1 to 7 scale and the unit that would move it most (the laptop's Forecast.tsx).
    private var forecastSection: some View {
        Section {
            ForEach(forecast.filter { $0.grade != nil }) { r in forecastRow(r) }
            if let none = GradeForecast.noneLine(forecast) {
                Text(none).font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("forecast-none")
            }
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionTitle(title: "Grade forecast")
                Text("from what Nexus keeps · rough boundaries").font(.nx(.footnote)).foregroundStyle(.secondary).textCase(nil)
            }
        }
    }

    private func forecastRow(_ r: GradeForecast.Row) -> some View {
        let grade: String = r.grade.map { "\($0)" } ?? ""
        let range: String = GradeForecast.range(r)
        var line: String = GradeForecast.partsLine(r)
        if let next = GradeForecast.nextLine(r) { line += line.isEmpty ? next : " · " + next }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle().fill(store.color(workstream: r.id)).frame(width: 9, height: 9)
                Text(r.name).font(.nx(.body))
                Spacer()
                Text(grade).font(.nx(.title3, .semibold)).accessibilityIdentifier("forecast-grade")
                if range != grade { Text(range).font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
            Text(line).font(.nx(.caption)).foregroundStyle(Kit.muted)
            if let m = r.move { moveLink(r.id, m) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    /// Would move it most: the unit's page (on the iPad's path stack as a page, as the Study shelf's bank)
    @ViewBuilder
    private func moveLink(_ subject: String, _ m: GradeForecast.Move) -> some View {
        let label = Label("Would move it most: \(m.code) \(m.title)", systemImage: "gauge.with.dots.needle.50percent")
            .font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
        Group {
            if pushPage != nil, !Device.isPhone {
                NavigationLink(value: Screen.studyUnit(subject, m.code)) { label }
            } else {
                NavigationLink { UnitDetailView(workstreamId: subject, code: m.code) } label: { label }
            }
        }
        .accessibilityIdentifier("forecast-move")
    }

    // MARK: rows

    /// One paper: its name, the days left, its day and time, and its menu.
    private func examRow(_ s: Subject, _ e: Exam) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Paper", text: Binding(get: { e.paper }, set: { p in updateExam(e.id) { $0.paper = p } }))
                    .font(.nx(.body, .semibold))
                    .submitLabel(.done)
                    .onSubmit { save(s.id, e.id) }
                    .accessibilityIdentifier("exam-paper")
                Spacer()
                Text(Self.left(e.days)).font(.nx(.body, .semibold)).foregroundStyle(e.days <= 3 ? Theme.accent : Kit.ink)
                    .accessibilityIdentifier("exam-left")
                // a core from before a row per paper sends only the next one and how many more
                if s.more > 0, s.exams.count == 1 { Text("· \(s.more) more").font(.nx(.caption)).foregroundStyle(Kit.muted) }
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
                        updateExam(e.id) { $0.time = "09:00" }
                        save(s.id, e.id)
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
                Menu {
                    if e.time != nil {
                        Button { updateExam(e.id) { $0.time = nil }; save(s.id, e.id) } label: { Label("No time", systemImage: "clock.badge.xmark") }
                    }
                    Button(role: .destructive) { clear(s, e) } label: { Label("Take this paper away", systemImage: "xmark") }
                } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Kit.muted) }
                .accessibilityLabel("More for \(s.name)'s \(e.paper)")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-row")
    }

    private func noExamRow(_ s: Subject) -> some View {
        HStack {
            Text("No exam set").foregroundStyle(Kit.muted)
            Spacer()
            Button("Set the day") {
                pickDay = Days.date(Days.add(store.today, 7)) ?? Date()
                addingPaper = false
                picking = s
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("exam-set")
        }
    }

    /// + Paper: another exam of the subject (the laptop's examSet with new), named by the next number.
    private func addPaperRow(_ s: Subject) -> some View {
        Button {
            let last: String = s.exams.last?.date ?? store.today
            pickDay = Days.date(Days.add(last, 2)) ?? Date()
            addingPaper = true
            picking = s
        } label: { Label("Paper", systemImage: "plus") }
        .font(.nx(.subheadline, .medium))
        .buttonStyle(.borderless)
        .accessibilityIdentifier("exam-add-paper")
    }

    /// The name a new paper gets: the next number after the subject's papers ("Paper 2").
    static func nextPaper(_ s: Subject) -> String {
        let count: Int = max(s.exams.count, s.more + (s.exam == nil ? 0 : 1))
        return "Paper \(count + 1)"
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
                .navigationTitle(addingPaper ? "\(s.name): \(Self.nextPaper(s))" : "\(s.name)'s exam")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Set") {
                            let day = Days.iso(pickDay)
                            let another: Bool = addingPaper
                            let paper: String = another ? Self.nextPaper(s) : "Paper 1"
                            picking = nil
                            Task { await set(s.id, id: nil, date: day, time: nil, paper: paper, new: another) }
                        }
                        .accessibilityIdentifier("exam-set-ok")
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: editing

    /// Changes one paper as shown (its save follows).
    private func updateExam(_ id: String, _ f: (inout Exam) -> Void) {
        for i in subjects.indices {
            if let k = subjects[i].exams.firstIndex(where: { $0.id == id }) {
                var x = subjects[i].exams[k]
                f(&x)
                subjects[i].exams[k] = x
            }
        }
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

    private func dayBinding(_ subject: String, _ e: Exam) -> Binding<Date> {
        Binding(get: { Days.date(e.date) ?? Date() }, set: { d in
            updateExam(e.id) { $0.date = Days.iso(d) }
            save(subject, e.id)
        })
    }

    private func timeBinding(_ subject: String, _ e: Exam) -> Binding<Date> {
        Binding(get: { Self.time(e.time ?? "09:00") }, set: { d in
            updateExam(e.id) { $0.time = Self.clock(d) }
            save(subject, e.id)
        })
    }

    /// Saves one paper by its id, so the subject's other papers stay where they are.
    private func save(_ subject: String, _ examId: String) {
        guard let s = subjects.first(where: { $0.id == subject }), let e = s.exams.first(where: { $0.id == examId }) else { return }
        let paper = e.paper.trimmingCharacters(in: .whitespaces)
        Task { await set(subject, id: e.id, date: e.date, time: e.time, paper: paper.isEmpty ? "Paper 1" : paper) }
    }

    private func set(_ subject: String, id: String?, date: String, time: String?, paper: String, new: Bool = false) async {
        var args: [(String, JSONValue)] = [("subject", .string(subject)), ("date", .string(date)), ("paper", .string(paper)), ("time", .string(time ?? ""))]
        if let id { args.append(("id", .string(id))) }
        if new { args.append(("new", .bool(true))) }
        await run("examSet", args)
    }

    private func clear(_ s: Subject, _ e: Exam) {
        Task {
            await run("examClear", [("id", .string(e.id))])
            store.toast = .init(message: "Took away \(s.name)'s \(e.paper)")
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
            let exam: Exam? = s["exam"].flatMap { examOf($0) }
            // every paper not sat yet; a core from before a row per paper sends only the next one
            var exams: [Exam] = []
            for e in s["exams"]?.array ?? [] { if let x = examOf(e) { exams.append(x) } }
            if exams.isEmpty, let exam { exams = [exam] }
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
            out.append(Subject(id: id, name: s["name"]?.string ?? id, exam: exam, more: Int(s["more"]?.number ?? 0), exams: exams, sat: sat, ready: ready))
        }
        subjects = out
        loaded = true
        // the forecast, on a core that has it (an older one answers "unknown command" and the section stays away)
        let fc = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("gradeForecast", [], folder: folder) }.value
        forecast = fc.map { GradeForecast.read($0) } ?? []
        // All papers, on a core that has it
        let ap = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("allPapers", [], folder: folder) }.value
        papers = ap.map { AllPapers.read($0) }
    }

    private func examOf(_ e: JSONValue) -> Exam? {
        guard let eid = e["id"]?.string else { return nil }
        return Exam(id: eid, paper: e["paper"]?.string ?? "Paper 1", date: e["date"]?.string ?? store.today,
                    time: e["time"]?.string, days: Int(e["days"]?.number ?? 0))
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
