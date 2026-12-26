import Foundation
import NexusRust

/// Study › Practice sheets, by the laptop's rules in the shared Rust core (nexus core/src/study/sheets.rs, through
/// core/ffi/src/study.rs): the pure model over a workstream's sheets folder (study/study.yaml
/// `sheets:`, else the workstream's `files/`). It takes the folder's file paths and gives sheets, filters and the names the upload
/// proposes. Nothing is renamed (nexus docs/data-format.md "Study").
///
/// A sheet is a folder named in the convention "Title — details · N copies [2025]" (details: kind, level, marks, pages, minutes, "no MS",
/// "· MS only"), holding the paper and its markscheme as files; any other file is a loose sheet, paired with its markscheme by name
/// ("Test.pdf" + "Test MS.pdf"). The folder above a sheet is its unit folder ("05 Reactivity 1 — Energetics" → R1). Each sheet gets the
/// syllabus codes it is about: from its unit folder, from codes in its names and from topic words in its title.
public enum StudySheets {
    public static let kinds = studySheetKinds()
    public static let eras: [(id: String, label: String)] = [("2025", "From 2025 syllabus"), ("pre-2025", "Before 2025 syllabus")]
    public static let sorts: [(id: String, label: String)] = [("unit", "Unit folder"), ("title", "Title"), ("marks", "Marks"), ("pages", "Pages")]

    public struct Group: Equatable, Sendable, Hashable {
        /// From the data folder ("classes/chem/files/Sheets/05 Reactivity 1 — Energetics").
        public var path: String
        public var label: String
        public var code: String?
    }

    private static func group(_ g: StudySheetGroup) -> Group { Group(path: g.path, label: g.label, code: g.code) }

    public struct File: Equatable, Sendable, Identifiable {
        public var path: String
        public var name: String
        /// paper | ms | marked
        public var role: String
        public var id: String { path }
    }

    public struct Facts: Equatable, Sendable {
        public var title = ""
        public var details: [String] = []
        public var era: String?
        public var copies = 1
        /// with | none | only (nil: not said by the name)
        public var ms: String?
        /// The name is in the convention (" — " or an [era]).
        public var meta = false
        public var marks: Int?
        public var pages: Int?
        public var minutes: Int?
        public var questions: Int?
        public var level: String?
        public var kind = "Other"
    }

    public struct Sheet: Equatable, Sendable, Identifiable {
        public var id: String
        /// The sheet folder, or (a loose sheet) its paper.
        public var path: String
        public var dir: Bool
        public var group: Group?
        public var title: String
        public var details: [String]
        public var era: String?
        public var copies: Int
        /// with | none | only
        public var ms: String
        public var meta: Bool
        public var marks: Int?
        public var pages: Int?
        public var minutes: Int?
        public var questions: Int?
        public var level: String?
        public var kind: String
        public var files: [File]
        public var codes: [String] = []
        /// How each code was found: folder | name | title | upload.
        public var codeFrom: [String: String] = [:]
        public var search = ""
        /// What the upload kept about it (study/sheets.yaml), as one text.
        public var notes = ""
    }

    public struct Model: Equatable, Sendable {
        public var sheets: [Sheet] = []
        public var groups: [Group] = []
        public init(sheets: [Sheet] = [], groups: [Group] = []) { self.sheets = sheets; self.groups = groups }
    }

    // MARK: names

    /// A number in a name ("40 mk"), as far as an Int holds it.
    private static func whole(_ x: Double?) -> Int? { x.map { Int(max(-1e15, min(1e15, $0))) } }

    /// A sheet folder's name -> its facts; `meta` is false for a name that is not in the convention (no " — " and no [era]).
    public static func parseSheetName(_ name: String) -> Facts {
        let f = studySheetName(name: name)
        return Facts(title: f.title, details: f.details, era: f.era, copies: whole(f.copies) ?? 1, ms: f.ms, meta: f.meta, marks: whole(f.marks), pages: whole(f.pages),
                     minutes: whole(f.minutes), questions: whole(f.questions), level: f.level, kind: f.kind)
    }

    /// A file inside a sheet: the paper, its markscheme, or a student's marked copy.
    public static func fileRole(_ name: String) -> String { studyFileRole(name: name) }

