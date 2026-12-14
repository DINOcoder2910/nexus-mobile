import SwiftUI
import NexusCore

/// Maths' practice papers and the no-calculator drill, as the laptop's Study › Practice papers has them (`desktop/backend/src/mathsprep.rs`
/// and `mathsdrill.rs`, through NexusCore's SharedBackend): papers made from the question bank, sat against the clock, marked beside the
/// markscheme, the questions that lost marks back to redo, and three-minute drill rounds. The iPad draws what the laptop's backend
/// answers; every rule (which questions, how long, what is weak) is there.
@Observable
final class MathsPrepLibrary {
    static let shared = MathsPrepLibrary()

    /// Bumped after each change, so the screens read again.
    var version = 0
    /// A change that could not be made, for the screen to show.
    var problem: String?
    /// The practice paper a board was opened from (Write on it): Study goes back to it when the board closes.
    var returnTo: (workstream: String, paper: String)?

    static let papersFile = "study/maths/papers.yaml"
    /// every other subject's practice tests (the bank's Tests, backend banktests.rs); Maths' tests are its practice papers' file
    static let testsFile = "study/tests.yaml"
    /// the tests file of a subject, for sync to send what a change wrote
    static func testsFile(_ store: NexusStore, _ id: String) -> String { isMaths(store.snapshot.workstreams[id]?.name ?? "") ? papersFile : testsFile }
    static let drillFile = "study/maths/drill.yaml"

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        // the folder changed underneath (sync, another window): the backend is told, the screens read again
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NexusStore.readAgain, object: nil, queue: .main) { [weak self] n in
            SharedBackend.shared.changed(n.userInfo?["touched"] as? [String])
            self?.version += 1
        })
        observers.append(nc.addObserver(forName: NexusStore.folderChanged, object: nil, queue: .main) { [weak self] _ in
            self?.version += 1
        })
    }

    /// A maths subject (as the backend's `subject_word`: its name says maths).
    static func isMaths(_ name: String) -> Bool { name.range(of: "math", options: .caseInsensitive) != nil }

    /// One read off the main thread: the answer, or why the backend refused it.
    static func read(_ cmd: String, _ id: String, _ args: [(String, JSONValue)] = [], folder: URL) async -> Result<JSONValue, Error> {
        await Task.detached(priority: .userInitiated) {
            Result { try SharedBackend.shared.call(cmd, [("id", .string(id))] + args, folder: folder) }
        }.value
    }

    func canWrite(_ store: NexusStore) -> Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    /// The last change sent, so the next waits for it: changes reach the backend in the order they were made.
    @ObservationIgnored private var lastChange: Task<Void, Never>?

    /// One change through the backend, off the main thread (a long read on another thread holds the backend, and the app must not
    /// stop answering while it waits: Dec 4), then sync is told (the file it wrote), the screens read again and `done` gets the
    /// answer (nil when it couldn't be made, with `problem` saying why). `file` "": the whole subject folder (bankBoards writes a
    /// board beside each paper, wherever its sheets are).
    func change(_ store: NexusStore, _ id: String, _ cmd: String, _ args: [(String, JSONValue)], file: String = papersFile,
                done: ((JSONValue?) -> Void)? = nil) {
        guard canWrite(store) else { problem = "This folder is read-only here."; done?(nil); return }
        let folder = store.folder, before = lastChange
        let all: [(String, JSONValue)] = [("id", .string(id))] + args
        lastChange = Task { @MainActor in
            await before?.value
            let got = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.call(cmd, all, folder: folder) }
            }.value
            switch got {
            case .success(let v):
                if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [file.isEmpty ? w.folder : w.folder + "/" + file]) } else { store.didWrite() }
                self.problem = nil
                self.version += 1
                done?(v)
            case .failure(let e):
                self.problem = "\(e)"
                done?(nil)
            }
        }
    }

    /// A JSON object of strings as a dictionary (a test's sections, its papers' titles).
    static func strings(_ v: JSONValue?) -> [String: String] {
        (v?.object ?? []).reduce(into: [String: String]()) { d, kv in if let x = kv.1.string { d[kv.0] = x } }
    }

    /// Now in milliseconds, as the laptop's screens send it.
    static var nowMs: Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    /// "1:05:09" or "54:09" from seconds.
    static func clock(_ secs: Int) -> String {
        let s = max(0, secs)
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }

    /// The five topics' short names (the laptop's TOPIC_SHORT).
    static let topicShort = ["Number & algebra", "Functions", "Geometry & trig", "Stats & probability", "Calculus"]

    /// A share as the laptop's bars colour it: a paper's marks good from 70%, middling from 45% (the drill's skills: 80 and 60).
    static func tone(_ got: Double, _ of: Double, good: Double = 0.7, mid: Double = 0.45) -> Color {
        guard of > 0 else { return Kit.faint }
        let p = got / of
        return p >= good ? Theme.accent : p >= mid ? Theme.soon : Theme.late
    }
}

