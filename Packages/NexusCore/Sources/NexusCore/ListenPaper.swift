import Foundation

/// A Spanish listening paper (IB ab initio Paper 2) as the laptop's backend gives it (nexus desktop/backend/src/spanishlisten.rs,
/// `spanishListenOne`), read into plain values, and what one sitting of it got. The files are `study/spanish/listening/<id>/`.
public struct ListenPaper: Equatable, Sendable {
    public struct Speaker: Equatable, Sendable {
        public var name: String
        /// "f" or "m"
        public var voice: String
        /// "es" or "latam"
        public var accent: String
        public init(name: String, voice: String, accent: String) { self.name = name; self.voice = voice; self.accent = accent }
    }
    public struct Line: Equatable, Sendable {
        public var who: String
        public var text: String
        public init(who: String, text: String) { self.who = who; self.text = text }
    }
    public struct Word: Equatable, Sendable {
        public var es: String
        public var en: String
    }
    public struct Option: Equatable, Sendable {
        public var k: String
        public var t: String
    }
    public struct Item: Equatable, Sendable {
        public var n: Int
        public var text: String
        public var marks: Int
        public var options: [Option]
        /// empty in a paper still to sit
        public var answers: [String]
        public var why: String
    }
    public struct Question: Equatable, Sendable {
        /// gaps, short, choice, true or who
        public var type: String
        public var ask: String
        public var options: [Option]
        public var pick: Int
        public var items: [Item]

        /// answered in his own words
        public var written: Bool { type == "gaps" || type == "short" }
        /// the letters an item is answered from
        public func choices(_ item: Item) -> [Option] { type == "choice" ? item.options : options }
        /// how many letters an item takes
        public func most(_ item: Item) -> Int {
            guard type == "true" else { return 1 }
            let n = pick > 0 ? pick : item.marks
            return n > 0 ? n : 1
        }
    }
    public struct Part: Equatable, Sendable {
        public var letter: String
        public var title: String
        public var about: String
        public var speakers: [Speaker]
        public var lines: [Line]
        public var words: [Word]
        public var questions: [Question]

        public var max: Int { questions.flatMap(\.items).reduce(0) { $0 + $1.marks } }
        public func speaker(_ name: String) -> Speaker? { speakers.first { $0.name == name } }
    }

    public var id: String
    public var title: String
    public var kind: String
    public var themeName: String
    public var max: Int
    public var texts: [Part]

    public init?(_ v: JSONValue?) {
        guard let v, let texts = v["texts"]?.array, !texts.isEmpty else { return nil }
        id = v["id"]?.string ?? ""
        title = v["title"]?.string ?? ""
        kind = v["kind"]?.string ?? "full"
        themeName = v["themeName"]?.string ?? ""
        self.texts = texts.map(Self.part)
        max = v["max"]?.number.map { Int($0) } ?? self.texts.reduce(0) { $0 + $1.max }
    }

    static func text(_ v: JSONValue?) -> String {
        if let s = v?.string { return s }
        if let n = v?.number { return JSONValue.format(n) }
        return ""
    }

    static func options(_ v: JSONValue?) -> [Option] {
        (v?.array ?? []).map { Option(k: text($0["k"]), t: text($0["t"])) }
    }

    static func part(_ t: JSONValue) -> Part {
        let speakers = (t["speakers"]?.array ?? []).map { Speaker(name: text($0["name"]), voice: text($0["voice"]), accent: text($0["accent"])) }
        let lines = (t["lines"]?.array ?? []).map { Line(who: text($0["who"]), text: text($0["text"])) }
        let words = (t["words"]?.array ?? []).map { Word(es: text($0["es"]), en: text($0["en"])) }
        let questions = (t["questions"]?.array ?? []).map { q -> Question in
            let items = (q["items"]?.array ?? []).map { i -> Item in
                Item(n: Int(i["n"]?.number ?? 0), text: text(i["text"]), marks: Int(i["marks"]?.number ?? 1), options: options(i["options"]),
                     answers: (i["answers"]?.array ?? []).map { text($0) }, why: text(i["why"]))
            }
            return Question(type: text(q["type"]), ask: text(q["ask"]), options: options(q["options"]), pick: Int(q["pick"]?.number ?? 0), items: items)
        }
        return Part(letter: text(t["letter"]), title: text(t["title"]), about: text(t["about"]), speakers: speakers, lines: lines, words: words, questions: questions)
    }

