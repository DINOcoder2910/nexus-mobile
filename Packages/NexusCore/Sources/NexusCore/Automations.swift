import Foundation

/// His automations on the iPad and iPhone (Dec 22 2026, the Claude place's On its own; the laptop's backend automate.rs): "when my
/// tutor emails a worksheet, file it, make flashcards and add a task". One synced file each, `automations/<id>.json` `{id, name, words,
/// on, when, steps, model?, made, since}`, and what each computer did for it, `automations/runs/<id>-<device>.json` `{runs: [{id, at,
/// label, link, fits, why, did: [{words, change?}], left, error?}]}`, which only that computer writes. A device shows them and switches
/// them on and off; the G14 (or the laptop) watches for them and runs them. A run is taken back through the change log, `duetUndo` on
/// each of its changes, the last first.
public enum Automations {
    public static let dir = "automations"
    public static let runsDir = "automations/runs"
    /// the change log's folder: a change taken back is a line with `undid` in any computer's file
    public static let logDir = "claude/duet"
    /// how many runs a page shows (the laptop's too)
    public static let keptRuns = 12

    public struct Step: Equatable, Sendable {
        public let what: String
        public let subject: String?
        public let how: String

        /// "File it", as the laptop's list of steps says it
        public var label: String { Automations.stepNames[what]?.label ?? what }
        /// "file it", inside a line of steps
        public var short: String { Automations.stepNames[what]?.short ?? what }
    }

    static let stepNames: [String: (label: String, short: String)] = [
        "save": ("File it", "file it"), "flashcards": ("Make flashcards", "flashcards"), "task": ("Add a task", "a task"),
        "date": ("Put its date on the calendar", "its date"), "note": ("Write a note", "a note"), "idea": ("Add an idea", "an idea"),
        "reply": ("Draft a reply (never sent)", "a draft reply"), "tell": ("Tell me", "tell you"),
    ]

    public struct Did: Equatable, Sendable {
        public let words: String
        /// its line in the change log, which Undo takes back; nil for a draft or a notice
        public let change: String?
    }

    public struct Run: Equatable, Identifiable, Sendable {
        public let id: String
        public let at: Double
        /// what came in ("Redox worksheet, from Ms Rao")
        public let label: String
        public let link: String
        /// whether Claude found it was what he meant; a run that didn't fit did nothing
        public let fits: Bool
        public let why: String
        public let did: [Did]
        /// what it couldn't do, in words
        public let left: [String]
        public let error: String?
        /// the changes still standing, the last first: what Undo takes back
        public let standing: [String]
        /// it changed something and all of it was taken back
        public let undone: Bool
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let words: String
        public let on: Bool
        /// what starts it: mail, whatsapp, file or time
        public let kind: String
        public let whenWords: String
        public let steps: [Step]
        /// his own pick ("opus"), nil when Nexus picks
        public let model: String?
        /// the next time a timed one runs, "2026-12-27 18:00"; nil when it is off or waits for something to come in
        public let next: String?
        public let runs: [Run]

        /// "File it, flashcards, a task"
        public var stepWords: String {
            let w = steps.map(\.short).joined(separator: ", ")
            return w.prefix(1).uppercased() + String(w.dropFirst())
        }
        /// the newest run that did something or failed
        public var last: Run? { runs.first { $0.fits || $0.error != nil } }
    }

