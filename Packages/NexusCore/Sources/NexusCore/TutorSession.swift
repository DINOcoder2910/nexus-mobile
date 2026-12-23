import Foundation

/// A tutor session, the same file as the laptop's `renderer/src/tutor/session.js` (nexus docs/data-format.md "Tutor sessions"): the
/// conversation is `tutor.json` beside a board's `board.json`, and what was drawn is ordinary board content. Either app carries a session
/// on: plan mode resumes its Claude Code session, API mode sends the earlier turns back (text only).
///
///     {"format": "nexus-tutor/1", "created": ISO, "title": "...", "subject"?: "<workstream id>", "sessionId": "<plan mode's session>" | null, "turns": [
///       {"at": ISO, "you": "what you asked", "reply": "Claude's reply as written (prose + <step> lines)", "mode": "plan" | "api",
///        "model": "...", "cost"?: dollars, "ms"?: until the first words}
///     ]}
///
/// `subject` (Dec 2026, optional): the class a session in notebooks/Tutor is studied under (the laptop's core/src/tutor/session.rs);
/// written after the title only when there is one, kept through every save.
public struct TutorSession: Equatable {
    public static let format = "nexus-tutor/1"
    public static let file = "tutor.json"
    public static let dir = "notebooks/Tutor"
    public static let historyTurns = 12

    public var created: String
    public var title: String
    /// The class (a workstream id) the session is studied under, if the laptop or the iPad gave it one.
    public var subject: String?
    public var sessionId: String?
    /// Each turn as its JSON object, so fields this app doesn't know are kept.
    public var turns: [JSONValue]

    public init(at: Date = Date(), title: String = "") {
        created = TutorSession.iso(at); self.title = title; subject = nil; sessionId = nil; turns = []
    }

