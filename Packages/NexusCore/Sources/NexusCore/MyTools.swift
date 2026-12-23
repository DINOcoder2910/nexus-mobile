import Foundation

// Your tools (nexus docs/data-format.md "Your tools"; backend mytools.rs through SharedBackend; the screens are Sources/MyTools): small
// tools Claude writes from his words, each a page that runs on his data. What a tool may read or change is the backend's say; here are
// the shapes the screens draw, what a tool's page may say to the app, and what undo and redo step through.

/// One tool, as the backend's `myTools` and `myTool` give it.
public struct MyTool: Identifiable, Equatable, Sendable {
    /// What he asked for one version, and what Claude said it made.
    public struct Ask: Identifiable, Equatable, Sendable {
        public let version: Int
        public let at: String
        public let text: String
        public let say: String
        public var id: Int { version }
    }

    public let id: String
    public let name: String
    public let about: String
    public let icon: String
    /// what it reads and what it can change, as he sees them called ("Your tasks", "Tick a task")
    public let reads: [String]
    public let changes: [String]
    public let edited: String
    public let asks: [Ask]

    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, !id.isEmpty else { return nil }
        self.id = id
        name = v["name"]?.string ?? id
        about = v["about"]?.string ?? ""
        icon = v["icon"]?.string ?? ""
        reads = (v["reads"]?.array ?? []).compactMap { $0["label"]?.string }
        changes = (v["changes"]?.array ?? []).compactMap { $0["label"]?.string }
        edited = v["edited"]?.string ?? ""
        var list: [Ask] = []
        for a in v["asks"]?.array ?? [] {
            list.append(Ask(version: Int(a["v"]?.number ?? 0), at: a["at"]?.string ?? "", text: a["text"]?.string ?? "", say: a["say"]?.string ?? ""))
        }
        asks = list
    }

    /// What it can reach, in a sentence or two (the laptop's Change panel says the same).
    public var can: String {
        let r = reads.isEmpty ? "It reads nothing of yours." : "It reads \(Self.listed(reads))."
        let c = changes.isEmpty ? "It changes nothing in Nexus." : "When you press something it can \(Self.listed(changes)), each with Undo."
        return r + " " + c
    }

    /// "Your exams", "Your tracked time" → "your exams and your tracked time"
    static func listed(_ labels: [String]) -> String {
        let l = labels.map { $0.prefix(1).lowercased() + $0.dropFirst() }
        guard l.count > 1, let last = l.last else { return l.first ?? "" }
        return l.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The SF Symbol for the icon Claude picked (mytools.rs ICONS).
    public var symbol: String { Self.symbols[icon] ?? "square.grid.2x2" }
    static let symbols: [String: String] = [
        "grid4": "square.grid.2x2", "calendar": "calendar", "clock": "clock", "gauge": "gauge.with.needle", "flag": "flag", "cap": "graduationcap",
        "cards": "rectangle.on.rectangle.angled", "pages": "doc.on.doc", "sliders": "slider.horizontal.3", "leaf": "leaf", "bookmark": "bookmark",
        "coin": "indianrupeesign.circle", "globe": "globe", "flask": "flask", "atom": "atom", "shapes": "square.on.circle", "music": "music.note",
        "users": "person.2", "home": "house", "star": "star", "moon": "moon", "lightbulb": "lightbulb", "history": "clock.arrow.circlepath", "write": "square.and.pencil",
    ]

    /// Asks that show what a tool can be (the laptop's, less the one that needs a mouse's drag on a small screen).
    public static let ideas = [
        "A countdown to each exam, with how much I have studied that subject this week",
        "Show my open tasks as a grid of urgent and important, and let me move them between days",
        "How many hours do I need a day to reach a weekly goal I set for each subject?",
        "A picker that suggests one short task when I say how many minutes I have",
    ]
}

/// What a tool's page says to the app (nexus desktop/src/mytools/runtime.js `post`). Anything else it says is nothing.
public enum MyToolMessage: Equatable, Sendable {
    /// where `nexus.open` may take him
    public enum Place: Equatable, Sendable {
        case task(String), subject(String), place(String)
    }

