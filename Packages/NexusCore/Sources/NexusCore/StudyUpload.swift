import Foundation

/// Study › Upload a sheet, the pure half. The laptop's own rules (SharedRules.upload: nexus desktop/backend/src/upload.rs) say what Claude
/// is told about the folder and the convention, read its answer into a proposal, say where the confirmed file goes (cut to fit a Windows
/// path, since the laptop opens the same folder), find copies (the same name, much of the same text) and write study/sheets.yaml.
/// Swift's own is what only this app does: it sends Claude a digest and pictures of pages where the laptop sends the file, so here is
/// when a PDF's text is too thin (a scan), which pages OCR reads first, the digest, a free keyword hint, which folders are listed in full
/// and how the parts of the question go together. The reading itself (PDFKit, Vision) is the app's.
public enum StudyUpload {
    public typealias Model = StudySheets.Model

    static let rules = SharedRules.upload
    /// the sheets folder as the rules take it: its files' paths
    private static func folder(_ m: Model?, _ root: String, _ more: [(String, JSONValue)] = []) -> JSONValue {
        .object([("root", .string(root)), ("files", .texts((m?.sheets ?? []).flatMap { $0.files.map(\.path) }))] + more)
    }
    private static func ask(_ what: String, _ args: JSONValue) -> JSONValue { (try? rules.attempt(what, args)) ?? .null }

    // MARK: what Claude is told about the folder

    /// Each unit folder with its sheet folders, and the loose files. `focus` (folder paths inside the sheets folder): only those are
    /// listed sheet by sheet; every other folder is its name and how many sheets it holds.
    public static func folderSummary(_ model: Model, root: String, focus: [String]? = nil) -> String {
        ask("summary", folder(model, root, focus.map { [("only", .texts($0))] } ?? [])).string ?? ""
    }

    // MARK: where the file goes

    public struct Placement: Equatable, Sendable {
        public var unitFolder: String
        public var existingSheet: String?
        public var title: String
        public var details: String
        public var ms: String
        public var era: String?
        public var fileName: String
        public init(unitFolder: String, existingSheet: String? = nil, title: String, details: String, ms: String, era: String?, fileName: String) {
            self.unitFolder = unitFolder; self.existingSheet = existingSheet; self.title = title; self.details = details; self.ms = ms; self.era = era; self.fileName = fileName
        }
    }

    /// The laptop's data folder path is "C:\Users\…\nexus-data" (about 41 characters): the room a path inside it has under Windows' 260.
    public static let pathRoom = 208

    /// <root>/<unit folder>/<sheet folder>/<file name>, at most `max` characters (nil: no limit). A new sheet folder gives up its details
    /// first and keeps its [era], then the file name its end (never its extension). An existing folder is kept.
    public static func targetPath(root: String, _ p: Placement, max: Int? = nil) -> String {
        let form = JSONValue.words(["unitFolder": p.unitFolder, "existing": p.existingSheet ?? "", "title": p.title, "details": p.details, "ms": p.ms, "era": p.era ?? "", "fileName": p.fileName])
        return ask("target", .object([("root", .string(root)), ("form", form), ("max", max.map { .int($0) } ?? .null)])).string ?? ""
    }

    // MARK: duplicates the app can see for itself

    /// Files of the same name (stem: no markscheme words, no "(1)", no extension), in any sheet.
    public static func sameNameFiles(_ model: Model, _ fileName: String) -> [String] {
        ask("sameName", folder(model, "", [("name", .string(fileName))])).array?.map(\.asText) ?? []
    }

    /// How much of the text another file has, in percent, when it is likely the same sheet; nil when it isn't, or there is too little to compare.
    public static func nearCopy(_ mine: String, _ theirs: String) -> Int? { rules.ask("near", ["mine": .string(mine), "theirs": .string(theirs)]).number.map { Int($0) } }

