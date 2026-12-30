import Foundation

/// The one box: ⌘K (or the sidebar's magnifier) on the iPad, the Subjects tab's Go anywhere row on the iPhone. The rules are the
/// laptop's Ctrl K (nexus `desktop/src/shell/Palette.tsx`): the same score, the same verbs (`+` captures, `?` asks Claude), a typed
/// day opens the Calendar on it, the guide's paragraphs answer "how do I…", so the same words find the same things everywhere.
public enum GoAnywhere {
    /// How well the typed words match a label, or -1 when a word isn't in it. Each word counts 30 at the label's start, 20 at the
    /// start of a word in it, 5 inside a word, a little less the further in it sits; a shorter label wins a tie (the laptop's `score`).
    public static func score(_ query: String, _ label: String) -> Double {
        let l: [Character] = Array(label.lowercased())
        let words: [String] = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var s: Double = 0
        for w in words {
            guard let i = find(Array(w), in: l) else { return -1 }
            var base: Double = 5
            if i == 0 {
                base = 30
            } else {
                let before: Character = l[i - 1]
                if before.isWhitespace || before == "·" || before == "/" || before == "-" { base = 20 }
            }
            let at: Double = Double(i) * 0.1
            s += base - at
        }
        let length: Double = Double(l.count) * 0.01
        return s - length
    }

    static func find(_ w: [Character], in l: [Character]) -> Int? {
        if w.isEmpty { return 0 }
        if w.count > l.count { return nil }
        var i = 0
        while i + w.count <= l.count {
            if l[i..<(i + w.count)].elementsEqual(w) { return i }
            i += 1
        }
        return nil
    }

    /// The best `limit` of `xs` for the words, best first (ties keep their order), leaving out what doesn't match.
    public static func best<T>(_ xs: [T], _ query: String, limit: Int, words: (T) -> String) -> [T] {
        var scored: [(x: T, s: Double, n: Int)] = []
        for (n, x) in xs.enumerated() {
            let s = score(query, words(x))
            if s >= 0 { scored.append((x: x, s: s, n: n)) }
        }
        scored.sort { a, b in a.s != b.s ? a.s > b.s : a.n < b.n }
        return scored.prefix(limit).map { $0.x }
    }

    // MARK: verbs

    public enum Verb: Equatable, Sendable { case none, capture, ask }

