import SwiftUI
import NexusCore

/// A practice sheet's label: what it is in his words (his Dec 11 feedback from the iPad on the Chemistry HL sheets, "lemme be able to
/// clarify what they are and edit if needed"). Its name, kind, units, who it's from and a line on it, kept with the paper's facts in
/// the subject's study/questions.yaml (nexus bank.rs `bankPaperFacts`: title, sheetKind, units, source, what), read through the
/// laptop's backend (`bankSheetLabels`) and laid over the sheets this app reads itself, as the laptop's study.rs `label_sheet` does.
enum SheetLabels {
    struct Label: Equatable {
        var title: String?
        var kind: String?
        var what: String?
        var units: [String] = []
        var from: [String] = []
        var level: String?
        /// The name, kind, line or units are yours (who it's from is the bank's About too).
        var isSet: Bool { title != nil || kind != nil || what != nil || !units.isEmpty }

        init() {}
        init(_ v: JSONValue) {
            title = v["title"]?.string.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            kind = v["sheetKind"]?.string
            what = v["what"]?.string
            units = v["units"]?.array?.compactMap(\.string) ?? []
            from = v["source"]?.array?.compactMap(\.string) ?? v["source"]?.string.map { [$0] } ?? []
            level = v["level"]?.string
        }
    }

    struct Unit: Equatable, Hashable {
        let code: String
        let title: String
    }

    /// A subject's labels by paper path, with what a label can be.
    struct Book: Equatable {
        var labels: [String: Label] = [:]
        var kinds: [String] = []
        var tags: [String] = []
        var units: [Unit] = []
        /// The backend answered (an older core without `bankSheetLabels` doesn't: no label button then).
        var ready = false
    }

    /// A sheet's kind (core KINDS, or one picked: bank.rs LABEL_KINDS) in plain words, as the laptop's KIND_WORD.
    static let kindWords: [String: String] = [
        "Test": "Test (timed, marked)", "Mock exam": "Mock exam (a full practice exam)", "MCQ": "Multiple choice only", "Paper 2": "Long answers (Paper 2 style)",
        "Data-based": "Data-based questions", "Worksheet": "Worksheet (practice, not timed)", "Question bank": "Big set of questions",
        "Worked examples": "Worked examples (answers shown)", "Past paper": "Past paper (IB)", "Markscheme": "Markscheme", "Notes": "Notes (not questions)", "Other": "Other",
    ]
    static func word(_ kind: String) -> String { kindWords[kind] ?? kind }

    /// The path a sheet's label is kept under: its paper PDF's, else its paper's, else its first file's (study.rs `label_key`).
    static func paper(of s: StudySheets.Sheet) -> String {
        (s.files.first { $0.role == "paper" && $0.path.lowercased().hasSuffix(".pdf") } ?? s.files.first { $0.role == "paper" } ?? s.files.first)?.path ?? s.path
    }

    /// The sheets with their labels: your name, kind, level and units in place of what the folder and name say, your line and who
    /// it's from before the upload's notes, all found by Find.
    static func apply(_ sheets: [StudySheets.Sheet], _ book: Book) -> [StudySheets.Sheet] {
        guard !book.labels.isEmpty else { return sheets }
        return sheets.map { s in
            guard let l = book.labels[paper(of: s)] else { return s }
            var x = s
            if let t = l.title { x.title = t }
            if let k = l.kind { x.kind = k }
            if let v = l.level { x.level = v }
            if !l.units.isEmpty { x.codes = l.units; x.codeFrom = Dictionary(l.units.map { ($0, "label") }, uniquingKeysWith: { a, _ in a }) }
            let line = Self.line(l)
            if !line.isEmpty { x.notes = x.notes.isEmpty ? line : "\(line)\n\(x.notes)" }
            let words: String = "\(x.title) \(l.what ?? "") \(l.from.joined(separator: " ")) \(x.kind) \(x.codes.joined(separator: " "))"
            x.search += " " + StudySheets.fold(words)
            return x
        }
    }

    /// The line a labelled sheet's row adds: who it's from and his words on it.
    static func line(_ l: Label) -> String {
        var parts: [String] = []
        if !l.from.isEmpty { parts.append("From \(l.from.joined(separator: ", "))") }
        if let w = l.what, !w.isEmpty { parts.append(w) }
        return parts.joined(separator: " · ")
    }

    /// The sources to pick from: the usual tags in their order, then any others this sheet has.
    static func fromChoices(_ b: Book, _ l: Label) -> [String] {
        var out: [String] = b.tags
        for t in l.from where !out.contains(t) { out.append(t) }
        return out
    }

    /// A list of words as the backend takes it.
    static func strings(_ a: [String]) -> JSONValue {
        var out: [JSONValue] = []
        for s in a { out.append(.string(s)) }
        return .array(out)
    }

    /// A subject's labels, from the laptop's backend over this folder (off the main thread: it reads questions.yaml).
    static func read(_ id: String, folder: URL) -> Book? {
        guard let v = try? SharedBackend.shared.call("bankSheetLabels", [("id", .string(id))], folder: folder) else { return nil }
        var b = Book(ready: true)
        for (path, l) in v["labels"]?.object ?? [] { b.labels[path] = Label(l) }
        b.kinds = v["kinds"]?.array?.compactMap(\.string) ?? []
        b.tags = v["tags"]?.array?.compactMap(\.string) ?? []
        b.units = v["units"]?.array?.map { Unit(code: $0["code"]?.string ?? "", title: $0["title"]?.string ?? "") } ?? []
        return b
    }
}