    /// The unit folder's name -> { code, label }: "05 Reactivity 1 — Energetics" -> R1, "Reactivity 1 — Energetics".
    public static func unitOfFolder(_ name: String) -> (code: String?, label: String) { let g = studyUnitFolder(name: name); return (g.code, g.label) }

    /// Syllabus codes written in a name: "S1.1 to S1.5.2, R2.1" -> S1.1 S1.2 S1.3 S1.4 S1.5 R2.1; "S1, R1.1" -> S1 R1.1; "S3.1.9" -> S3.1.
    public static func codesIn(_ s: String) -> [String] { studyCodesIn(text: s) }

    /// Topic words in a title -> codes (IB Chemistry, first assessment 2025). A theme code (S2, R1) stands for every unit in it.
    public static func codesFromTitle(_ title: String) -> [String] { studyCodesFromTitle(title: title) }

    /// "polymers-hl-sl-test-46marks (1).pdf" and its markscheme share a stem: no extension, no "(1)", no markscheme / questions words.
    public static func stemOf(_ name: String) -> String { studyStem(name: name) }

    // MARK: the model

    /// files: the sheets folder's file paths (any depth), all inside `root`.
    public static func build(_ files: [String], root: String) -> Model {
        let b = studySheetsBuild(files: files, root: root)
        return Model(sheets: b.sheets.map { s in
            Sheet(id: s.id, path: s.path, dir: s.dir, group: s.group.map(group), title: s.title, details: s.details, era: s.era, copies: whole(s.copies) ?? 1,
                  ms: s.ms, meta: s.meta, marks: whole(s.marks), pages: whole(s.pages), minutes: whole(s.minutes), questions: whole(s.questions), level: s.level,
                  kind: s.kind, files: s.files.map { File(path: $0.path, name: $0.name, role: $0.role) }, codes: s.codes, codeFrom: s.codeFrom, search: s.search)
        }, groups: b.groups.map(group))
    }

    private static func asked(_ sheets: [Sheet]) -> JSONValue {
        .array(sheets.map { s in
            .object([("path", .string(s.path)), ("title", .string(s.title)), ("kind", .string(s.kind)), ("level", s.level.map { .string($0) } ?? .null), ("codes", .texts(s.codes)),
                     ("codeFrom", .words(s.codeFrom)), ("search", .string(s.search)), ("files", .array(s.files.map { .words(["path": $0.path, "role": $0.role]) }))])
        })
    }
    /// The path each sheet's label is kept under in questions.yaml: its paper PDF's, else its paper's, else its first file's.
    public static func labelKeys(_ sheets: [Sheet]) -> [String] { SharedRules.upload.ask("labelKeys", ["sheets": asked(sheets)]).array?.map(\.asText) ?? [] }
    /// The sheets with the labels you gave them (questions.yaml's facts by that path): your name, kind, level and units in place of what
    /// the folder and name say, all your words found by Find.
    public static func labelled(_ sheets: [Sheet], _ labels: [String: JSONValue]) -> [Sheet] {
        let got = SharedRules.upload.ask("labels", ["sheets": asked(sheets), "labels": .object(labels.map { ($0.key, $0.value) })]).array ?? []
        guard got.count == sheets.count else { return sheets }
        return zip(sheets, got).map { s, v in
            guard v.object != nil else { return s }
            var x = s
            x.title = v.said("title"); x.kind = v.said("kind"); x.level = v["level"]?.string; x.codes = v.saidAll("codes"); x.codeFrom = v["codeFrom"]?.asWords ?? [:]; x.search = v.said("search")
            return x
        }
    }

    /// The upload's notes and confirmed units joined to the sheets (study/sheets.yaml, keyed by the sheet's path in the sheets folder), so
    /// Find and the units see them. The iPad's own: the laptop's backend shows the notes but doesn't look in them.
    public static func withIndex(_ m: Model, root: String, index: [String: SheetIndex.Entry]) -> Model {
        var out = m
        for i in out.sheets.indices {
            guard let info = index[relIn(root, out.sheets[i].path)] else { continue }
            out.sheets[i].notes = SheetIndex.notesText(info.notes)
            for c in info.units where !out.sheets[i].codes.contains(c) { out.sheets[i].codes.append(c); out.sheets[i].codeFrom[c] = "upload" }
            out.sheets[i].codes.sort(by: jsLess)
            if !out.sheets[i].notes.isEmpty { out.sheets[i].search += " " + out.sheets[i].notes.lowercased() }
        }
        return out
    }