    // MARK: a sitting's marks

    public struct Mark: Equatable, Sendable {
        public var got: Int
        public var max: Int
        /// code, claude, you, or unread (Claude could not be asked)
        public var by: String
        public var note: String
        public init(got: Int, max: Int, by: String, note: String = "") { self.got = got; self.max = max; self.by = by; self.note = note }
    }

    public struct Attempt: Equatable, Sendable {
        public var stamp: String
        public var at: String
        public var mode: String
        public var minutes: Int
        public var got: Int
        public var max: Int
        public var answers: [Int: [String]]
        public var marks: [Int: Mark]

        public init?(_ v: JSONValue?) {
            guard let v, let items = v["items"]?.object else { return nil }
            stamp = ListenPaper.text(v["stamp"])
            at = ListenPaper.text(v["at"])
            mode = ListenPaper.text(v["mode"])
            minutes = Int(v["minutes"]?.number ?? 0)
            got = Int(v["got"]?.number ?? 0)
            max = Int(v["max"]?.number ?? 0)
            var a: [Int: [String]] = [:]
            for (k, x) in v["answers"]?.object ?? [] {
                guard let n = Int(k) else { continue }
                a[n] = x.array.map { $0.map { ListenPaper.text($0) } } ?? [ListenPaper.text(x)]
            }
            answers = a
            var m: [Int: Mark] = [:]
            for (k, x) in items {
                guard let n = Int(k) else { continue }
                m[n] = Mark(got: Int(x["got"]?.number ?? 0), max: Int(x["max"]?.number ?? 1), by: ListenPaper.text(x["by"]), note: ListenPaper.text(x["note"]))
            }
            marks = m
        }

        /// what one text of the paper got
        public func got(_ part: Part) -> Int {
            part.questions.flatMap(\.items).reduce(0) { $0 + (marks[$1.n]?.got ?? 0) }
        }
        /// "That should count": a written answer that got nothing
        public func canCount(_ q: Question, _ item: Item) -> Bool {
            guard q.written, let m = marks[item.n], m.got < m.max else { return false }
            return !(answers[item.n] ?? []).joined().trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    /// Letters with their words: "B. en el parque", one per line; written answers as they are.
    public static func shown(_ given: [String], _ q: Question, _ item: Item) -> String {
        if q.written { return given.joined(separator: " ") }
        let all = q.choices(item)
        return given.map { k in all.first { $0.k == k }.map { "\(k). \($0.t)" } ?? k }.joined(separator: "\n")
    }

    /// Where a line holds the words that gave an answer. A "true" item's `why` is several quotes ("A: … · C: …"), and a quote may leave
    /// words out ("…"); capitals and accents don't matter.
    public static func heard(_ whys: [String], in line: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        for piece in whys.flatMap(quotes) {
            if let r = line.range(of: piece, options: [.caseInsensitive, .diacriticInsensitive]) { out.append(r) }
        }
        return out.sorted { $0.lowerBound < $1.lowerBound }
    }

    static func quotes(_ why: String) -> [String] {
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”«»'.,;:"))
        return why.components(separatedBy: " · ").flatMap { p -> [String] in
            var s = p
            if let r = s.range(of: #"^\s*[A-P]: "#, options: .regularExpression) { s.removeSubrange(r) }
            return s.replacingOccurrences(of: "...", with: "…").components(separatedBy: "…").map { $0.trimmingCharacters(in: trim) }
        }.filter { $0.count >= 3 }
    }
}
