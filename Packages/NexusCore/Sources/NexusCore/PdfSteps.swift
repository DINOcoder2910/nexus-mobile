import Foundation

/// Same steps on many PDFs (the laptop's steprun.ts, Acrobat's Action Wizard): a list of Nexus PDF's own tools, each set once, run over
/// PDFs one after another. Here: the steps, what is wrong with a list, the lists kept, and the run itself; the work of each step is the
/// app's (`PdfStepWork`). The originals are only read. Each PDF stands alone, so one that is locked, damaged or signed is told with
/// its reason and the rest go on.
public struct PdfStep: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case clean, ocr, turn, flatten, header, numbers, bates, watermark, scrub, compress, combine, archive, protect, export

        public var title: String {
            switch self {
            case .clean: return "Straighten and clean"
            case .ocr: return "Recognise text"
            case .turn: return "Turn pages"
            case .flatten: return "Flatten"
            case .header: return "Header and footer"
            case .numbers: return "Page numbers"
            case .bates: return "Bates numbers"
            case .watermark: return "Watermark"
            case .scrub: return "Remove hidden information"
            case .compress: return "Make smaller"
            case .combine: return "Combine into one PDF"
            case .archive: return "Archive copy (PDF/A)"
            case .protect: return "Password"
            case .export: return "Export"
            }
        }
        public var sub: String {
            switch self {
            case .clean: return "Scans made level and white"
            case .ocr: return "Scanned pages can be searched"
            case .turn: return "Every page the same way"
            case .flatten: return "Marks and form answers become part of the page"
            case .header: return "Words at the top or bottom"
            case .bates: return "They run on from one PDF to the next"
            case .watermark: return "Words across the pages"
            case .scrub: return "Hidden layers, author and app details, attachments"
            case .combine: return "In the order listed; steps after it are for the one PDF"
            case .archive: return "Looks the same in many years"
            case .numbers, .compress, .protect, .export: return ""
            }
        }
        public var icon: String {
            switch self {
            case .clean: return "wand.and.rays"
            case .ocr: return "text.viewfinder"
            case .turn: return "rotate.right"
            case .flatten: return "square.stack.3d.down.forward"
            case .header: return "rectangle.topthird.inset.filled"
            case .numbers: return "number"
            case .bates: return "number.square"
            case .watermark: return "drop"
            case .scrub: return "eye.slash"
            case .compress: return "archivebox"
            case .combine: return "doc.on.doc"
            case .archive: return "building.columns"
            case .protect: return "lock"
            case .export: return "square.and.arrow.down"
            }
        }
        /// a step whose words and look are set on a page of their own
        public var hasLook: Bool { self == .header || self == .numbers || self == .bates || self == .watermark }
    }

    /// how its words look: a header, numbers, Bates numbers (`text` by place: tl tc tr bl bc br) or a watermark (`words`)
    public struct Look: Codable, Hashable, Sendable {
        public var text: [String: String] = [:]
        public var words = ""
        public var family = "sans"
        public var size = 10.0
        public var ink = "#111111"
        public var margin = 28.0
        public var first = 1
        public var prefix = "NX"
        public var start = 1
        public var digits = 6
        public var suffix = ""
        /// in per cent
        public var opacity = 30.0
        public var angle = 45.0
        public var behind = false
        /// which pages ("1-3, 6"), all when empty
        public var pages = ""
        public init() {}

        public func bates(_ n: Int) -> String {
            let s = String(n)
            return prefix + String(repeating: "0", count: max(0, digits - s.count)) + s + suffix
        }
        public var usesBates: Bool { text.values.contains { $0.contains("{bates}") } }
    }

    public var id: UUID
    public var kind: Kind
    public var straighten = true, whiten = true, specks = true, trim = false
    /// 90, 180 or 270, to the right
    public var by = 90
    public var look = Look()
    /// what Export makes (the app's PdfTExport)
    public var to = "word"

    public init(_ kind: Kind) {
        id = UUID()
        self.kind = kind
        switch kind {
        case .numbers: look.text = ["bc": "Page {n} of {total}"]
        case .bates: look.text = ["br": "{bates}"]
        case .watermark:
            look.words = "DRAFT"
            look.size = 72
            look.ink = "#c62828"
        default: break
        }
    }

    /// what it is set to, in a few words
    public var saying: String {
        let pages = look.pages.isEmpty ? "" : ", pages \(look.pages)"
        switch kind {
        case .header, .numbers, .bates:
            let order = ["tl", "tc", "tr", "bl", "bc", "br"]
            let t = order.compactMap { look.text[$0] }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")
            let words = t.replacingOccurrences(of: "{bates}", with: look.bates(look.start)).replacingOccurrences(of: "{n}", with: String(look.first))
                .replacingOccurrences(of: "{total}", with: "9").replacingOccurrences(of: "{date}", with: "the date").replacingOccurrences(of: "{file}", with: "the file’s name")
            return (words.isEmpty ? "No words yet" : words) + pages
        case .watermark: return (look.words.isEmpty ? "No words yet" : look.words) + pages
        default: return kind.sub
        }
    }
}

