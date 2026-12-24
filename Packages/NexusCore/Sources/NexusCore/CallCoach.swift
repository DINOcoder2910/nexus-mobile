import Foundation

/// The Coach in Live help (Sources/Recordings/LiveCoach.swift), without its screen: which call plan is picked, what a question to the
/// laptop holds (`meetingCoach`, nexus desktop/backend/src/coach.rs), what its answer changes, and what folds under Earlier.
/// One question at a time; an answer to a question that was dropped (Coach off, another plan, another call) changes nothing.
public struct CallCoach: Equatable, Sendable {
    /// A call plan as `callPlans` lists it (`calls/<day> <title>.md` in the data folder).
    public struct Plan: Equatable, Identifiable, Sendable {
        public var path: String
        public var title: String
        public var made: String
        public var forWhat: String
        public var want: String
        public var used: Bool
        public var id: String { path }

        public init(path: String, title: String, made: String = "", forWhat: String = "", want: String = "", used: Bool = false) {
            self.path = path; self.title = title; self.made = made; self.forWhat = forWhat; self.want = want; self.used = used
        }

        public init?(json: JSONValue) {
            guard let path = json["path"]?.string, !path.isEmpty else { return nil }
            let title = json["title"]?.string ?? ""
            self.init(path: path, title: title.isEmpty ? path : title, made: json["made"]?.string ?? "", forWhat: json["for"]?.string ?? "",
                      want: json["want"]?.string ?? "", used: !(json["used"]?.array ?? []).isEmpty)
        }
    }

    public struct Line: Equatable, Sendable {
        public var i: Int
        public var who: String
        public var text: String
        public init(i: Int, who: String, text: String) { self.i = i; self.who = who; self.text = text }
    }

    public struct Note: Equatable, Sendable {
        public var at: Double
        public var text: String
        public init(at: Double, text: String) { self.at = at; self.text = text }
    }