    public static func idOk(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 60 && id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// Every automation, in its name's order. `files` and `runs` are file name → text; `undone` the changes taken back; `subject` a
    /// class's name for its id; `now` in his clock.
    public static func list(files: [String: String], runs: [String: String], undone: Set<String>, now: Date, calendar: Calendar = .current,
                            subject: (String) -> String) -> [Item] {
        var out: [Item] = []
        for (file, text) in files where file.hasSuffix(".json") && !SyncPaths.isConflictCopy(file) {
            guard let v = try? JSONValue.parse(text), let id = v["id"]?.string, idOk(id), file == id + ".json", let when = v["when"] else { continue }
            let on = v["on"]?.bool == true
            var steps: [Step] = []
            for s in v["steps"]?.array ?? [] {
                guard let what = s["do"]?.string else { continue }
                steps.append(Step(what: what, subject: s["subject"]?.string.map(subject), how: s["how"]?.string ?? ""))
            }
            var ran: [Run] = []
            // an id ends in six letters of its own, so another automation's file never starts with this one's
            for (name, text) in runs where name.hasPrefix(id + "-") && name.hasSuffix(".json") && !SyncPaths.isConflictCopy(name) {
                for r in (try? JSONValue.parse(text))?["runs"]?.array ?? [] { if let one = run(r, undone) { ran.append(one) } }
            }
            ran.sort { $0.at > $1.at }
            let kind = when["kind"]?.string ?? ""
            out.append(Item(id: id, name: v["name"]?.string ?? id, words: v["words"]?.string ?? "", on: on, kind: kind,
                            whenWords: whenWords(when, subject), steps: steps, model: v["model"]?.string,
                            next: on && kind == "time" ? next(when, after: now, calendar) : nil, runs: Array(ran.prefix(keptRuns))))
        }
        return out.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    static func run(_ r: JSONValue, _ undone: Set<String>) -> Run? {
        guard let id = r["id"]?.string else { return nil }
        let did = (r["did"]?.array ?? []).map { Did(words: $0["words"]?.string ?? "", change: $0["change"]?.string) }
        let changes = did.compactMap(\.change)
        let standing = Array(changes.filter { !undone.contains($0) }.reversed())
        return Run(id: id, at: r["at"]?.number ?? 0, label: r["label"]?.string ?? "", link: r["link"]?.string ?? "", fits: r["fits"]?.bool == true,
                   why: r["why"]?.string ?? "", did: did, left: (r["left"]?.array ?? []).compactMap(\.string), error: r["error"]?.string,
                   standing: standing, undone: !changes.isEmpty && standing.isEmpty)
    }

    /// The changes taken back, read from the change log's files (the laptop's watch.rs reads the same lines).
    public static func undone(_ logs: [String]) -> Set<String> {
        var out: Set<String> = []
        for text in logs {
            for line in text.split(separator: "\n") where line.contains("\"undid\"") {
                if let id = (try? JSONValue.parse(String(line)))?["undid"]?.string { out.insert(id) }
            }
        }
        return out
    }

    /// The file with it switched on or off, everything else as it was; nil when the text isn't an automation. `since` moves to now, as
    /// the laptop's save does, so what came in while it was off isn't done after the fact.
    public static func switched(_ text: String, on: Bool, now: Date) -> String? {
        guard let v = try? JSONValue.parse(text), v["id"]?.string != nil, v["when"] != nil else { return nil }
        if v["on"]?.bool == on { return text }
        let ms = (now.timeIntervalSince1970 * 1000).rounded()
        return v.setting("on", .bool(on)).setting("since", .number(ms)).pretty + "\n"
    }

    // MARK: what starts it

    static let dayNames: [(key: String, name: String)] = [("sun", "Sunday"), ("mon", "Monday"), ("tue", "Tuesday"), ("wed", "Wednesday"),
                                                          ("thu", "Thursday"), ("fri", "Friday"), ("sat", "Saturday")]

    /// "an email from Ms Rao about worksheet with a file comes in", "every weekday at 18:00": the laptop's words
    public static func whenWords(_ when: JSONValue, _ subject: (String) -> String) -> String {
        func word(_ k: String) -> String { when[k]?.string ?? "" }
        let about: String = word("about").isEmpty ? "" : " about " + word("about")
        switch word("kind") {
        case "mail":
            let from: String = word("from").isEmpty ? "" : " from " + word("from")
            let files: String = when["files"]?.bool == true ? " with a file" : ""
            return "an email\(from)\(about)\(files) comes in"
        case "whatsapp": return "\(word("chat")) writes on WhatsApp\(about)"
        case "file": return "a new file\(about) lands in \(subject(word("subject")))"
        default: return "\(dayWords(when)) at \(word("at"))"
        }
    }

    static func dayWords(_ when: JSONValue) -> String {
        if let n = when["monthday"]?.number { return "on day \(Int(n)) of every month" }
        if let l = when["days"]?.array {
            let names = l.compactMap(\.string).map { d in dayNames.first { $0.key == d }?.name ?? "Sunday" }
            return "every " + names.joined(separator: ", ")
        }
        return when["days"]?.string == "weekdays" ? "every weekday" : "every day"
    }

    static func falls(_ when: JSONValue, _ c: DateComponents) -> Bool {
        if let n = when["monthday"]?.number { return c.day == Int(n) }
        guard let w = c.weekday else { return false }
        if let l = when["days"]?.array { return l.contains(.string(dayNames[w - 1].key)) }
        return when["days"]?.string == "weekdays" ? (2...6).contains(w) : true
    }

    /// the next time a timed one runs after `now`, "2026-12-27 18:00"
    static func next(_ when: JSONValue, after now: Date, _ calendar: Calendar) -> String? {
        let at = (when["at"]?.string ?? "").split(separator: ":").compactMap { Int($0) }
        guard at.count == 2, (0...23).contains(at[0]), (0...59).contains(at[1]) else { return nil }
        for n in 0...62 {
            guard let day = calendar.date(byAdding: .day, value: n, to: now) else { continue }
            let c = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            guard falls(when, c), let t = calendar.date(bySettingHour: at[0], minute: at[1], second: 0, of: day), t > now else { continue }
            return String(format: "%04d-%02d-%02d %02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, at[0], at[1])
        }
        return nil
    }
}
