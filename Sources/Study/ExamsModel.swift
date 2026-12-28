import SwiftUI
import NexusCore

/// What the Exams page reads and saves (backend exams.rs through SharedBackend): the subjects with their papers, tests and papers sat
/// (`exams`), what the finals know of each paper and which are over (`finals`), where each subject is heading (`gradeForecast`) and
/// where its units stand (`studyMastery`). An older core without one of them leaves that part of the page out.
@MainActor @Observable
final class ExamsModel {
    private(set) var subjects: [ExamsPage.Subject] = []
    private(set) var loaded = false
    /// why something couldn't be read or saved
    var problem: String?
    /// `finals`: a row for each paper to come, the papers that are over and wait for how they went, and the backend's clock
    private(set) var finals: [JSONValue] = []
    private(set) var asks: [JSONValue] = []
    private(set) var now: String?
    private(set) var forecast: [GradeForecast.Row] = []
    /// this core can list every bank's papers
    private(set) var hasPapers = false
    private(set) var mastery: [String: MasteryMap] = [:]

    /// half-said answers to "How did it go?", and the revision days just planned (for their Undo), per exam
    var notes: [String: String] = [:]
    var hard: [String: [String]] = [:]
    var planned: [String: [String]] = [:]

    @ObservationIgnored private var store: NexusStore?
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var again = false
    /// a day pressed is being saved: a second press waits for the page to know the first
    @ObservationIgnored private var placing = false

    // MARK: the rows

    var papers: [ExamsPage.Of<ExamsPage.Exam>] { ExamsPage.papers(subjects) }
    /// its day is past, or it is two hours after its time (the backend's word)
    func isOver(_ e: ExamsPage.Exam) -> Bool { e.days < 0 || ask(e.id) != nil }
    func ask(_ id: String) -> JSONValue? { asks.first { $0["id"]?.string == id } }
    func final(_ id: String) -> JSONValue? { finals.first { $0["id"]?.string == id } }
    func grade(_ subject: String) -> GradeForecast.Row? { forecast.first { $0.id == subject && $0.grade != nil } }

    enum HowReady: Equatable { case unknown, notPractised, part(Double) }
    /// the mastery part of the grade forecast, 0 to 100
    func howReady(_ subject: String) -> HowReady {
        guard !forecast.isEmpty else { return .unknown }
        let part = forecast.first { $0.id == subject }?.parts.first { $0.kind == "mastery" }
        guard let part else { return .notPractised }
        return .part(min(100, max(0, part.pct)))
    }

    // MARK: reading

    func load(_ store: NexusStore) async {
        self.store = store
        if loading { again = true; return }
        loading = true
        defer { loading = false }
        repeat {
            again = false
            await loadExams()
            await loadFinals()
            await loadRest()
        } while again
    }

