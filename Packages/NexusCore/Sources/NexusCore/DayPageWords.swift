import Foundation

/// A day's page as the backend's `dayPage {day}` answers it: his own words for the day, and the evening check-in's above them in
/// the same file (`journal/<day>.md`), which nothing here writes.
public struct DayPageFile: Equatable, Sendable {
    public let day: String, path: String, words: String
    public let checkin: String?

    public init?(_ v: JSONValue) {
        guard let day = v["day"]?.string, let words = v["words"]?.string else { return nil }
        self.day = day
        self.words = words
        path = v["path"]?.string ?? Self.path(day)
        let said = v["checkin"]?.string.map(Self.said) ?? ""
        checkin = said.isEmpty ? nil : said
    }

    public static func path(_ day: String) -> String { "journal/\(day).md" }

    /// The check-in without its first line, the day.
    static func said(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if let first = lines.first, first.hasPrefix("# "), Days.isIso(first.dropFirst(2).trimmingCharacters(in: .whitespaces)) { lines.removeFirst() }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The check-in's first paragraph: its summary.
    public var summary: String {
        var out: [String] = []
        for l in (checkin ?? "").components(separatedBy: "\n") {
            if l.trimmingCharacters(in: .whitespaces).isEmpty { break }
            out.append(l)
        }
        return out.joined(separator: "\n")
    }

    /// The days with a page of his (`dayPages`); a day with only a check-in has none.
    public static func days(_ v: JSONValue) -> Set<String> {
        Set((v["days"]?.array ?? []).filter { $0["page"]?.bool == true }.compactMap { $0["day"]?.string })
    }

    /// A link to the day's page, for any note or board: its date chip.
    public static func link(_ day: String) -> String {
        let href = "nexus-date:" + day
        return "[\(WrittenWords.chipWords(href, "today"))](\(href))"
    }
}

/// What he types on a day's page and what the file had when it began (the laptop's usewords.ts): each save says both, so a change made
/// elsewhere meanwhile is merged in, never written over.
public struct DayPageWords: Equatable, Sendable {
    public var text: String
    public private(set) var was: String
    /// goes up as a save ends: what was read from before one is old
    public private(set) var turn = 0
    private var saving = 0

    public init(_ text: String) {
        self.text = text
        was = text
    }

    private static func bare(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var unsaved: Bool { Self.bare(text) != Self.bare(was) }

    /// What a save sends now; nil: nothing to save.
    public mutating func begin() -> (words: String, was: String)? {
        guard unsaved else { return nil }
        saving += 1
        return (text, was)
    }

    /// The save is written; `now` is what the file holds.
    public mutating func landed(sent: String, now: String) {
        saving -= 1
        turn += 1
        let theirs = Self.bare(now) != Self.bare(sent)
        // Typed since, and another device's change came in: what he types still began from the words sent, so the next save merges that
        // change in again.
        if theirs, text != sent { was = sent; return }
        was = now
        if theirs { text = now }
    }

    public mutating func failed() {
        saving -= 1
        turn += 1
    }

    /// Read again from the file, `asked` being `turn` when the reading began: taken unless something typed isn't saved yet.
    public mutating func take(_ now: String, asked: Int) {
        guard saving == 0, asked == turn, !unsaved else { return }
        if Self.bare(now) != Self.bare(text) { text = now }
        was = now
    }
}