/// The two passwords of a password step: typed each time, never in a list.
public struct PdfStepSecret: Equatable, Sendable {
    public var open = ""
    public var again = ""
    public init(open: String = "", again: String = "") {
        self.open = open
        self.again = again
    }
}

public struct PdfStepList: Codable, Equatable, Sendable {
    public var name: String
    public var steps: [PdfStep]
    public init(name: String = "", steps: [PdfStep] = []) {
        self.name = name
        self.steps = steps
    }

    /// the same with steps of their own, so a password typed for one never goes with another
    public func fresh() -> PdfStepList {
        PdfStepList(name: name, steps: steps.map { s in
            var n = s
            n.id = UUID()
            return n
        })
    }

    public static let ready: [(name: String, kinds: [PdfStep.Kind])] = [
        ("Scans to searchable PDFs", [.clean, .ocr, .compress]),
        ("Ready to hand in", [.flatten, .numbers, .compress]),
        ("Safe to send out", [.flatten, .scrub, .protect]),
        ("One numbered bundle", [.flatten, .combine, .bates]),
    ]

    // MARK: lists kept

    /// the lists written down; one this Nexus can't read is left out
    public static func read(_ data: Data?) -> [PdfStepList] {
        struct Maybe: Decodable {
            let list: PdfStepList?
            init(from d: Decoder) throws { list = try? PdfStepList(from: d) }
        }
        guard let data, let all = try? JSONDecoder().decode([Maybe].self, from: data) else { return [] }
        return all.compactMap(\.list).filter { !$0.name.isEmpty }
    }
    public static func write(_ lists: [PdfStepList]) -> Data? { try? JSONEncoder().encode(lists) }

    /// `lists` with this one first, in the place of any of the same name
    public func kept(in lists: [PdfStepList]) -> [PdfStepList] { [self] + lists.filter { $0.name != name } }

    // MARK: what is wrong with a list