/// A share as a thin bar (the laptop's `.mp-bar`).
struct MathsBar: View {
    let got: Double
    let of: Double
    var width: CGFloat? = nil
    var good = 0.7
    var mid = 0.45

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.hover)
                Capsule().fill(MathsPrepLibrary.tone(got, of, good: good, mid: mid))
                    .frame(width: of > 0 ? g.size.width * min(1, got / of) : 0)
            }
        }
        .frame(width: width, height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: what the backend answers (mathsprep.rs)

/// A place in a PDF: a page and how far down it.
typealias MathsPrepAt = (page: Int, y: Double)

/// One practice paper as Practice papers lists it (`mathsPrepHome`).
struct MathsPrepRow: Identifiable {
    var id: String
    var made: String
    var title: String
    var minutes: Int
    var marks: Int
    var questions: Int
    var started: Bool
    var running: Double?
    var ended: Bool
    var used: Int
    var got: Int
    var of: Int
    var marked: Int
    /// a test's source ("Generated from past papers"), the papers its questions came from, its units and kinds (testsHome)
    var source = "Generated from past papers"
    var paperNames: [String] = []
    var units: [String] = []
    var kinds: [(kind: String, n: Int)] = []
    var sections: [String: String] = [:]

    init(_ v: JSONValue) {
        id = v["id"]?.string ?? ""
        made = v["made"]?.string ?? ""
        source = v["source"]?.string ?? "Generated from past papers"
        paperNames = v["paperNames"]?.array?.compactMap(\.string) ?? []
        units = v["units"]?.array?.compactMap(\.string) ?? []
        kinds = v["kinds"]?.object?.map { (kind: $0.0, n: Int($0.1.number ?? 0)) } ?? []
        sections = MathsPrepLibrary.strings(v["sections"])
        title = v["title"]?.string ?? "Practice paper"
        minutes = Int(v["minutes"]?.number ?? 0)
        marks = Int(v["marks"]?.number ?? 0)
        questions = Int(v["questions"]?.number ?? 0)
        started = v["started"]?.number != nil
        running = v["running"]?.number
        ended = v["ended"]?.number != nil
        used = Int(v["used"]?.number ?? 0)
        got = Int(v["got"]?.number ?? 0)
        of = Int(v["of"]?.number ?? 0)
        marked = Int(v["marked"]?.number ?? 0)
    }

    var done: Bool { ended && marked >= questions }

    /// "5 multiple choice, 2 Paper 2": how many of each kind, by its section's name
    var kindWords: String {
        kinds.map { k in "\(k.n) " + (sections[k.kind].map { $0.replacingOccurrences(of: #" \(.*\)$"#, with: "", options: .regularExpression).lowercased() } ?? (k.kind.isEmpty ? "other" : "Section \(k.kind)")) }.joined(separator: ", ")
    }

    /// "not started", "clock running", "paused, 41:20 left", "3 of 12 marked", "71 of 98 · 72%"
    var state: String {
        if !started { return "not started" }
        if !ended { return running != nil ? "clock running" : "paused, \(MathsPrepLibrary.clock(minutes * 60 - used)) left" }
        if marked < questions { return "\(marked) of \(questions) marked" }
        return "\(got) of \(of) · \(MathsPrepLibrary.pct(got, of))%"
    }
}

/// One question of a practice paper (`mathsPrepPaper`): a whole question of the bank, its parts together.
struct MathsPrepQuestion: Identifiable {
    var n: Int
    var section: String
    var paper: String
    var key: String
    var parts: [String]
    var marks: Int
    var guessed: Bool
    var topics: [String]
    var from: MathsPrepAt?
    var to: MathsPrepAt?
    var place: BankLibrary.Place?
    var title: String?
    var mark: (got: Int, of: Int)?
    var id: Int { n }

    init(_ v: JSONValue) {
        n = Int(v["n"]?.number ?? 0)
        section = v["section"]?.string ?? "A"
        paper = v["paper"]?.string ?? ""
        key = v["key"]?.string ?? ""
        parts = v["parts"]?.array?.compactMap(\.string) ?? [key]
        marks = Int(v["marks"]?.number ?? 0)
        guessed = v["guessed"]?.bool ?? false
        topics = v["topics"]?.array?.compactMap(\.string) ?? []
        from = BankLibrary.pageSpot(v["from"])
        to = BankLibrary.pageSpot(v["to"])
        place = BankLibrary.place(v["place"], strokes: Int(v["strokes"]?.number ?? 0))
        title = v["title"]?.string
        if let m = v["mark"], let g = m["got"]?.number, let o = m["of"]?.number { mark = (got: Int(g), of: Int(o)) }
    }

    var strokes: Int { place?.strokes ?? 0 }
    var isPdf: Bool { paper.lowercased().hasSuffix(".pdf") }
}

/// One practice paper, to sit and mark (`mathsPrepPaper`).
struct MathsPrepPaper {
    var id: String
    var title: String
    var calc: String
    var minutes: Int
    var marks: Int
    var questions: [MathsPrepQuestion]
    var started: Bool
    var running: Double?
    var ended: Bool
    var used: Int
    var got: Int
    var of: Int
    var markedCount: Int
    /// a test's own (banktests.rs): its sections' names by kind, your instructions, the marks line on or off, where it is from
    var sections: [String: String] = [:]
    var instructions = ""
    var showMarks = true
    var source = "Generated from past papers"
    var paperTitles: [String: String] = [:]
    var subject = ""

    init(_ v: JSONValue) {
        id = v["id"]?.string ?? ""
        title = v["title"]?.string ?? "Practice paper"
        calc = v["calc"]?.string ?? ""
        sections = MathsPrepLibrary.strings(v["sections"])
        instructions = v["instructions"]?.string ?? ""
        showMarks = v["showMarks"]?.bool ?? true
        source = v["source"]?.string ?? "Generated from past papers"
        paperTitles = MathsPrepLibrary.strings(v["paperTitles"])
        subject = v["subject"]?.string ?? ""
        minutes = Int(v["minutes"]?.number ?? 0)
        marks = Int(v["marks"]?.number ?? 0)
        questions = v["questions"]?.array?.map(MathsPrepQuestion.init) ?? []
        started = v["started"]?.number != nil
        running = v["running"]?.number
        ended = v["ended"]?.number != nil
        used = Int(v["used"]?.number ?? 0)
        got = Int(v["got"]?.number ?? 0)
        of = Int(v["of"]?.number ?? 0)
        markedCount = Int(v["markedCount"]?.number ?? 0)
    }

    /// The sections in the order the questions ask them.
    var sectionKeys: [String] { questions.reduce(into: [String]()) { if !$0.contains($1.section) { $0.append($1.section) } } }
    /// A section's name: the test's own (its paper kind), else Maths' Section A and B.
    func sectionName(_ s: String) -> String { sections[s] ?? (s.isEmpty ? "Questions" : "Section \(s)") }
    /// The marks line at the top (off when the test was made without it).
    var marksLine: String { "Total \(marks) marks in \(minutes) minutes. Each question's marks are in brackets." }

    /// Seconds left on the clock at `now` (below 0 once over).
    func left(at now: Date) -> Int {
        var u = Double(used)
        if let r = running { u += max(0, now.timeIntervalSince1970 - r / 1000) }
        return minutes * 60 - Int(u.rounded(.down))
    }
}

/// A question that lost marks, back to redo (`mathsPrepHome`'s `redo`).
struct MathsPrepRedo: Identifiable {
    var id: String
    var paper: String
    var key: String
    var parts: [String]
    var topics: [String]
    var marks: Int
    var got: Int
    var of: Int
    var due: Bool
    var inDays: Int
    var from: MathsPrepAt?
    var to: MathsPrepAt?

    init(_ v: JSONValue) {
        id = v["id"]?.string ?? ""
        paper = v["paper"]?.string ?? ""
        key = v["key"]?.string ?? ""
        parts = v["parts"]?.array?.compactMap(\.string) ?? [key]
        topics = v["topics"]?.array?.compactMap(\.string) ?? []
        marks = Int(v["marks"]?.number ?? 0)
        got = Int(v["got"]?.number ?? 0)
        of = Int(v["of"]?.number ?? 0)
        due = v["due"]?.bool ?? false
        inDays = Int(v["inDays"]?.number ?? 0)
        from = BankLibrary.pageSpot(v["q"]?["from"])
        to = BankLibrary.pageSpot(v["q"]?["to"])
    }
}

/// Practice papers' home (`mathsPrepHome`), or any subject's tests (`testsHome`: the list comes as `tests`).
struct MathsPrepHomeData {
    var sl: Bool
    var today: String
    var papers: [MathsPrepRow]
    var redo: [MathsPrepRedo]
    /// topics 1 to 5: (n, name, got, of)
    var topics: [(n: Int, name: String, got: Int, of: Int)]
    var weakest: [(code: String, got: Int, of: Int)]
    var units: [(code: String, title: String)]

    init(_ v: JSONValue) {
        sl = v["sl"]?.bool ?? false
        today = v["today"]?.string ?? Days.today()
        papers = (v["tests"] ?? v["papers"])?.array?.map(MathsPrepRow.init) ?? []
        redo = v["redo"]?.array?.map(MathsPrepRedo.init) ?? []
        topics = v["results"]?["topics"]?.array?.map { t in
            (n: Int(t["n"]?.number ?? 0), name: t["name"]?.string ?? "", got: Int(t["got"]?.number ?? 0), of: Int(t["of"]?.number ?? 0))
        } ?? []
        weakest = v["results"]?["weakest"]?.array?.map { w in
            (code: w["code"]?.string ?? "", got: Int(w["got"]?.number ?? 0), of: Int(w["of"]?.number ?? 0))
        } ?? []
        units = v["units"]?.array?.map { u in (code: u["code"]?.string ?? "", title: u["title"]?.string ?? "") } ?? []
    }

    func unitTitle(_ code: String) -> String { units.first { $0.code == code }?.title ?? "" }
}

extension MathsPrepLibrary {
    static func pct(_ got: Int, _ of: Int) -> Int { of > 0 ? Int((Double(got) / Double(of) * 100).rounded()) : 0 }

    /// The topic (1 to 5) a unit code is in ("5.12" -> 5).
    static func topicOf(_ code: String) -> Int { Int(code.split(separator: ".").first ?? "") ?? 0 }

    /// A paper's name from its path ("…/May 2024 Paper 1.pdf" -> "May 2024 Paper 1").
    static func nameOf(_ path: String) -> String {
        let b = (path as NSString).lastPathComponent
        for ext in [".pdf", ".PDF", ".board"] where b.hasSuffix(ext) { return String(b.dropLast(ext.count)) }
        return b
    }

    static func plural(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
}
