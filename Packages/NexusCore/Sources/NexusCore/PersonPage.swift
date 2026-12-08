import Foundation

/// A person's one page, as the laptop joins it up (nexus desktop/backend/src/person.rs, the `person` command), for the iPad's
/// People page: who they are named as, what they owe you (open tasks waiting on them), when you last met, and their Brain page
/// (`brain/topics/<Name>.md`, nexus desktop/backend/src/brain.rs). Read only.
public enum PersonPage {
    public static let topicsFolder = "brain/topics"

    // MARK: matching a name (nexus waitreply.rs name_words, is_person)

    /// Words that are a title, not a name.
    static let titles: Set<String> = ["mr", "ms", "mrs", "miss", "mx", "dr", "sir", "madam", "prof", "professor"]

    /// Lowercased words, split at anything that is not a letter or a digit.
    public static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { c in !(c.isLetter || c.isNumber) }).map { $0.lowercased() }
    }

    /// The words that name a person ("Ms Rivera" -> ["rivera"]): titles and one-letter words dropped; none when it names nobody.
    public static func nameWords(_ name: String) -> [String] {
        words(name).filter { w in !titles.contains(w) && w.utf8.count > 1 }
    }

    /// Whether `who` (a name, a chat's name or an address) is the person `name` (their nameWords): each word of the name is one
    /// of who's words, an address's own part split at dots and the like ("l.rivera@school.org" is "l", "rivera"). Whole words
    /// only, so "Ana" is never "Diana".
    public static func isPerson(_ name: [String], _ who: String) -> Bool {
        if name.isEmpty { return false }
        let local: String = who.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? who
        let have = Set(words(local) + words(who))
        for n in name where !have.contains(n) { return false }
        return true
    }

    /// Whether `who` is the person known by any of `names` (their name, aliases, People page's name and `people:` entries).
    public static func matches(_ names: [String], _ who: String) -> Bool {
        for n in names where isPerson(nameWords(n), who) { return true }
        return false
    }

    // MARK: what they owe you

    /// Open tasks anywhere whose Waiting on names the person, oldest wait first.
    public static func theyOwe(_ tasks: [NexusTask], names: [String]) -> [NexusTask] {
        var out: [NexusTask] = []
        for t in tasks where !t.done {
            guard let on = t.waitingOn, matches(names, on) else { continue }
            out.append(t)
        }
        out.sort { a, b in
            let sa: String = a.waitingSince ?? "9999"
            let sb: String = b.waitingSince ?? "9999"
            if sa != sb { return sa < sb }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
        return out
    }

    /// How the card's heading calls them (the laptop's Person.tsx `callThem`): "Ms Rivera" stays whole (a title first), a first and
    /// last name gives the first ("Ana Lopez" -> "Ana"), one word stays as it is.
    public static func callThem(_ name: String) -> String {
        let t: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let w: [String] = t.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = w.first else { return t }
        var head: String = first.lowercased()
        if head.hasSuffix(".") { head = String(head.dropLast()) }
        let titled: Bool = titles.contains(head) || head == "coach"
        if titled || w.count < 2 { return t }
        return first
    }

    /// The card's heading for what they owe: "Waiting on Ms Rivera", "Waiting on Ana".
    public static func waitingHeading(_ name: String) -> String { "Waiting on \(callThem(name))" }

    /// When you last met, as the page says it: "Today", "Yesterday", "3 days ago", "2 weeks ago", "4 months ago".
    public static func ago(_ day: String, today: String) -> String {
        let n: Int = Days.between(day, today)
        if n <= 0 { return "Today" }
        if n == 1 { return "Yesterday" }
        if n < 14 { return "\(n) days ago" }
        if n < 60 { return "\(n / 7) weeks ago" }
        return "\(n / 30) months ago"
    }

    // MARK: the next meeting (the device's own calendars)

    /// An event as the next-meeting finder reads it: its title, its attendees' names and when it starts and ends.
    public struct Meeting {
        public var title: String
        public var people: [String]
        public var start: Date
        public var end: Date
        public init(title: String, people: [String], start: Date, end: Date) {
            self.title = title; self.people = people; self.start = start; self.end = end
        }
    }

    /// Of `events`, the soonest one not over by `now` that is with the person: its title or one of its attendees names them
    /// (`matches`: whole words, titles dropped, so "Coffee with Ms Lee" is Ms Lee's and "Leeds trip" is not). Its index, or nil.
    public static func next(_ events: [Meeting], names: [String], now: Date) -> Int? {
        var best: Int? = nil
        for (i, e) in events.enumerated() where e.end > now {
            var with = matches(names, e.title)
            if !with { for p in e.people where matches(names, p) { with = true; break } }
            if !with { continue }
            if let b = best, events[b].start <= e.start { continue }
            best = i
        }
        return best
    }

    // MARK: the Brain page

    public struct LogLine: Equatable, Hashable {
        /// YYYY-MM-DD, or "" for a line without a day
        public var day: String
        public var text: String
        /// the recording a meeting line came from (recordings.rs ends the line with ` (recordings/…)`), "" for any other line
        public var recording: String
        public init(day: String, text: String, recording: String = "") { self.day = day; self.text = text; self.recording = recording }
    }

    /// A log line's words without the recording path a filed meeting adds at its end, and that path.
    public static func recordingTail(_ text: String) -> (text: String, recording: String) {
        guard text.hasSuffix(")"), let r = text.range(of: " (recordings/", options: .backwards) else { return (text, "") }
        let path = String(text[text.index(r.lowerBound, offsetBy: 2)..<text.index(before: text.endIndex)])
        return (String(text[..<r.lowerBound]), path)
    }

    public struct Brain: Equatable {
        public var name: String
        /// "person" or "topic"
        public var kind: String
        public var aliases: [String]
        /// the page's own notes (without its `# Title` line)
        public var notes: String
        /// newest first, as the page keeps it
        public var log: [LogLine]
        /// relative to the data folder
        public var path: String
        public init(name: String, kind: String, aliases: [String], notes: String, log: [LogLine], path: String) {
            self.name = name; self.kind = kind; self.aliases = aliases; self.notes = notes; self.log = log; self.path = path
        }
    }

    /// A page's text as brain.rs reads it: front matter (`kind`, `aliases`), a `# Title` line, notes, then `## Log` with lines
    /// `- YYYY-MM-DD: text`.
    public static func brain(_ text: String, name: String) -> Brain {
        let f = front(text)
        let parts = splitLog(f.body)
        let kind: String = f.fields["kind"]?.first ?? ""
        // `aliases: [A, B]` or `aliases: A, B`
        var raw: [String] = []
        for a in f.fields["aliases"] ?? [] { raw += a.components(separatedBy: ",") }
        return Brain(name: name, kind: kind.isEmpty ? "topic" : kind, aliases: names(raw),
                     notes: parts.notes, log: parts.log, path: topicsFolder + "/" + name + ".md")
    }

    /// The front matter's fields (a `[a, b]` list or one value each) and the body after it.
    public static func front(_ text: String) -> (fields: [String: [String]], body: String) {
        // a page saved with "\r\n" reads as one with "\n" ("\r\n" is one Character, which "\n" never matches)
        var t = text.replacingOccurrences(of: "\r\n", with: "\n")
        if t.hasPrefix("\u{feff}") { t.removeFirst() }
        var rest: Substring
        if t.hasPrefix("---\n") { rest = t.dropFirst(4) } else { return ([:], t) }
        guard let end = rest.range(of: "\n---") else { return ([:], t) }
        var fields: [String: [String]] = [:]
        for line in lines(String(rest[..<end.lowerBound])) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if k.isEmpty { continue }
            if v.hasPrefix("["), v.hasSuffix("]"), v.count >= 2 {
                let inner = v.dropFirst().dropLast()
                fields[k] = inner.split(separator: ",", omittingEmptySubsequences: false)
                    .map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            } else {
                fields[k] = [unquote(v)]
            }
        }
        rest = rest[end.upperBound...]
        let body = String(rest).drop(while: { c in c == "\r" || c == "\n" || c == "\r\n" })
        return (fields, String(body).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The page's own notes and its log, apart.
    public static func splitLog(_ body: String) -> (notes: String, log: [LogLine]) {
        var notes = body, log = ""
        if let r = body.range(of: "\n## Log") {
            notes = String(body[..<r.lowerBound]); log = String(body[r.upperBound...])
        } else if body.hasPrefix("## Log") {
            notes = ""; log = String(body.dropFirst(6))
        }
        let kept = lines(notes).filter { !$0.hasPrefix("# ") }
        var out: [LogLine] = []
        for l in lines(log) where l.hasPrefix("- ") {
            let rest = String(l.dropFirst(2))
            if let r = rest.range(of: ": ") {
                let d = String(rest[..<r.lowerBound])
                if d.utf8.count == 10, Array(d.utf8)[4] == UInt8(ascii: "-") {
                    let t = recordingTail(String(rest[r.upperBound...]))
                    out.append(LogLine(day: d, text: t.text, recording: t.recording))
                    continue
                }
            }
            let t = recordingTail(rest)
            out.append(LogLine(day: "", text: t.text, recording: t.recording))
        }
        return (kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), out)
    }

    /// The person's Brain page among `files` (the names in brain/topics): the first of `names` that is a page's name or one of its
    /// aliases, case aside. `read` gives a file's text by its name. Pages named by the file are tried before any alias is read.
    public static func findBrain(_ files: [String], names: [String], read: (String) -> String?) -> Brain? {
        var pages: [String] = []
        for f in files.sorted() where f.hasSuffix(".md") && !f.hasPrefix(".") && !f.contains("(conflict") { pages.append(f) }
        let wanted: [String] = names.map { $0.lowercased() }.filter { !$0.isEmpty }
        for w in wanted {
            for f in pages where String(f.dropLast(3)).lowercased() == w {
                guard let text = read(f) else { continue }
                return brain(text, name: String(f.dropLast(3)))
            }
        }
        for f in pages {
            guard let text = read(f) else { continue }
            let b = brain(text, name: String(f.dropLast(3)))
            for a in b.aliases where wanted.contains(a.lowercased()) { return b }
        }
        return nil
    }

    // MARK: helpers

    /// Lines as Rust's `lines()`: split at "\n", a "\r" before it dropped.
    static func lines(_ s: String) -> [String] {
        // components(separatedBy:) splits a "\r\n" too (it works on UTF-16; Character's split would not)
        s.components(separatedBy: "\n").map { l in l.hasSuffix("\r") ? String(l.dropLast()) : l }
    }

    static func unquote(_ v: String) -> String {
        guard v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") else { return v }
        return String(v.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
    }

    /// Names as brain.rs keeps them: path and markdown marks dropped, spaces joined, 60 characters at most, no repeats.
    static func names(_ raw: [String]) -> [String] {
        var out: [String] = []
        let bad: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "[", "]", "\n", "\r", "#"]
        for x in raw {
            let kept = String(x.filter { !bad.contains($0) })
            let n = String(kept.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(60))
            if n.isEmpty || out.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { continue }
            out.append(n)
        }
        return out
    }
}