    private func ask(_ cmd: String, _ args: [(String, JSONValue)] = []) async throws -> JSONValue {
        guard let folder = store?.folder else { throw CancellationError() }
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    private func loadExams() async {
        do {
            let read = ExamsPage.read(try await ask("exams"))
            if read != subjects { subjects = read }
            problem = nil
        } catch {
            problem = "Exams couldn't be read: \(error.localizedDescription)"
        }
        loaded = true
    }

    private func loadFinals() async {
        for _ in 0..<4 {
            guard let v = try? await ask("finals") else { return }
            finals = v["rows"]?.array ?? []
            asks = v["asks"]?.array ?? []
            now = v["now"]?.string
            // (a subject's bank is still being read: its weakest unit comes with a later ask)
            guard v["inkReading"]?.bool == true else { return }
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
        }
    }

    private func loadRest() async {
        forecast = (try? await ask("gradeForecast")).map { GradeForecast.read($0) } ?? []
        // (long to read, and only whether it can: once)
        if !hasPapers { hasPapers = (try? await ask("allPapers")) != nil }
    }

    func loadMastery(_ subject: String) async {
        guard let v = try? await ask("studyMastery", [("id", .string(subject))]) else { return }
        mastery[subject] = MasteryMap(v)
    }

    // MARK: saving

    /// The backend's answer, or nil with `problem` saying why not.
    private func write(_ cmd: String, _ args: [(String, JSONValue)]) async -> JSONValue? {
        do {
            let v = try await ask(cmd, args)
            problem = nil
            store?.reload()
            store?.didWrite()
            return v
        } catch {
            problem = "Couldn't save that: \(error.localizedDescription)"
            return nil
        }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        let done = await write(cmd, args) != nil
        let said = problem
        await refresh()
        if !done { problem = said }
    }

    /// the page again after a write, its rows first
    func refresh() async {
        guard let store else { return }
        await loadExams()
        await load(store)
    }

    private static func setArgs(_ subject: String, id: String?, date: String, time: String?, paper: String, new: Bool = false) -> [(String, JSONValue)] {
        var args: [(String, JSONValue)] = [("subject", .string(subject)), ("date", .string(date)), ("paper", .string(paper)), ("time", .string(time ?? ""))]
        if let id { args.append(("id", .string(id))) }
        if new { args.append(("new", .bool(true))) }
        return args
    }

    /// Changes one paper as shown, then saves it by its id, so the subject's other papers stay where they are.
    func change(_ subject: String, _ e: ExamsPage.Exam, _ f: (inout ExamsPage.Exam) -> Void) {
        var to = e
        f(&to)
        let paper = to.paper.trimmingCharacters(in: .whitespaces)
        to.paper = paper.isEmpty ? e.paper : paper
        guard to != e else { return }
        if let i = subjects.firstIndex(where: { $0.id == subject }), let k = subjects[i].exams.firstIndex(where: { $0.id == e.id }) {
            subjects[i].exams[k] = to
        }
        var args = Self.setArgs(subject, id: to.id, date: to.date, time: to.time, paper: to.paper)
        // (only what changed: a detail given empty is taken away)
        if to.room != e.room { args.append(("room", .string(to.room ?? ""))) }
        if to.leave != e.leave { args.append(("leave", .string(to.leave ?? ""))) }
        if to.bring != e.bring { args.append(("bring", .string(to.bring ?? ""))) }
        Task { await run("examSet", args) }
    }

    /// his own task for the final becomes the exam
    func use(_ found: ExamRoad.Found, _ subject: String) {
        Task { await run("examSet", [("subject", .string(subject)), ("date", .string(found.date)), ("time", .string(found.time ?? ""))]) }
    }

    func clear(_ s: ExamsPage.Subject, _ e: ExamsPage.Exam) {
        Task {
            guard let answer = await write("examClear", [("id", .string(e.id))]) else {
                store?.toast = .init(message: problem ?? "Couldn't save that")
                return
            }
            // the backend says how it was (its room and all), so its Undo puts back the same paper
            var undo: NexusStore.ToastAction?
            if let was = answer["was"]?.object {
                undo = NexusStore.ToastAction(label: "Undo", testId: "exam-undo", run: { Task { await self.run("examSet", was) } })
            }
            store?.toast = .init(message: "Took away \(s.name)'s \(e.paper)", action: undo)
            await refresh()
        }
    }

    func sat(_ id: String, felt: String?) {
        Task { await run("examSat", [("id", .string(id)), ("felt", felt.map { JSONValue.string($0) } ?? .null)]) }
    }

    func score(_ id: String, _ score: String) {
        Task { await run("examScore", [("id", .string(id)), ("score", .string(score))]) }
    }

    // MARK: placing

    /// A day pressed in the calendar: the picked paper goes on it, or moves to it, with Undo. `then` gets what to pick next, or with
    /// every subject placed the exam itself.
    func place(_ p: ExamRoad.Pick, on day: String, today: String, then: @escaping (ExamRoad.Pick?, String?) -> Void) {
        let all = subjects.map { ExamsPage.road($0, today: today) }
        guard !placing, let go = ExamRoad.placing(p, on: day, today: today, all) else { return }
        placing = true
        Task {
            let answer = await write("examSet", Self.setArgs(go.subject, id: go.id, date: go.date, time: go.time, paper: go.paper, new: go.new))
            if answer != nil { await loadExams() }
            placing = false
            guard let done = answer else {
                store?.toast = .init(message: problem ?? "Couldn't save that")
                return
            }
            let id = done["id"]?.string ?? go.id
            store?.toast = .init(message: go.words, action: undoPlacing(go, id: id, added: done["added"]?.bool == true))
            then(go.next, go.next == nil ? id : nil)
            await refresh()
        }
    }

    /// Undo of a press on a day, as the laptop decides it: a moved exam goes back to its day, an added one is taken away, and his own
    /// task that became the exam stays.
    private func undoPlacing(_ go: ExamRoad.Placing, id: String?, added: Bool) -> NexusStore.ToastAction? {
        if let was = go.was {
            let back = Self.setArgs(go.subject, id: was.id, date: was.date, time: was.time, paper: was.paper)
            return NexusStore.ToastAction(label: "Undo", testId: "exam-undo", run: { Task { await self.run("examSet", back) } })
        }
        guard added, go.canTakeAway, let id else { return nil }
        return NexusStore.ToastAction(label: "Undo", testId: "exam-undo", run: { Task { await self.run("examClear", [("id", .string(id))]) } })
    }
}

/// "09:00" as a time to pick, and back.
enum ExamClock {
    static func time(_ hhmm: String) -> Date {
        let parts: [Int] = hhmm.split(separator: ":").compactMap { Int($0) }
        let h: Int = parts.first ?? 9
        let m: Int = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func words(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let h: Int = c.hour ?? 9
        let m: Int = c.minute ?? 0
        return String(format: "%02d:%02d", h, m)
    }
}