    // MARK: units and sheets

    public static func isTheme(_ code: String) -> Bool { !code.contains(".") }

    /// The last lists asked about, in the core: a page asks for every unit of the same list, and Find at every letter. (Comparing two
    /// arrays that are the same one takes no time.)
    private final class Lists: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [(sheets: [Sheet], core: StudySheetList)] = []
        func core(_ sheets: [Sheet]) -> StudySheetList {
            lock.lock(); defer { lock.unlock() }
            if let k = kept.first(where: { $0.sheets == sheets }) { return k.core }
            let made = StudySheetList(sheets: sheets.map {
                StudySheetHead(path: $0.path, title: $0.title, kind: $0.kind, era: $0.era, ms: $0.ms, level: $0.level, codes: $0.codes, search: $0.search)
            })
            kept = [(sheets, made)] + kept.prefix(3)
            return made
        }
    }
    private static let lists = Lists()

    /// The sheets about a unit (S1.4), or with a code in a theme (S1); `extra`: sheet paths or titles units.yaml names.
    public static func sheetsFor(unit want: String, in sheets: [Sheet], extra: [String] = []) -> [Sheet] {
        if sheets.isEmpty { return [] }
        return lists.core(sheets).forUnit(code: want, extra: extra).map { sheets[Int($0)] }
    }

    public struct Filter: Equatable, Sendable, Codable {
        public var q = "", unit = "", kind = "", era = "", ms = "", level = ""
        public init(q: String = "", unit: String = "", kind: String = "", era: String = "", ms: String = "", level: String = "") {
            self.q = q; self.unit = unit; self.kind = kind; self.era = era; self.ms = ms; self.level = level
        }
        public var isEmpty: Bool { q.isEmpty && unit.isEmpty && kind.isEmpty && era.isEmpty && ms.isEmpty && level.isEmpty }
        /// How many filters other than the search are on.
        public var count: Int { [unit, kind, era, ms, level].filter { !$0.isEmpty }.count }
    }

    public static func filter(_ sheets: [Sheet], _ f: Filter) -> [Sheet] {
        if f.isEmpty || sheets.isEmpty { return sheets }
        return lists.core(sheets).filter(f: StudySheetFilter(q: f.q, unit: f.unit, kind: f.kind, era: f.era, ms: f.ms, level: f.level)).map { sheets[Int($0)] }
    }

    public static func sort(_ list: [Sheet], by: String) -> [Sheet] {
        guard by == "title" || by == "marks" || by == "pages" else { return list }
        return studySheetsSort(rows: list.map { StudySheetRow(title: $0.title, n: (by == "marks" ? $0.marks : $0.pages).map(Double.init)) }, by: by).map { list[Int($0)] }
    }

    /// One line of facts for a sheet: "HL · 40 marks · 60 min · 26 pages · 3 copies".
    public static func factsLine(_ s: Sheet) -> String {
        studySheetFacts(level: s.level, marks: s.marks.map(Double.init), questions: s.questions.map(Double.init), minutes: s.minutes.map(Double.init),
                        pages: s.pages.map(Double.init), copies: Double(s.copies))
    }
    public static func msLabel(_ ms: String) -> String { studyMsLabel(ms: ms) }

    // MARK: names for the upload (the folder's convention)

    /// Windows-safe: no < > : " / \ | ? * or control characters, no trailing dots or spaces, at most 150 characters.
    public static func safeName(_ s: String) -> String { studySafeName(text: s) }

    /// "Title — details · MS only [2025]".
    public static func sheetFolderName(title: String, details: String, ms: String, copies: Int = 1, era: String?) -> String {
        studySheetFolderName(title: title, details: details, ms: ms, copies: Double(copies), era: era ?? "")
    }

    /// A file's name in a sheet folder: its own name, made to say the role the user confirmed (the browser reads the role from the name).
    public static func fileNameFor(_ original: String, role: String) -> String { studyFileNameFor(original: original, role: role) }

    /// A folder path made of safe names; no empty, "." or ".." parts.
    public static func safePath(_ s: String) -> String { studySafePath(text: s) }
    /// A path inside the sheets folder, relative to it.
    public static func relIn(_ root: String, _ p: String) -> String { studyRelIn(root: root, path: p) }
    /// The next unit folder for a new unit, beside the numbered ones (relative to the root).
    public static func newUnitFolderName(_ groups: [Group], label: String, root: String = "") -> String {
        studyNewUnitFolder(groups: groups.map(\.path), label: label, root: root)
    }

    // MARK: helpers

    /// Accents off, lower case (the laptop's fold: NFKD, combining marks removed).
    public static func fold(_ s: String) -> String { studyFold(text: s) }
    public static func base(_ p: String) -> String { p.components(separatedBy: "/").last ?? p }
    public static func dirOf(_ p: String) -> String {
        guard let i = p.range(of: "/", options: .backwards) else { return "" }
        return String(p[..<i.lowerBound])
    }

    /// The first `n` UTF-16 units of `s` (JavaScript's slice).
    static func u16prefix(_ s: String, _ n: Int) -> String {
        let ns = s as NSString
        return n >= ns.length ? s : ns.substring(to: max(0, n))
    }
    static func u16len(_ s: String) -> Int { (s as NSString).length }

    /// JavaScript's localeCompare (the laptop's sorts by name), as a three-way result.
    public static func localeOrder(_ a: String, _ b: String) -> Int {
        switch a.compare(b, options: [], range: nil, locale: Locale(identifier: "en_US")) {
        case .orderedAscending: return -1
        case .orderedDescending: return 1
        case .orderedSame: return 0
        }
    }

    /// A stable sort (JavaScript's Array.prototype.sort is stable; Swift's sort is not promised to be).
    static func stableSorted<T>(_ a: [T], by less: (T, T) -> Bool) -> [T] {
        a.enumerated().sorted { x, y in less(x.element, y.element) || (!less(y.element, x.element) && x.offset < y.offset) }.map(\.element)
    }
}