    /// The files worth comparing text with: the same name, what Claude named, and the unit folder's of the same role; at most 16.
    public static func compareCandidates(_ model: Model, root: String, proposal: Proposal?, fileName: String) -> [String] {
        let p = proposal.map { p -> JSONValue in
            .object([("unitFolder", .string(p.unitFolder)), ("role", .string(p.role)), ("duplicates", .array(p.duplicates.map { .words(["path": $0.path]) }))])
        }
        return ask("compare", folder(model, root, [("name", .string(fileName)), ("proposal", p ?? .null)])).array?.map(\.asText) ?? []
    }

    // MARK: reading a PDF

    public static let digestMax = 8000
    /// Letters on a page below which it is a scan (a short typed page, a markscheme's last line, is still text).
    public static let pageThin = 25

    static func letters(_ s: String) -> Int { s.unicodeScalars.filter { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }.count }

    /// A text layer with almost nothing on it: a scan, or a PDF of images.
    public static func isThin(_ pages: [String]) -> Bool {
        let n = pages.count
        if n == 0 { return true }
        let total = pages.reduce(0) { $0 + letters($1) }
        return total < 120 || Double(total) / Double(min(n, 6)) < 60 && pages.prefix(3).allSatisfy { letters($0) < 150 }
    }
    /// The pages (1-based) with almost no text, which OCR reads (a PDF can mix typed pages and scans); at most `max`.
    public static func thinPages(_ pages: [String], max: Int = Int.max) -> [Int] {
        Array(pages.enumerated().filter { letters($0.element) < pageThin }.map { $0.offset + 1 }.prefix(max))
    }
    /// The ones read before Claude is asked: among the first `k` pages and the last, those that need it.
    public static func ocrFirst(_ need: [Int], pages n: Int, k: Int = 3) -> [Int] {
        var want = Set<Int>([n])
        if min(k, n) >= 1 { for i in 1...min(k, n) { want.insert(i) } }
        return need.filter { want.contains($0) }
    }