    /// What the card shows.
    public struct Tip: Equatable, Identifiable, Sendable {
        public var id: Int
        public var say = ""
        public var why = ""
        public var answer = ""
        public var about = ""
        public var watch = ""
        /// what to say, the answer first
        public var words: String { [answer, say].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// Something he wants from the call; `done` once the others agreed to it.
    public struct Want: Equatable, Identifiable, Sendable {
        public var text: String
        public var done: Bool
        public var id: String { text }
    }

    public struct Question: Equatable {
        public var number: Int
        public var args: JSONValue
    }

    static let before = 20
    static let most = 30
    static let toldMost = 6

    public private(set) var on = false
    public private(set) var plans: [Plan] = []
    /// the picked plan's path; nil is "No plan"
    public private(set) var picked: String?
    public private(set) var goal = ""
    public private(set) var tip: Tip?
    /// the lines shown before this one, newest first
    public private(set) var earlier: [Tip] = []
    public private(set) var wants: [Want] = []
    /// the laptop couldn't read the picked plan: it goes by the call alone
    public private(set) var planUnread = false
    /// a question was answered with the picked plan, so the plan was used in this call
    public private(set) var planUsed = false

    private var chosen = false
    private var told: [String] = []
    private var number = 0
    private var asking: Int?
    /// the lines before this one have been answered for
    private var from = 0
    /// how many lines there were when it last asked: the next question waits for another
    private var seen = 0
    private var askedTo = 0

    public init() {}

    public var plan: Plan? { plans.first { $0.path == picked } }

    // MARK: the switch and what the call is for

    /// Coach on, `lines` lines into the call: the last few are what it answers first.
    public mutating func turnOn(lines: Int) {
        on = true
        drop()
        from = max(0, lines - 4)
        seen = 0
    }

    public mutating func turnOff() {
        on = false
        drop()
    }

    /// The question on its way is forgotten: its answer comes too late.
    private mutating func drop() {
        asking = nil
        seen = 0
    }

    /// The plans are here. One is picked already unless he picked for himself.
    public mutating func setPlans(_ list: [Plan], event: String?, today: String, yesterday: String, usedHere: Set<String> = []) {
        plans = list
        for i in plans.indices where usedHere.contains(plans[i].path) { plans[i].used = true }
        guard !chosen else { return }
        let p = CallCoach.pick(plans, event: event, today: today, yesterday: yesterday)
        if p?.path != picked { take(p?.path) }
    }

    /// The plan made for this event, else the newest made today or yesterday that no recording has used.
    public static func pick(_ plans: [Plan], event: String?, today: String, yesterday: String) -> Plan? {
        let e = " " + bare(event ?? "") + " "
        let mine = plans.first { p in
            let f = bare(p.forWhat)
            return f.count >= 3 && e.contains(" " + f + " ")
        }
        return mine ?? plans.first { !$0.used && ($0.made == today || $0.made == yesterday) }
    }

    /// He picked a plan, or "No plan" (nil).
    public mutating func choose(_ path: String?) {
        chosen = true
        if path != picked { take(path) }
    }

    private mutating func take(_ path: String?) {
        picked = path
        planUnread = false
        planUsed = false
        drop()
        setWants(plan.map { $0.want.isEmpty ? [] : [$0.want] } ?? [])
    }

    /// The plan's wants, a line each (`wants(in:)` when the file is on this device). What was ticked stays ticked.
    public mutating func setWants(_ list: [String]) {
        let ticked = wants.filter { $0.done }.map { CallCoach.bare($0.text) }
        wants = []
        for t in list where !wants.contains(where: { $0.text == t }) {
            wants.append(Want(text: t, done: ticked.contains(CallCoach.bare(t))))
        }
    }

    public mutating func setGoal(_ text: String) { goal = text }

    // MARK: asking

    /// The next question: the lines not answered for yet, when there is a new one and none is on its way.
    public mutating func next(_ lines: [Line], notes: [Note]) -> Question? {
        guard on, asking == nil, lines.count > from, lines.count > seen else { return nil }
        let first = max(from, lines.count - CallCoach.most)
        number += 1
        asking = number
        seen = lines.count
        askedTo = lines.count
        var o: [(String, JSONValue)] = [("lines", .array(lines[first...].map(CallCoach.json)))]
        if first > 0 { o.append(("before", .array(lines[max(0, first - CallCoach.before)..<first].map(CallCoach.json)))) }
        if let p = picked { o.append(("plan", .string(p))) }
        let g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        if !g.isEmpty { o.append(("goal", .string(g))) }
        if !told.isEmpty { o.append(("told", .array(told.map { .string($0) }))) }
        if !notes.isEmpty {
            o.append(("notes", .array(notes.map { .object([("at", .number($0.at)), ("text", .string($0.text))]) })))
        }
        return Question(number: number, args: .object(o))
    }

    private static func json(_ l: Line) -> JSONValue {
        .object([("i", .number(Double(l.i))), ("who", .string(l.who)), ("text", .string(l.text))])
    }

    /// The answer to question `n`; false when it came too late and changed nothing. Nothing in it: what shows stays.
    @discardableResult
    public mutating func answered(_ n: Int, _ r: JSONValue) -> Bool {
        guard on, asking == n else { return false }
        asking = nil
        from = askedTo
        planUnread = r["noPlan"]?.bool == true
        if picked != nil && !planUnread { planUsed = true }
        func f(_ k: String) -> String { (r[k]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        for d in r["done"]?.array ?? [] { if let t = d.string { tick(t) } }
        let new = Tip(id: n, say: f("say"), why: f("why"), answer: f("answer"), about: f("about"), watch: f("watch"))
        if new.words.isEmpty {
            // a warning alone goes on the line that shows
            guard !new.watch.isEmpty else { return true }
            if tip == nil { tip = new } else { tip?.watch = new.watch }
            return true
        }
        if let old = tip, !old.words.isEmpty { earlier.insert(old, at: 0) }
        tip = new
        for t in [new.answer, new.say] where !t.isEmpty { told.append(t) }
        told = Array(told.suffix(CallCoach.toldMost))
        return true
    }

    /// Question `n` got no answer: its lines go again with the next new one.
    @discardableResult
    public mutating func failed(_ n: Int) -> Bool {
        guard on, asking == n else { return false }
        asking = nil
        return true
    }

    private mutating func tick(_ text: String) {
        let b = CallCoach.bare(text)
        guard !b.isEmpty else { return }
        let i = wants.firstIndex { CallCoach.bare($0.text) == b }
            ?? wants.firstIndex { let w = CallCoach.bare($0.text); return b.count >= 8 && w.count >= 8 && (w.contains(b) || b.contains(w)) }
        if let i { wants[i].done = true } else { wants.append(Want(text: text, done: true)) }
    }

    /// The letters and digits alone, to tell whether two lines are the same words.
    static func bare(_ t: String) -> String {
        t.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    // MARK: the plan's file

    /// The lines under a plan's "What I want" (the headings callplan.rs takes), without their list marks.
    public static func wants(in text: String) -> [String] {
        var out: [String] = []
        var inside = false
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("#") {
                let h = l.drop { $0 == "#" || $0 == " " }.lowercased()
                inside = h.hasPrefix("what i want") || h.hasPrefix("want") || h.hasPrefix("goal")
                continue
            }
            guard inside else { continue }
            for mark in ["- ", "* ", "+ "] where l.hasPrefix(mark) { l = String(l.dropFirst(2)); break }
            for box in ["[ ] ", "[x] "] where l.hasPrefix(box) { l = String(l.dropFirst(4)); break }
            l = l.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            if !l.isEmpty { out.append(l) }
        }
        return Array(out.prefix(8))
    }

    // MARK: when no computer answers

    /// Plain words for why Coach got no answer, from what each computer asked said. One that is too old says so (meeting.rs
    /// `live_relay`: "Nexus doesn't answer meetingCoach for live help."), whatever the next one said.
    public static func problem(_ said: [String]) -> String {
        let old = said.contains { $0.contains("doesn't answer") || $0.contains("unknown command") }
        if old { return "Nexus on the laptop needs its update before Coach can answer." }
        return said.last ?? "No computer answered: open Nexus on the Duo or the G14."
    }
}