    /// each step's trouble, by its id: what has to be put right before it can run
    public func troubles(_ secrets: [UUID: PdfStepSecret] = [:]) -> [UUID: String] {
        var out: [UUID: String] = [:]
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }
        for (i, s) in steps.enumerated() {
            let after = steps.dropFirst(i + 1)
            switch s.kind {
            case .protect:
                let p = secrets[s.id] ?? PdfStepSecret()
                if !after.isEmpty { out[s.id] = "Put this last: nothing after it can open the PDF" }
                else if p.open != p.again { out[s.id] = "The two passwords aren’t the same" }
                else if p.open.isEmpty { out[s.id] = "Type a password" }
            case .archive:
                if after.contains(where: { $0.kind != .export }) { out[s.id] = "Put this last: a step after it would undo it" }
            case .combine:
                if steps.prefix(i).contains(where: { $0.kind == .combine }) { out[s.id] = "They are one PDF already" }
            case .header:
                if s.look.text.values.allSatisfy(blank) { out[s.id] = "Write its words" }
            case .watermark:
                if blank(s.look.words) { out[s.id] = "Write its words" }
            case .clean:
                if !(s.straighten || s.whiten || s.specks || s.trim) { out[s.id] = "Pick what to clean" }
            default: break
            }
        }
        return out
    }

    /// the first thing in the way of running it on `files` PDFs; nil when it can run
    public func why(files: Int, _ secrets: [UUID: PdfStepSecret] = [:]) -> String? {
        if files == 0 { return "Add some PDFs" }
        if steps.isEmpty { return "Add a step" }
        let bad = troubles(secrets)
        return steps.compactMap { bad[$0.id] }.first
    }
}

// MARK: the run

public struct PdfStepRow: Equatable, Sendable {
    public enum State: String, Sendable { case waiting, going, done, skipped, failed }
    public var name: String
    public var state = State.waiting
    public var note = ""
    /// the files it made
    public var out: [String] = []
    public init(name: String) { self.name = name }
}

public enum PdfStepOpened: Sendable {
    case pdf(Data)
    /// left out, and why
    case skip(String)
}

/// a step was stopped part way
public struct PdfStepStopped: Error { public init() {} }

public struct PdfStepFailure: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// What a step made of a PDF: the PDF, what to say of it, the files it wrote, and how many numbers it used up (Bates).
public struct PdfStepMade: Sendable {
    public var data: Data
    public var said: String?
    public var files: [String]
    public var numbered: Int
    public init(_ data: Data, said: String? = nil, files: [String] = [], numbered: Int = 0) {
        self.data = data
        self.said = said
        self.files = files
        self.numbered = numbered
    }
}

/// The app's half: the PDFs and the tools.
@MainActor public protocol PdfStepWork {
    /// file `i` read; `changes`: the steps would change it (a signed one is then left out)
    func open(_ i: Int, changes: Bool) async throws -> PdfStepOpened
    /// `bates`: the number a Bates step goes on from; `name`: the file's
    func apply(_ s: PdfStep, to data: Data, name: String, bates: Int, note: @escaping @MainActor (String) -> Void) async throws -> PdfStepMade
    func join(_ parts: [Data]) async throws -> Data
    /// written as a new file under a free name; the name it got
    func write(_ data: Data, name: String) throws -> String
}

@MainActor public enum PdfStepRun {
    /// Run the list; `tell` gets every row each time one changes.
    public static func run(_ list: PdfStepList, files: [String], work: PdfStepWork, stopped: @escaping @MainActor () -> Bool,
                           tell: @escaping @MainActor ([PdfStepRow]) -> Void) async -> [PdfStepRow] {
        let r = Runner(list, files, work, stopped, tell)
        await r.all()
        return r.rows
    }

    @MainActor private final class Runner {
        enum End { case write, part, none }
        let list: PdfStepList, files: [String], work: PdfStepWork
        let stopped: @MainActor () -> Bool, tell: @MainActor ([PdfStepRow]) -> Void
        var rows: [PdfStepRow]
        var parts: [Data] = []
        /// where each Bates step goes on from
        var bates: [UUID: Int] = [:]

        init(_ list: PdfStepList, _ files: [String], _ work: PdfStepWork, _ stopped: @escaping @MainActor () -> Bool, _ tell: @escaping @MainActor ([PdfStepRow]) -> Void) {
            self.list = list
            self.files = files
            self.work = work
            self.stopped = stopped
            self.tell = tell
            rows = files.map { PdfStepRow(name: $0) }
        }

        func set(_ i: Int, _ change: (inout PdfStepRow) -> Void) {
            var r = rows[i]
            change(&r)
            rows[i] = r
            tell(rows)
        }

