import Foundation

/// "Since you applied" on a deferred or waitlisted school (Dec 7 2026; the laptop's backend appsince.rs `appsSince` /
/// `appsSinceKeep`, drawn as its AppsOffers.tsx `SinceApplied`): what is new since he applied there, from his grades, finals papers,
/// side projects and the grade forecast, for the letter of continued interest he writes himself. Nexus never writes the letter.
/// The facts come from the shared backend (a core older than the laptop's answers "unknown command" and the card stays away);
/// this reads its answer into the card's four blocks, at most `most` lines each, with the laptop's words.
public enum AppsSince {
    /// lines shown in each block before "and N more"
    public static let most = 4
    /// the note Keep writes in the school's folder, and its section he writes in
    public static let note = "Since I applied.md"
    public static let letter = "My letter"

    /// One line of a block: who or what it is about (bold), the words, and the faint part after them with its own lead
    /// (" · 36/40, 90%", " (6 to 7)", "" for none).
    public struct Line: Equatable, Identifiable {
        public var id: String
        public var head: String
        public var words: String
        public var faint: String
        public init(id: String, head: String, words: String, faint: String = "") {
            self.id = id; self.head = head; self.words = words; self.faint = faint
        }
    }

    /// Grades, Finals papers, Projects or Forecast: its first lines and how many more there are.
    public struct Block: Equatable, Identifiable {
        /// grades, papers, projects or forecast
        public var id: String
        public var label: String
        public var lines: [Line]
        public var more: Int
        public init(id: String, label: String, lines: [Line], more: Int = 0) { self.id = id; self.label = label; self.lines = lines; self.more = more }
    }

    /// What `appsSince` answered, ready to show.
    public struct Facts: Equatable {
        /// the day it counts from (YYYY-MM-DD): the day he applied, else his round's deadline, else 90 days ago
        public var since: String
        /// the kept note's path in the folder, nil before Keep
        public var note: String?
        /// what he wrote under My letter
        public var letter: String
        /// only the blocks with something in them, in the laptop's order
        public var blocks: [Block]
        public init(since: String, note: String? = nil, letter: String = "", blocks: [Block] = []) {
            self.since = since; self.note = note; self.letter = letter; self.blocks = blocks
        }
        /// nothing new anywhere since then
        public var empty: Bool { blocks.isEmpty }
        /// "Since I applied.md", for the Open button
        public var noteName: String? { note.map { ($0 as NSString).lastPathComponent } }
    }

    /// The card shows on a school whose result is deferred or waitlisted (the laptop's condition).
    public static func shows(result: String?) -> Bool { result == "deferred" || result == "waitlisted" }

    /// A value as short text, as appsince.rs `text_of`: a string trimmed, a number without ".0", anything else "".
    static func text(_ v: JSONValue?) -> String {
        guard let v else { return "" }
        if let s = v.string { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let d = v.number, d.isFinite {
            if d == d.rounded() && abs(d) < 1e15 { return String(Int(d)) }
            return String(d)
        }
        return ""
    }

    private static func joined(_ parts: [String]) -> String {
        var out: [String] = []
        for p in parts where !p.isEmpty { out.append(p) }
        return out.joined(separator: ", ")
    }

    private static func block(_ id: String, _ label: String, _ all: [Line]) -> Block? {
        if all.isEmpty { return nil }
        let more: Int = all.count > most ? all.count - most : 0
        return Block(id: id, label: label, lines: Array(all.prefix(most)), more: more)
    }

    /// The answer of `appsSince` read into the card (the laptop's SinceApplied).
    public static func read(_ v: JSONValue) -> Facts {
        var blocks: [Block] = []
        // grades: every item since, under its subject, its score and grade after
        var items: [Line] = []
        for g in v["grades"]?.array ?? [] {
            let subject = text(g["subject"])
            for i in g["items"]?.array ?? [] {
                let faint = joined([text(i["score"]), text(i["grade"])])
                items.append(Line(id: "grades-\(items.count)", head: subject, words: text(i["title"]), faint: faint.isEmpty ? "" : " · \(faint)"))
            }
        }
        if let b = block("grades", "Grades", items) { blocks.append(b) }
        // finals papers sat since, the score and how it went
        var papers: [Line] = []
        for p in v["papers"]?.array ?? [] {
            let felt = text(p["felt"])
            let faint = joined([text(p["score"]), felt.isEmpty ? "" : "went \(felt)"])
            papers.append(Line(id: "papers-\(papers.count)", head: text(p["subject"]), words: text(p["paper"]), faint: faint.isEmpty ? "" : " · \(faint)"))
        }
        if let b = block("papers", "Finals papers", papers) { blocks.append(b) }
        // projects: their log entries since (a notebook entry says so); none: how many decisions each made
        var logs: [Line] = []
        var decided: [Line] = []
        for p in v["projects"]?.array ?? [] {
            let name = text(p["name"])
            for l in p["log"]?.array ?? [] {
                let notebook: Bool = l["kind"]?.string == "notebook"
                logs.append(Line(id: "projects-\(logs.count)", head: name, words: text(l["title"]), faint: notebook ? " · notebook" : ""))
            }
            let n: Int = p["decisions"]?.array?.count ?? 0
            decided.append(Line(id: "decided-\(decided.count)", head: name, words: "\(n) decision\(n == 1 ? "" : "s")"))
        }
        if !logs.isEmpty {
            if let b = block("projects", "Projects", logs) { blocks.append(b) }
        } else if !decided.isEmpty {
            blocks.append(Block(id: "projects", label: "Projects", lines: Array(decided.prefix(most))))
        }
        // the forecast: each subject's grade, its range when it has one
        var forecast: [Line] = []
        for f in v["forecast"]?.array ?? [] {
            let low = text(f["low"])
            let high = text(f["high"])
            let range: String = (!low.isEmpty && low != high) ? " (\(low) to \(high))" : ""
            forecast.append(Line(id: "forecast-\(forecast.count)", head: text(f["subject"]), words: text(f["grade"]), faint: range))
        }
        if let b = block("forecast", "Forecast", forecast) { blocks.append(b) }
        let note: String? = v["note"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        return Facts(since: text(v["since"]), note: note, letter: v["letter"]?.string ?? "", blocks: blocks)
    }

    /// What Keep as a note says (the laptop's toast): a new note, or one brought up to date with his letter left as it was.
    public static func keptWords(path: String, made: Bool) -> String {
        made ? "Kept as \(path): write your letter under My letter" : "Brought \(path) up to date (your letter is as it was)"
    }
}