/// A list of distinct strings in the order they were first added (JavaScript's Set).
struct OrderedSet {
    private(set) var items: [String] = []
    private var seen = Set<String>()
    mutating func add(_ s: String) { if seen.insert(s).inserted { items.append(s) } }
    func has(_ s: String) -> Bool { seen.contains(s) }
    var count: Int { items.count }
}

/// Regular expressions compiled once, with JavaScript's results (groups that took no part are nil).
enum RX {
    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ pattern: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[pattern] { return r }
        // the patterns are constants; a bad one is a programming error the tests catch
        let r = try! NSRegularExpression(pattern: pattern, options: [])
        cache[pattern] = r
        return r
    }
    private static func all(_ s: String) -> NSRange { NSRange(location: 0, length: (s as NSString).length) }

    static func groups(_ pattern: String, _ s: String) -> [String?]? {
        guard let m = re(pattern).firstMatch(in: s, options: [], range: all(s)) else { return nil }
        return pieces(m, s)
    }
    static func range(_ pattern: String, _ s: String) -> NSRange? { re(pattern).firstMatch(in: s, options: [], range: all(s))?.range }
    static func test(_ pattern: String, _ s: String) -> Bool { range(pattern, s) != nil }
    static func replace(_ pattern: String, _ s: String, _ with: String) -> String {
        re(pattern).stringByReplacingMatches(in: s, options: [], range: all(s), withTemplate: NSRegularExpression.escapedTemplate(for: with))
    }
    /// A replacement with $1-style groups in it.
    static func replaceTemplate(_ pattern: String, _ s: String, _ template: String) -> String {
        re(pattern).stringByReplacingMatches(in: s, options: [], range: all(s), withTemplate: template)
    }
    private static func pieces(_ m: NSTextCheckingResult, _ s: String) -> [String?] {
        let ns = s as NSString
        return (0..<m.numberOfRanges).map { i in let r = m.range(at: i); return r.location == NSNotFound ? nil : ns.substring(with: r) }
    }
}