    /// "2026-11-11T09:05:00.000Z", as JavaScript's toISOString.
    public static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// A few words of the first question, safe as a folder name (at most 40 characters).
    public static func topic(_ words: String) -> String {
        let clean = words.replacingOccurrences(of: #"[\\/:*?"<>|#^\[\]{}]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var s = ""
        for w in clean.split(separator: " ") {
            let next = (s + " " + w).trimmingCharacters(in: .whitespaces)
            if next.count > 40 { break }
            s = next
        }
        while let l = s.last, l == "." || l == " " { s.removeLast() }
        return s
    }

    /// The board for a new session started at `d` about `words`; `taken` says whether a path is in use.
    public static func path(at d: Date, words: String, taken: (String) -> Bool = { _ in false }, dir: String = TutorSession.dir, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        func p2(_ n: Int?) -> String { String(format: "%02d", n ?? 0) }
        let stamp = "\(c.year ?? 2000)-\(p2(c.month))-\(p2(c.day)) \(p2(c.hour))\(p2(c.minute))"
        let t = topic(words)
        let base = "\(dir)/\(stamp)\(t.isEmpty ? "" : " " + t)"
        for i in 1..<100 {
            let p = base + (i > 1 ? " (\(i))" : "") + ".board"
            if !taken(p) { return p }
        }
        return base + " \(Int(d.timeIntervalSince1970 * 1000)).board"
    }

    public struct Turn {
        public var at: Date
        public var you: String
        public var reply: String
        public var mode: String
        public var model: String?
        public var cost: Double?
        public var ms: Int?
        public var sessionId: String?
        public init(at: Date, you: String, reply: String, mode: String, model: String?, cost: Double? = nil, ms: Int? = nil, sessionId: String? = nil) {
            self.at = at; self.you = you; self.reply = reply; self.mode = mode; self.model = model; self.cost = cost; self.ms = ms; self.sessionId = sessionId
        }
    }

    @discardableResult
    public mutating func add(_ t: Turn) -> JSONValue {
        var o: [(String, JSONValue)] = [("at", .string(TutorSession.iso(t.at))), ("you", .string(t.you)), ("reply", .string(t.reply)),
                                        ("mode", .string(t.mode == "api" ? "api" : "plan")), ("model", t.model.map { .string($0) } ?? .null)]
        if let c = t.cost, c.isFinite { o.append(("cost", .number(TutorSteps.jsRound(c * 1e6) / 1e6))) }
        if let ms = t.ms { o.append(("ms", .number(Double(ms)))) }
        let turn = JSONValue.object(o)
        turns.append(turn)
        if let s = t.sessionId { sessionId = s }
        if title.isEmpty && !t.you.isEmpty { title = TutorSession.topic(t.you) }
        return turn
    }

    /// tutor.json's text: JSON.stringify(session, null, 1) and a newline, as the laptop writes it.
    /// The subject goes after the title only when there is one: a session without one is written as it always was.
    public var serialized: String {
        var o: [(String, JSONValue)] = [("format", .string(TutorSession.format)), ("created", .string(created)), ("title", .string(title))]
        if let sub = subject, !sub.isEmpty { o.append(("subject", .string(sub))) }
        let sid: JSONValue = sessionId.map { JSONValue.string($0) } ?? .null
        o.append(("sessionId", sid))
        o.append(("turns", .array(turns)))
        return JSONValue.object(o).indented(1) + "\n"
    }

    public struct Parsed {
        public var ok: Bool
        public var session: TutorSession
        public var fresh = false
        public var newer = false
        public var error: String?
    }

    /// Reads tutor.json; a missing or broken file is a fresh session (the board itself still opens), a newer format is not written.
    public static func parse(_ text: String?, at: Date = Date()) -> Parsed {
        guard let text else { return Parsed(ok: true, session: TutorSession(at: at), fresh: true) }
        guard let js = try? JSONValue.parse(text) else { return Parsed(ok: false, session: TutorSession(at: at), error: "tutor.json does not parse") }
        guard case .object = js else { return Parsed(ok: false, session: TutorSession(at: at), error: "tutor.json is not an object") }
        let fm = js["format"]?.string ?? ""
        if fm != format {
            return Parsed(ok: false, session: TutorSession(at: at), newer: fm.range(of: #"^nexus-tutor/\d+$"#, options: .regularExpression) != nil,
                          error: "tutor.json is " + (fm.isEmpty ? "not a tutor session" : fm))
        }
        var s = TutorSession(at: at)
        s.created = js["created"]?.string ?? iso(at)
        s.title = js["title"]?.string ?? ""
        let sub: String = (js["subject"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        s.subject = sub.isEmpty ? nil : sub
        s.sessionId = js["sessionId"]?.string
        s.turns = (js["turns"]?.array ?? []).filter { t in
            guard case .object = t else { return false }
            return !(t["you"]?.string ?? "").isEmpty || !(t["reply"]?.string ?? "").isEmpty
        }
        return Parsed(ok: true, session: s)
    }

    public func you(_ t: JSONValue) -> String { t["you"]?.string ?? "" }
    public func reply(_ t: JSONValue) -> String { t["reply"]?.string ?? "" }

    /// What Replay plays again (the laptop's tutorboard.js `replay`): each turn whose reply draws something, read again into its
    /// sentences and steps in order, gestures included (they are never saved on the board); marks on the screen left out.
    public func replayTurns() -> [[TutorEvent]] {
        turns.compactMap { t -> [TutorEvent]? in
            let r = TutorReader.read(reply(t))
            guard !r.steps.isEmpty else { return nil }
            return r.events.filter { e in if case .step(let s) = e { return s.on != "screen" }; return true }
        }
    }

    /// Replay from a line of the transcript (the laptop's `replay(path, { from })`): the turns to play (as `replayTurns`, and that turn
    /// even when it draws nothing) and where the voice starts: the index of that turn in the list and of its n-th sentence among its
    /// events (everything before is drawn at once, without the voice). nil when there is no such turn.
    public func replayFrom(turn: Int, n: Int) -> (turns: [[TutorEvent]], start: (turn: Int, event: Int))? {
        var out: [[TutorEvent]] = []
        var start: (turn: Int, event: Int)?
        for (i, t) in turns.enumerated() {
            let r = TutorReader.read(reply(t))
            guard !r.steps.isEmpty || i == turn else { continue }
            let events = r.events.filter { e in if case .step(let s) = e { return s.on != "screen" }; return true }
            if i == turn {
                var said = 0, at = events.count
                for (k, e) in events.enumerated() { if case .say = e { if said == max(0, n) { at = k; break }; said += 1 } }
                start = (out.count, at)
            }
            out.append(events)
        }
        guard let start else { return nil }
        return (out, start)
    }

    /// The transcript: each turn's question and the sentences of its answer.
    public func transcript() -> [(q: String, lines: [String])] {
        turns.map { t in
            let reply = reply(t).replacingOccurrences(of: #" \(stopped\)$"#, with: "", options: .regularExpression)
            let lines = TutorReader.read(reply).events.compactMap { e -> String? in if case .say(let s, _) = e { return s }; return nil }
            return (you(t), lines)
        }
    }

    /// One turn of the iPad's tutor chat: the question, the sentences of its answer, what it asked them to write next (its yourturn
    /// step), and whether the answer was stopped part way.
    public struct ChatTurn: Equatable {
        public let q: String
        public let lines: [String]
        public let yourTurn: String?
        public let stopped: Bool
        /// The model that answered ("claude-opus-…", "sonnet"), if the turn kept it.
        public var model: String? = nil
    }

    /// The chat: every turn, oldest first.
    public func chat() -> [ChatTurn] {
        turns.map { t in
            let raw = reply(t)
            let stopped = raw.range(of: #" \(stopped\)$"#, options: .regularExpression) != nil
            let text = raw.replacingOccurrences(of: #" \(stopped\)$"#, with: "", options: .regularExpression)
            var lines: [String] = []
            var ask: String?
            for e in TutorReader.read(text).events {
                switch e {
                case .say(let s, _): lines.append(s)
                case .step(let st): if st.type == "yourturn", let a = st.ask, !a.isEmpty { ask = a }
                case .drawing: break
                }
            }
            return ChatTurn(q: you(t), lines: lines, yourTurn: ask, stopped: stopped, model: t["model"]?.string)
        }
    }

    /// API mode: the earlier turns as messages (role, text), the newest `max`; the first is the user's.
    public func history(max: Int = TutorSession.historyTurns) -> [(role: String, text: String)] {
        turns.suffix(max).flatMap { t -> [(role: String, text: String)] in
            [("user", you(t).isEmpty ? "(no words)" : you(t)), ("assistant", reply(t).isEmpty ? "(no reply)" : reply(t))]
        }
    }

    /// Plan mode resumes its Claude Code session when the last turn was in plan mode.
    public var planResume: String? {
        guard let last = turns.last, last["mode"]?.string == "plan", let s = sessionId else { return nil }
        return s
    }

    /// The conversation so far, for a plan mode turn that can't resume its session.
    public func recap(max: Int = TutorSession.historyTurns) -> String {
        let t = turns.suffix(max)
        guard !t.isEmpty else { return "" }
        return "The conversation so far in this tutoring session (you are carrying it on):\n"
            + t.map { "Student: \(you($0))\nYou: \(reply($0))" }.joined(separator: "\n\n")
    }

    /// Everything the tutor drew in this session, read back from the replies (for "already on the board").
    public var steps: [TutorStep] { turns.flatMap { TutorReader.read(reply($0)).steps } }
}

/// What the tutor's Claude is told. The system prompt is the core's (nexus core tutor/prompt.rs), so the iPad's tutor teaches as the
/// laptop's does; here is each turn's text: the tutor sees the part of the board on screen (a picture with a coordinate grid, and the
/// handwriting read from it) instead of a screenshot.
public enum TutorPrompt {
    /// The laptop's system prompt.
    public static func system(name: String = "", stepsGuide: String = TutorSteps.prompt) -> String { RustCore.systemPrompt(name: name, stepsGuide: stepsGuide) }

    /// The iPad's: the tutor button instead of a key, the board on screen instead of a screenshot. The same every turn (so it caches).
    public static func iPadSystem(name: String = "") -> String { RustCore.iPadSystemPrompt(name: name) }

    /// The tutor strip's ways of asking (the laptop's bar, prompt.js turnText), as tags at the top of an iPad turn. interrupted: what
    /// they had heard of the answer they cut off (nil: not cut off); check: what the last turn asked them to write (Check my work);
    /// selection: the box of what they selected or circled, in the turn's coordinates.
    public struct Asking: Equatable {
        public var interrupted: String?
        public var hints = false
        public var check: String?
        public var practice = false
        public var selection: TutorBox?
        public init(interrupted: String? = nil, hints: Bool = false, check: String? = nil, practice: Bool = false, selection: TutorBox? = nil) {
            self.interrupted = interrupted; self.hints = hints; self.check = check; self.practice = practice; self.selection = selection
        }
    }

    static func askingParts(_ a: Asking) -> (before: [String], after: [String]) {
        var before: [String] = [], after: [String] = []
        if let said = a.interrupted {
            before.append("<interrupted>They cut your last answer off." + (said.isEmpty ? " They had heard none of it." : " They had heard up to: \"" + String(said.suffix(600)) + "\"") + "</interrupted>")
        }
        if let ask = a.check {
            after.append("<check>The picture attached is their board now, with what they wrote. Your last turn asked: \"" + String((ask.isEmpty ? "the next step" : ask).prefix(200)) + "\". Check it.</check>")
        } else if let s = a.selection {
            after.append("<selection>They selected or circled the part of the board at " + boxText(s) + ": \"this\" and \"here\" mean it.</selection>")
        }
        if a.hints { after.append("<hints>Hints only: the one next hint, never the answer.</hints>") }
        if a.practice { after.append("<practice>Give them one practice problem like this one.</practice>") }
        return (before, after)
    }

    /// One thing read on the board: handwriting (Vision) or a typed block, with its box in the turn's coordinates.
    public struct Seen: Equatable {
        public var text: String
        public var box: TutorBox
        public init(text: String, box: TutorBox) { self.text = text; self.box = box }
    }

    static func boxText(_ b: TutorBox) -> String { "[" + [b.x, b.y, b.w, b.h].map { String(Int(TutorSteps.jsRound($0))) }.joined(separator: ", ") + "]" }

    /// The text of one iPad turn. view: the part of the board on screen, in the turn's coordinates, when its picture goes with the turn.
    public static func iPadTurn(words: String, board: String = "", view: TutorBox? = nil, handwriting: [Seen] = [], typed: [Seen] = [], recap: String = "", asking: Asking = Asking()) -> String {
        var parts: [String] = []
        if !recap.isEmpty { parts.append(recap) }
        let tags = askingParts(asking)
        parts += tags.before
        if !board.isEmpty { parts.append("<board>\nAlready on the board (yours, from earlier turns):\n" + String(board.prefix(4000)) + "\n</board>") }
        if let v = view {
            parts.append("<view>The picture is their board from x \(Int(TutorSteps.jsRound(v.x))) to \(Int(TutorSteps.jsRound(v.maxX))) and y \(Int(TutorSteps.jsRound(v.y))) to \(Int(TutorSteps.jsRound(v.maxY))) in this turn's coordinates.</view>")
            if !handwriting.isEmpty {
                parts.append("<handwriting>\nTheir handwriting, as read by the iPad (it may misread a word):\n"
                             + handwriting.prefix(60).map { "\"\($0.text)\" at \(boxText($0.box))" }.joined(separator: "\n") + "\n</handwriting>")
            }
            if !typed.isEmpty {
                parts.append("<typed>\nTheir typed text:\n" + typed.prefix(30).map { "\"\(String($0.text.prefix(300)))\" at \(boxText($0.box))" }.joined(separator: "\n") + "\n</typed>")
            }
        } else {
            parts.append("<view>No picture of the board this turn.</view>")
        }
        parts += tags.after
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(!w.isEmpty ? "They said: " + w : asking.check != nil ? "They asked you to check their work." : asking.practice ? "They asked for a practice problem." : view != nil ? "They held the button but said nothing you could hear. Say briefly what you see on their board that you could help with." : "They said nothing.")
        return parts.joined(separator: "\n\n")
    }

    /// Where a turn's (0, 0) goes on the board: beside the writing in view (to its right when there is room on screen, else below it),
    /// or near the top-left of the view on an empty one. visible: the board on screen; content: the boxes of what is on the board.
    /// `columns`: each PDF's pages. When a page is in view the turn always starts in a column beside the PDF, level with the top of
    /// the view (or of `level`, what he circled): never below the page, which on a long PDF is the next page, then the one after.
    public static func frame(visible v: TutorBox, content: [TutorBox], columns: [[TutorBox]] = [], level: Double? = nil, need: Double = 360, gap: Double = 48) -> [Double] {
        let inView = content.filter { $0.maxX > v.x && $0.x < v.maxX && $0.maxY > v.y && $0.y < v.maxY }
        // right of the widest page of each PDF with a page in view, and of anything in view beside it (his own margin notes)
        var right: Double = -.infinity
        var top: Double = .infinity
        for pages in columns {
            var widest: Double = -.infinity
            var shown = false
            for b in pages {
                widest = max(widest, b.maxX)
                if b.maxX > v.x && b.x < v.maxX && b.maxY > v.y && b.y < v.maxY { shown = true; top = min(top, b.y) }
            }
            if shown { right = max(right, widest) }
        }
        if right > -.infinity {
            for b in inView { right = max(right, b.maxX) }
            let y: Double = max(level ?? max(top, v.y + 20), v.y + 20)
            return [TutorSteps.jsRound(right + gap), TutorSteps.jsRound(y)]
        }
        guard var u = inView.first else { return [TutorSteps.jsRound(v.x + 40), TutorSteps.jsRound(v.y + 40)] }
        for b in inView.dropFirst() { u = u.union(b) }
        if v.maxX - u.maxX - gap >= need { return [TutorSteps.jsRound(u.maxX + gap), TutorSteps.jsRound(max(u.y, v.y + 20))] }
        return [TutorSteps.jsRound(max(u.x, v.x + 20)), TutorSteps.jsRound(u.maxY + gap)]
    }
}

extension JSONValue {
    /// JSON.stringify(value, null, indent): each array entry and object key on its own line, empty ones as [] and {}.
    public func indented(_ indent: Int = 1, level: Int = 0) -> String {
        let pad = String(repeating: " ", count: indent * (level + 1)), end = String(repeating: " ", count: indent * level)
        switch self {
        case .array(let a):
            if a.isEmpty { return "[]" }
            return "[\n" + a.map { pad + $0.indented(indent, level: level + 1) }.joined(separator: ",\n") + "\n" + end + "]"
        case .object(let o):
            if o.isEmpty { return "{}" }
            return "{\n" + o.map { kv -> String in
                var k = ""; JSONValue.quote(kv.0, &k)
                return pad + k + ": " + kv.1.indented(indent, level: level + 1)
            }.joined(separator: ",\n") + "\n" + end + "}"
        default: return text
        }
    }
}