    /// A line worth keeping from the middle of a paper: a section or paper header, a question's start, marks or time.
    static let key = #"(?i)^\s*(section\s+[a-z0-9]\b|paper\s+[1-3]\b|part\s+[a-z0-9]\b|topic\s+[0-9]|unit\s+[0-9]|mark ?scheme|markscheme|answers?\b|structure\s+[0-9]|reactivity\s+[0-9]|[SR][1-3]\.[0-9])|^\s*(?:q(?:uestion)?\.?\s*)?[0-9]{1,2}\s*[.)]\s|^\s*[0-9]{1,2}\s*\(\s*[a-z]\s*\)|^\s*\(\s*[a-z]\s*\)\s|\[\s*[0-9]+\s*(?:marks?|mk)?\s*\]|\(\s*[0-9]+\s*marks?\s*\)|\b[0-9]+\s*(?:minutes|mins?|marks)\b|\btotal\b.*\bmarks?\b"#
    static func tidy(_ s: String) -> String { RX.replace(#"\n{3,}"#, RX.replace("[ \\t]+", s, " "), "\n\n").trimmed }
    static func cut(_ s: String, _ n: Int) -> String {
        StudySheets.u16len(s) > n ? RX.replace(#"\s+\S*$"#, StudySheets.u16prefix(s, n), "") + " …" : s
    }
    public static func keyLines(_ text: String, max: Int = 40) -> [String] {
        var out: [String] = []
        for l in text.components(separatedBy: "\n") {
            let t = l.trimmed
            if !t.isEmpty && RX.test(key, t) { out.append(cut(t, 110)) }
            if out.count >= max { break }
        }
        return out
    }

    /// The digest Claude gets: pages 1-2 and the last in full, and from every other page its headers, question starts and marks.
    public static func digest(_ pages: [String], cap: Int = digestMax) -> String {
        let n = pages.count
        if n == 0 { return "" }
        let full = { (i: Int, m: Int) in "--- page \(i + 1) ---\n" + cut(tidy(pages[i]), m) }
        let head = [full(0, 2600)] + (n > 1 ? [full(1, 2000)] : [])
        let tail = n > 2 ? [full(n - 1, 1600)] : []
        var mids: [(i: Int, k: [String])] = []
        if n > 3 { for i in 2..<(n - 1) { let k = keyLines(pages[i]); if !k.isEmpty { mids.append((i, k)) } } }
        var room = cap - StudySheets.u16len((head + tail).joined(separator: "\n")) - 40
        let per = mids.isEmpty ? 0 : Swift.max(120, Int((Double(room) / Double(mids.count)).rounded(.down)))
        var mid: [String] = []
        for m in mids {
            if room < 80 { mid.append("--- pages \(m.i + 1)-\(n - 1): not shown (too long) ---"); break }
            var s = "--- page \(m.i + 1) (headers, questions, marks) ---"
            for l in m.k {
                if StudySheets.u16len(s) + StudySheets.u16len(l) + 1 > per { break }
                s += "\n" + l
            }
            mid.append(s)
            room -= StudySheets.u16len(s) + 1
        }
        return StudySheets.u16prefix((head + mid + tail).joined(separator: "\n"), cap)
    }

    /// A free local pointer: the IB codes written in the sheet and the topics its words name, most frequent first.
    public static func keywordCounts(_ pages: [String]) -> [(code: String, n: Int)] {
        var count: [(code: String, n: Int)] = []
        for p in pages {
            var seen = OrderedSet()
            for c in StudySheets.codesIn(p) + StudySheets.codesFromTitle(p) { seen.add(c) }
            for c in seen.items { if let i = count.firstIndex(where: { $0.code == c }) { count[i].n += 1 } else { count.append((c, 1)) } }
        }
        return StudySheets.stableSorted(count) { a, b in a.n != b.n ? a.n > b.n : StudySheets.localeOrder(a.code, b.code) < 0 }
    }
    public static func keywordHint(_ pages: [String]) -> String {
        keywordCounts(pages).prefix(8).map { "\($0.code) ×\($0.n)" }.joined(separator: ", ")
    }

    static func covers(_ g: StudySheets.Group, _ c: String) -> Bool {
        guard let code = g.code else { return false }
        return c == code || c.hasPrefix(code + ".") || code.hasPrefix(c + ".")
    }
    /// The folders Claude sees sheet by sheet: the unit folders of the `n` codes the keyword count scores highest, and Multi-Topic Papers.
    public static func focusFolders(_ model: Model, root: String, pages: [String], n: Int = 3) -> [String] {
        var out: [String] = []
        let coded = model.groups.filter { $0.code != nil }
        for (c, _) in keywordCounts(pages) {
            if let g = StudySheets.stableSorted(coded.filter({ covers($0, c) })) { ($0.code ?? "").count > ($1.code ?? "").count }.first,
               !out.contains(StudySheets.relIn(root, g.path)) { out.append(StudySheets.relIn(root, g.path)) }
            if out.count >= n { break }
        }
        if let multi = model.groups.first(where: { RX.test("(?i)multi", $0.label) }) { out.append(StudySheets.relIn(root, multi.path)) }
        return out
    }

    // MARK: the question

    /// The laptop's words: who Claude is, the convention with the syllabus units, what the student said, and the form of the answer.
    private static func parts(units: String = "", note: String = "") -> JSONValue { rules.ask("prompt", ["units": .string(units), "note": .string(note)]) }
    public static let system = parts().said("system")

    /// how: text | ocr | images; images: the page numbers whose pictures come with it.
    public static func readPrompt(fileName: String, text: String, hint: String, summary: String, units: String, how: String = "text", pages: Int = 0, images: [Int] = [], note: String = "") -> String {
        let read = how == "ocr" ? "This is (at least partly) a scan: the text of its scanned pages was read by OCR, so expect misread characters."
            : how == "images" ? "This is a scan with little or no readable text." : "The text below is the PDF's own text."
        let pics = images.isEmpty ? "" : " Pictures of page\(images.count > 1 ? "s" : "") \(images.map(String.init).joined(separator: ", ")) come with this message."
        let words = parts(units: units, note: note)
        let lines = [
            words.said("head"),
            "",
            "The sheets folder now (the folders most likely for this sheet are listed in full, the others by name only; if you need another folder's sheets to decide, say unsure and name the folder):",
            summary,
            "",
            "The new file's name: \(fileName)",
            "Pages: \(pages > 0 ? String(pages) : "unknown"). \(read)\(pics)" + words.said("note"),
            hint.isEmpty ? "" : "A local keyword count (a pointer only, it can be wrong): \(hint)",
            !text.isEmpty ? (!note.isEmpty ? "The start of the file:\n\"\"\"\n\(text)\n\"\"\"" : "The file as a digest (pages 1-2 and the last in full; from every other page its section headers, question starts and marks):\n\"\"\"\n\(text)\n\"\"\"") : "No text could be read from it.",
        ]
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What the answer has to look like, last in the question.
    public static func answerFormat() -> String { parts().said("form") }

    // MARK: the answer

    public struct Section: Equatable, Sendable {
        public var name: String; public var codes: [String]
        public init(name: String, codes: [String]) { self.name = name; self.codes = codes }
    }
    public struct Duplicate: Equatable, Sendable {
        public var path: String; public var why: String
        public init(path: String, why: String) { self.path = path; self.why = why }
    }

    /// What the form shows: Claude's answer read and checked against the folder.
    public struct Proposal: Equatable, Sendable {
        public var summary = ""
        /// paper | ms | marked
        public var role = "paper"
        public var unitFolder = ""
        public var unitIsNew = false
        public var multi = false
        public var existingSheet: String?
        public var title = ""
        public var details = ""
        public var era: String?
        /// with | none | only
        public var ms = "with"
        public var codes: [String] = []
        public var sections: [Section] = []
        public var fileName = ""
        public var duplicates: [Duplicate] = []
        public var kind = "other"
        public var level = ""
        public var marks: Int?
        public var minutes: Int?
        public var pages: Int?
        public var notes = ""
        public var unsure = false
        public var reason = ""
        public init() {}
    }

    public enum Answer: Equatable, Sendable {
        case ok(Proposal)
        case failed(String)
    }

    /// Claude's answer (the JSON in its reply) -> the proposal the form shows.
    public static func readAnswer(_ o: JSONValue?, fileName: String, model: Model?, root: String) -> Answer {
        let v: JSONValue
        do { v = try rules.attempt("answer", folder(model, root, [("answer", o ?? .null), ("name", .string(fileName))])) } catch { return .failed("\(error)") }
        var p = Proposal()
        p.summary = v.said("summary"); p.role = v.said("role"); p.unitFolder = v.said("unitFolder"); p.unitIsNew = v["unitIsNew"]?.bool ?? false; p.multi = v["multi"]?.bool ?? false
        p.existingSheet = v["existingSheet"]?.string; p.title = v.said("title"); p.details = v.said("details"); p.era = v["era"]?.string; p.ms = v.said("ms")
        p.codes = v.saidAll("codes"); p.sections = v.rows("sections").map { Section(name: $0.said("name"), codes: $0.saidAll("codes")) }
        p.fileName = v.said("fileName"); p.duplicates = v.rows("duplicates").map { Duplicate(path: $0.said("path"), why: $0.said("why")) }
        p.kind = v.said("kind"); p.level = v.said("level"); p.marks = v.int("marks"); p.minutes = v.int("minutes"); p.pages = v.int("pages")
        p.notes = v.said("notes"); p.unsure = v["unsure"]?.bool ?? false; p.reason = v.said("reason")
        return .ok(p)
    }

    /// A reply's fenced or bare JSON object.
    public static func answerFromText(_ text: String) -> JSONValue? {
        let v = rules.ask("jsonIn", ["text": .string(text)])
        return v == .null ? nil : v
    }

    // MARK: pictures of pages

    /// The pictures for one call (each call stands alone): pages 1, 2 and the last always, and `extra` pages Claude has not seen yet.
    /// [] when extra pages are asked for and there are none left.
    public static func picturePages(_ n: Int, sent: [Int] = [], extra: Int = 0) -> [Int] {
        var base: [Int] = []
        for p in [1, 2, n] where p >= 1 && p <= n && !base.contains(p) { base.append(p) }
        let more = n < 1 ? [] : Array((1...n).filter { !base.contains($0) && !sent.contains($0) }.prefix(extra))
        if extra > 0 && more.isEmpty && base.allSatisfy({ sent.contains($0) }) { return [] }
        return (base + more).sorted()
    }
    public static func nextImagePages(_ n: Int, sent: [Int] = [], k: Int = 3) -> [Int] {
        var order: [Int] = []
        for p in [1, 2, n] + (n < 1 ? [] : Array(1...n)) where p >= 1 && p <= n && !order.contains(p) { order.append(p) }
        return Array(order.filter { !sent.contains($0) }.prefix(k))
    }
}

/// study/sheets.yaml: what the user confirmed about a filed sheet (its notes by file, its units), keyed by its path in the sheets folder.
public enum SheetIndex {
    public struct Entry: Equatable, Sendable {
        /// file name -> note ("" for a note of no file in particular).
        public var notes: [(String, String)]
        public var units: [String]
        public var filed: String
        public init(notes: [(String, String)] = [], units: [String] = [], filed: String = "") { self.notes = notes; self.units = units; self.filed = filed }
        public static func == (a: Entry, b: Entry) -> Bool { a.units == b.units && a.filed == b.filed && a.notes.map { $0.0 + "\u{0}" + $0.1 } == b.notes.map { $0.0 + "\u{0}" + $0.1 } }
    }

    private static func entry(_ v: JSONValue) -> Entry { Entry(notes: (v["notes"]?.object ?? []).map { ($0.0, $0.1.asText) }, units: v.saidAll("units"), filed: v.said("filed")) }
    private static func json(_ e: Entry) -> JSONValue {
        .object([("notes", .object(e.notes.map { ($0.0, .string($0.1)) })), ("units", .texts(e.units)), ("filed", .string(e.filed))])
    }

    /// nil when the file is there but does not parse (the caller keeps it aside before writing); [:] for no file.
    public static func parseStrict(_ text: String?) -> [String: Entry]? {
        guard let v = try? StudyUpload.rules.attempt("index", .object([("text", .string(text ?? ""))])) else { return nil }
        return Dictionary((v.object ?? []).map { ($0.0, entry($0.1)) }, uniquingKeysWith: { $1 })
    }
    public static func parse(_ text: String?) -> [String: Entry] { parseStrict(text) ?? [:] }

    public static func serialize(_ idx: [String: Entry]) -> String {
        StudyUpload.rules.text("indexText", ["index": .object(idx.map { ($0.key, json($0.value)) })])
    }

    /// One more file filed into a sheet: its note joins the others under its own name; the day the sheet was first filed stays.
    public static func merge(_ prev: Entry?, file: String, notes: String, units: [String], filed: String) -> Entry {
        entry(StudyUpload.rules.ask("indexEntry", ["before": prev.map(json) ?? .null, "file": .string(file), "notes": .string(notes), "units": .texts(units), "filed": .string(filed)]))
    }

    /// The notes as one text for the sheet's row: "paper.pdf: …" per file when there are two or more.
    public static func notesText(_ notes: [(String, String)]) -> String {
        let e = notes.filter { !$0.1.isEmpty }
        return e.count == 1 ? e[0].1 : e.map { $0.0.isEmpty ? $0.1 : "\($0.0): \($0.1)" }.joined(separator: "\n")
    }
}