        func all() async {
            func writes(_ l: [PdfStep]) -> Bool { l.contains { $0.kind != .export } }
            let at = list.steps.firstIndex { $0.kind == .combine }
            let each = at.map { Array(list.steps.prefix($0)) } ?? list.steps
            let whole = at.map { Array(list.steps.dropFirst($0 + 1)) } ?? []
            let changes = writes(list.steps)
            for (i, f) in files.enumerated() {
                await one(i, each, f, at != nil ? .part : writes(each) ? .write : .none) { try await self.work.open(i, changes: changes) }
            }
            guard at != nil else { return }
            rows.append(PdfStepRow(name: (list.name.isEmpty ? "Combined" : PdfNames.clean(list.name)) + ".pdf"))
            let i = rows.count - 1
            guard !parts.isEmpty else {
                set(i) { $0.state = .failed; $0.note = "None of the PDFs could be put in it" }
                return
            }
            await one(i, whole, rows[i].name, .write) { .pdf(try await self.work.join(self.parts)) }
            if rows[i].state == .done {
                let n = "\(parts.count) of \(files.count) PDFs in one"
                set(i) { r in
                    let was = r.note
                    r.note = was.isEmpty ? n : n + ", " + was
                }
            }
        }

        private func one(_ i: Int, _ steps: [PdfStep], _ name: String, _ end: End, _ start: @MainActor () async throws -> PdfStepOpened) async {
            if stopped() {
                set(i) { $0.state = .skipped; $0.note = "Stopped before it" }
                return
            }
            set(i) { $0.state = .going; $0.note = "Opening it…" }
            var now = "", made: [String] = [], said: [String] = []
            // (Bates numbers move on only when a PDF is finished, so one that fails leaves no gap)
            var numbers = bates
            do {
                var data: Data
                switch try await start() {
                case .skip(let why):
                    set(i) { $0.state = .skipped; $0.note = why }
                    return
                case .pdf(let d): data = d
                }
                for s in steps {
                    if stopped() { throw PdfStepStopped() }
                    now = s.kind.title
                    set(i) { $0.note = now + "…" }
                    let from = numbers[s.id] ?? s.look.start
                    let r = try await work.apply(s, to: data, name: name, bates: from) { t in
                        // (a note can come late, after its PDF is finished)
                        if self.rows[i].state == .going { self.set(i) { $0.note = t } }
                    }
                    data = r.data
                    made += r.files
                    if let t = r.said { said.append(t) }
                    if r.numbered > 0 {
                        said.append("\(s.look.bates(from)) to \(s.look.bates(from + r.numbered - 1))")
                        numbers[s.id] = from + r.numbered
                    }
                }
                now = ""
                if end == .part { parts.append(data) }
                if end == .write { made.insert(try work.write(data, name: name), at: 0) }
                bates = numbers
                set(i) { $0.state = .done; $0.note = said.joined(separator: ", "); $0.out = made }
            } catch is PdfStepStopped {
                set(i) { $0.state = .skipped; $0.note = "Stopped before it was finished"; $0.out = made }
            } catch {
                let why = (now.isEmpty ? "" : now + ": ") + error.localizedDescription
                set(i) { $0.state = .failed; $0.note = why; $0.out = made }
            }
        }
    }

    /// "2 done, 1 didn’t work, 1 left out. Your own PDFs are as they were."
    public static func sum(_ rows: [PdfStepRow]) -> String {
        func n(_ s: PdfStepRow.State) -> Int { rows.filter { $0.state == s }.count }
        var out = ["\(n(.done)) done"]
        if n(.failed) > 0 { out.append("\(n(.failed)) didn’t work") }
        if n(.skipped) > 0 { out.append("\(n(.skipped)) left out") }
        return out.joined(separator: ", ") + ". Your own PDFs are as they were."
    }
}