    /// "+ buy milk" only captures, "? what is enthalpy" only asks Claude; anything else lists places with Capture and Ask at the foot.
    public static func verb(_ query: String) -> (verb: Verb, words: String) {
        let w = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = w.first, first == "+" || first == "?" else { return (verb: .none, words: w) }
        let rest = String(w.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        return (verb: first == "+" ? .capture : .ask, words: rest)
    }

    // MARK: a day

    /// What reads as a day ("fri", "next tuesday", "15 dec", "dec 15", "in 3 days", "12/1", "2026-12-15"); the laptop's `DAYISH`.
    static let dayPattern = #"^(?:(?:next |this )?(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*|tomorrow|in \d+ (?:days?|weeks?)|next week|\d{1,2}(?:st|nd|rd|th)? (?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2}|\d{4}-\d{2}-\d{2}|\d{1,2}[/.]\d{1,2}(?:[/.]\d{2,4})?)$"#

    public static func looksLikeDay(_ query: String) -> Bool {
        let w = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.isEmpty || w.count > 24 { return false }
        return w.range(of: dayPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The day typed words mean, or nil: a date at once, day/month(/year) (the next one from today when no year), anything else
    /// through the capture parser's dates (the laptop's `readDay`).
    public static func day(_ query: String, today: String) -> String? {
        let s = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard looksLikeDay(s) else { return nil }
        if Days.isIso(s) { return s }
        if s.range(of: #"^\d{1,2}[/.]\d{1,2}(?:[/.]\d{2,4})?$"#, options: .regularExpression) != nil {
            let parts: [String] = s.split(whereSeparator: { $0 == "/" || $0 == "." }).map(String.init)
            guard parts.count >= 2, let d = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m), (1...31).contains(d) else { return nil }
            var y: Int = Int(today.prefix(4)) ?? 2026
            if parts.count == 3, let given = Int(parts[2]) { y = parts[2].count == 2 ? 2000 + given : given }
            let mm = m < 10 ? "0\(m)" : "\(m)"
            let dd = d < 10 ? "0\(d)" : "\(d)"
            var iso = "\(y)-\(mm)-\(dd)"
            if parts.count == 2 && iso < today { iso = "\(y + 1)-\(mm)-\(dd)" }
            return iso
        }
        return CaptureParse.parseNaturalDate(s, today: today)
    }

    /// "Fri 12 Dec", with the year when it isn't this one (the laptop's `dayLabel`).
    public static func dayTitle(_ iso: String, today: String) -> String {
        let label = Days.label(iso)
        return iso.prefix(4) == today.prefix(4) ? label : "\(label) \(iso.prefix(4))"
    }

    // MARK: the guide

    public struct GuideHit: Equatable, Sendable {
        public var section: String
        public var text: String
    }

    /// The guide's paragraphs holding every typed word (of two letters or more), the ones saying them together first, each cut to
    /// about 100 letters around the words (the laptop's `guideHits`). `paragraphs` are (section, markdown text) in the guide's order.
    public static func guideHits(_ query: String, in paragraphs: [(section: String, text: String)], max: Int = 3) -> [GuideHit] {
        let words: [String] = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { $0.count > 1 }
        if words.isEmpty { return [] }
        let phrase = words.joined(separator: " ")
        var exact: [GuideHit] = []
        var rest: [GuideHit] = []
        for p in paragraphs {
            let t = plain(p.text)
            let low = t.lowercased()
            if !words.allSatisfy({ low.contains($0) }) { continue }
            let together = low.contains(phrase)
            let hit = GuideHit(section: p.section, text: cut(t, at: together ? phrase : words[0]))
            if together { exact.append(hit) } else { rest.append(hit) }
        }
        return Array((exact + rest).prefix(max))
    }

    /// A feature of the laptop's list (docs/features.json) as Go anywhere looks it up: its name and where it is.
    public struct Named: Equatable, Sendable {
        public var id: String
        public var name: String
        public var place: String
        public init(id: String, name: String, place: String) { self.id = id; self.name = name; self.place = place }
    }

    /// Words that say nothing about which feature is meant ("new form", "how to dictate").
    static let filler: Set<String> = ["a", "an", "the", "my", "to", "in", "on", "of", "for", "and", "how", "do", "i", "new", "open", "start", "make", "use"]

    /// The features meant by the words (the laptop's `featuresNamed`): every word begins a word of its name or of where it is, one at
    /// least in its name; as typed first, then without their endings. `sure`: the words name the first one, so it may come early.
    public static func featuresNamed(_ query: String, in list: [Named], max: Int = 3) -> (hits: [Named], sure: Bool) {
        let typed: [String] = bare(query).split(separator: " ").map(String.init)
        let told: [String] = typed.filter { !filler.contains($0) }
        let words: [String] = told.isEmpty ? typed : told
        if words.joined().count < 3 { return ([], false) }
        let all: String = typed.joined(separator: " ")
        for by in [words, words.map(stem)] {
            var found: [(f: Named, rank: Double, sure: Bool)] = []
            for f in list {
                let name: String = " " + bare(f.name)
                let full: String = name + " " + bare(f.place)
                let inName: Int = by.filter { name.contains(" " + $0) }.count
                if inName == 0 || !by.allSatisfy({ full.contains(" " + $0) }) { continue }
                let whole: Bool = inName == by.count
                let same: Bool = name == " " + all
                var rank: Double = Double(inName) - Double(name.count) / 100
                if same { rank += 100 }
                if name.contains(" " + all) { rank += 40 }
                if whole { rank += 20 }
                found.append((f: f, rank: rank, sure: same || (whole && typed.count > 1)))
            }
            if found.isEmpty { continue }
            found.sort { $0.rank > $1.rank }
            return (found.prefix(max).map { $0.f }, found[0].sure)
        }
        return ([], false)
    }

    /// Lower case, letters and numbers alone, one space between words.
    static func bare(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    static func stem(_ w: String) -> String {
        for end in ["ing", "ers", "er", "s"] where w.hasSuffix(end) && w.count >= end.count + 4 { return String(w.dropLast(end.count)) }
        return w
    }

    /// Markdown's marks taken out: **bold**, `code`, [links](…).
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// About 100 letters from a little before `word`, starting at a word, with … where it was cut.
    static func cut(_ t: String, at word: String) -> String {
        let chars: [Character] = Array(t)
        let low: [Character] = Array(t.lowercased())
        let hit: Int = find(Array(word), in: low) ?? 0
        var from: Int = 0
        if hit > 30 {
            from = hit - 30
            while from < chars.count && chars[from] != " " { from += 1 }
            from = min(chars.count, from + 1)
        }
        let end: Int = min(chars.count, from + 100)
        let head = from > 0 ? "…" : ""
        let tail = end < chars.count ? "…" : ""
        return head + String(chars[from..<end]) + tail
    }

    // MARK: features (a name and Tab)

    /// Nexus's features done right in the box (the laptop's launcher, nexus desktop/src/launcher/scopes.ts `act`): type one's name
    /// whole and Tab (or tap its row) goes into it, then the box does it there: capture, add a task, tick off today's list, start or
    /// stop a timer, add an idea, find a setting (Dec 19 2026: Settings' sections by the find field's words, as the laptop's).
    public enum Feature: String, CaseIterable, Sendable {
        case capture, tasks, today, timer, ideas, settings

        public var name: String {
            switch self {
            case .capture: return "Capture"
            case .tasks: return "Tasks"
            case .today: return "Today"
            case .timer: return "Timer"
            case .ideas: return "Roadmap"
            case .settings: return "Settings"
            }
        }
        /// other words that name it (the laptop's)
        public var words: [String] {
            switch self {
            case .capture: return ["jot", "quick", "thought", "add"]
            case .tasks: return ["task", "todo", "to-do"]
            case .today: return ["day", "plan", "agenda", "tick"]
            case .timer: return ["focus", "pomodoro", "stopwatch", "track", "time"]
            case .ideas: return ["idea"]
            case .settings: return ["setting", "preferences", "prefs", "options"]
            }
        }
        /// what its row says before Tab
        public var verb: String {
            switch self {
            case .capture: return "Capture into Nexus"
            case .tasks: return "Add or find a task"
            case .today: return "Tick off today's tasks"
            case .timer: return "Start or stop a timer"
            case .ideas: return "Add or find an idea"
            case .settings: return "Find a setting"
            }
        }
        /// what the field says inside it
        public var hint: String {
            switch self {
            case .capture: return "A task or a thought"
            case .tasks: return "A task: “email Ms K fri 30m”, or find one"
            case .today: return "Today's list: ↩ ticks one off"
            case .timer: return "What and how long: “physics 25m”, or a task"
            case .ideas: return "An idea, or find one"
            case .settings: return "Find a setting: “day starts”, “widgets”, “sync”"
            }
        }
        /// its SF Symbol
        public var icon: String {
            switch self {
            case .capture: return "tray.and.arrow.down"
            case .tasks: return "checklist"
            case .today: return "sun.max"
            case .timer: return "timer"
            case .ideas: return "lightbulb"
            case .settings: return "gearshape"
            }
        }
    }

    /// The feature a typed word names: its name or one of its words whole, or the start of its name from three letters
    /// ("capt" → Capture); the laptop's `scopeFor`.
    public static func feature(_ word: String) -> Feature? {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard w.count >= 2 else { return nil }
        if let f = Feature.allCases.first(where: { $0.name.lowercased() == w || $0.rawValue == w || $0.words.contains(w) }) { return f }
        return w.count >= 3 ? Feature.allCases.first { $0.name.lowercased().hasPrefix(w) } : nil
    }

    static let minuteUnits: Set<String> = ["", "m", "min", "mins", "minute", "minutes"]
    static let hourUnits: Set<String> = ["h", "hr", "hrs", "hour", "hours"]

    /// A timer's words: "physics 25m", "25 min essay", "1h" → the minutes (1 to 600) and the words left; the laptop's `readTimer`.
    public static func readTimer(_ s: String) -> (goal: Int?, words: String) {
        let toks: [String] = s.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        func number(_ t: String) -> (Double, String)? {
            let lead = t.prefix { $0.isNumber || $0 == "." }
            guard !lead.isEmpty, lead.first != ".", let n = Double(lead) else { return nil }
            return (n, String(t.dropFirst(lead.count)).lowercased())
        }
        for (i, t) in toks.enumerated() {
            guard let read = number(t) else { continue }
            let n: Double = read.0
            var u: String = read.1
            var used = 1
            if u.isEmpty, i + 1 < toks.count, minuteUnits.union(hourUnits).contains(toks[i + 1].lowercased()) { u = toks[i + 1].lowercased(); used = 2 }
            guard minuteUnits.contains(u) || hourUnits.contains(u) else { continue }
            let goal = Int((hourUnits.contains(u) ? n * 60 : n).rounded())
            let left: String = (Array(toks[..<i]) + Array(toks[(i + used)...])).joined(separator: " ")
            return (goal: goal > 0 && goal <= 600 ? goal : nil, words: left)
        }
        return (goal: nil, words: toks.joined(separator: " "))
    }
}