    case get(n: Int, what: String, with: JSONValue)
    case change(n: Int, list: JSONValue)
    case keep(JSONValue)
    case open(Place)
    case key(String, shift: Bool)
    case drew
    /// it stopped; `first`: before it had drawn anything
    case fail(String, first: Bool)

    static let places: Set<String> = ["today", "planner", "tasks", "calendar"]

    public init?(_ text: String) {
        guard let m = try? JSONValue.parse(text), m["nexusTool"]?.number == 1, let type = m["type"]?.string else { return nil }
        func object(_ v: JSONValue?) -> JSONValue { v?.object == nil ? .object([]) : v ?? .object([]) }
        let n = m["n"]?.number.flatMap { Int(exactly: $0) }
        switch type {
        case "get":
            guard let n, let what = m["what"]?.string else { return nil }
            self = .get(n: n, what: what, with: object(m["with"]))
        case "do":
            guard let n else { return nil }
            self = .change(n: n, list: .array(m["do"]?.array ?? []))
        case "keep": self = .keep(object(m["kept"]))
        case "open":
            let to = m["to"]
            if let t = to?["task"]?.string { self = .open(.task(t)) }
            else if let s = to?["subject"]?.string { self = .open(.subject(s)) }
            else if let p = to?["place"]?.string, Self.places.contains(p) { self = .open(.place(p)) }
            else { return nil }
        case "key":
            guard let k = m["key"]?.string else { return nil }
            self = .key(k.lowercased(), shift: m["shift"]?.bool == true)
        case "drew": self = .drew
        case "fail": self = .fail(String((m["error"]?.string ?? "").prefix(600)), first: m["first"]?.bool == true)
        default: return nil
        }
    }
}

/// Whether he is pressing something in the tool: a change or an opened page goes through only just after a real press (as long as a
/// browser counts one for, so a press that first reads something still can).
public struct PressGate: Sendable {
    public static let lasts: TimeInterval = 5
    private var last: Date?
    public init() {}
    public mutating func press(at t: Date = Date()) { last = t }
    public func open(at t: Date = Date()) -> Bool {
        guard let last else { return false }
        let since = t.timeIntervalSince(last)
        return since >= 0 && since < Self.lasts
    }
}

/// What undo and redo step through in one tool: the changes it made in Nexus and what it keeps for itself.
public struct MyToolSteps: Sendable {
    public enum Step: Equatable, Sendable {
        /// `list` is what the tool asked for, to do it again; `action` is it in History
        case change(list: JSONValue, action: String)
        case keep(before: JSONValue, after: JSONValue)
    }

    public private(set) var done: [Step] = []
    public private(set) var undone: [Step] = []
    private var typed: Date?
    public init() {}

    public mutating func changed(_ list: JSONValue, action: String) {
        done.append(.change(list: list, action: action))
        undone = []
        typed = nil
    }

    /// What it keeps changed. Typing is one step, not one a letter: a change soon after the last joins it.
    public mutating func kept(_ before: JSONValue, _ after: JSONValue, at t: Date = Date()) {
        if case .keep(let first, _)? = done.last, let typed, t.timeIntervalSince(typed) < 1.2 {
            done[done.count - 1] = .keep(before: first, after: after)
        } else {
            done.append(.keep(before: before, after: after))
            undone = []
        }
        typed = t
    }

    /// The step to take back: the last one, or the one History calls `action` (its toast's Undo). It moves to `undone`.
    public mutating func back(action: String? = nil) -> Step? {
        var at = done.count - 1
        if let action {
            at = done.lastIndex { if case .change(_, action) = $0 { return true }; return false } ?? -1
        }
        guard done.indices.contains(at) else { return nil }
        let s = done.remove(at: at)
        undone.append(s)
        typed = nil
        return s
    }

    /// The last step taken back, to do again. It is off `undone`; `redone` puts it on `done`.
    public mutating func again() -> Step? { undone.popLast() }
    public mutating func redone(_ s: Step) { done.append(s); typed = nil }
    /// A step that couldn't be taken back or done again goes where it was.
    public mutating func failed(back s: Step) { if undone.last == s { undone.removeLast() }; done.append(s) }
    public mutating func failed(again s: Step) { undone.append(s) }
}
