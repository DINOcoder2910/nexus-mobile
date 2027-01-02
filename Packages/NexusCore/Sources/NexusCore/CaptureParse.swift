import Foundation
import NexusRust

// The capture line, read as the laptop reads it: by the shared Rust core (nexus core/src/capture.rs, the laptop's taskparse.js,
// dates.js and captureland.js's "@fri"), so a line means the same on every device. "physics hw sheet by fri; q1-5 by thu on wed
// 45m" is a task titled "physics hw sheet", due Friday, with a subtask "q1-5" due Thursday, planned Wednesday, 45 minutes. The
// grammar is in taskparse.js's head comment. This file reads the core's answer into Swift types and keeps the parts that need the
// iPad's own folder: which workstream the words name and where the line lands (vindex.js matchCapture, captureland.js), and the
// preview's wording (capturechips.js).
//
// Positions (spans, ignore) count Characters of the typed text here; the core counts UTF-16 units (as the JS does), and `parse`
// converts both ways. Facts come out in the shapes the files use: due "YYYY-MM-DD", plan ["YYYY-MM-DD" or "YYYY-MM-DD HH:MM"],
// est "1h30m".

// MARK: - What a parse returns

public struct CaptureRepeat: Equatable {
    /// "day", "weekdays" or "week", or a longer one ("2 weeks", "month", "year": Repeat.swift)
    public var freq: String
    /// "mon" ... "sun" for "every mon", else nil
    public var on: String?
    /// the first day of a longer one, where it counts from
    public var from: String?
    public init(freq: String, on: String? = nil, from: String? = nil) { self.freq = freq; self.on = on; self.from = from }
    /// as the task's own repeat (`on` is one day, or several: "mon, thu")
    public var rule: Repeat { Repeat(freq: freq, on: on.map { [$0] } ?? [], from: from) }
}

public struct CaptureWaiting: Equatable {
    public var on: String
    public var since: String
    public init(on: String, since: String) { self.on = on; self.since = since }
}

public struct CaptureFacts: Equatable {
    public var due: String?
    public var key = false
    /// "YYYY-MM-DD" or "YYYY-MM-DD HH:MM", as the files write a plan
    public var plan: [String] = []
    /// as the laptop writes it: "45m", "2h", "1h30m"
    public var est: String?
    public var waiting: CaptureWaiting?
    public var every: CaptureRepeat?
    public var tags: [String] = []
    /// a week or a month instead of a day: "this week" is `week 2026-12-14` (Sometime.swift; the core reads it)
    public var sometime: String?
    /// whom to ask it when you next meet them (AskNext.swift); nil from a core older than that
    public var ask: String?
    public init() {}

    public var planEntries: [PlanEntry] { plan.compactMap { PlanEntry($0) } }
}

public struct CaptureFlag: Equatable {
    public enum Code: String {
        /// a time typed on a deadline (deadlines are whole days)
        case timeDropped = "time-dropped"
        /// sat / sun / may / mar kept as a word
        case ambiguous
        /// a deadline before today
        case pastDate = "past-date"
        case noTitle = "no-title"
    }
    public var code: Code
    public var text: String?
    public var time: String?
    public var date: String?
    public init(code: Code, text: String? = nil, time: String? = nil, date: String? = nil) {
        self.code = code; self.text = text; self.time = time; self.date = date
    }
}

/// Where a fact was typed: Characters `start..<end` of the line. `part` 0 is the task, 1... its subtasks.
public struct CaptureSpan: Equatable {
    public enum Kind: String {
        case due, plan, time, dropped, est, key, every, waiting, tag
        /// whom to ask it next time
        case ask
        /// the #tag naming the workstream
        case ws
        /// a `;` that starts a subtask
        case sub
    }
    public var start: Int
    public var end: Int
    public var kind: Kind
    public var part: Int
    public var tag: String?
    public init(start: Int, end: Int, kind: Kind, part: Int = 0, tag: String? = nil) {
        self.start = start; self.end = end; self.kind = kind; self.part = part; self.tag = tag
    }
}

/// A part of the line the user took back (the laptop's Backspace on a highlight): its words are plain title words, never read or
/// matched. Kind `.sub`: the `;` there does not split; `.key`: only the ★ mark there.
public struct CaptureIgnore: Equatable {
    public var start: Int
    public var end: Int
    public var kind: CaptureSpan.Kind
    public init(start: Int, end: Int, kind: CaptureSpan.Kind) { self.start = start; self.end = end; self.kind = kind }
}

public struct CaptureSubtask: Equatable {
    public var ok: Bool
    public var title: String
    public var facts: CaptureFacts
    public var flags: [CaptureFlag]
}

public struct CaptureParsed: Equatable {
    public enum Kind: String { case empty, claude, palette, task }
    public var kind: Kind
    /// the line, for `.claude` and `.palette`
    public var text = ""
    /// there is a title to add
    public var ok = false
    public var title = ""
    public var facts = CaptureFacts()
    public var subtasks: [CaptureSubtask] = []
    public var flags: [CaptureFlag] = []
    /// the words left for workstream matching (matched words stay in the title; quoted words never match)
    public var matchText = ""
    /// every #tag typed, the workstream one included
    public var matchTags: [String] = []
    /// the #tag that names a workstream (it left `facts.tags`), or nil
    public var workstreamTag: String?
    public var spans: [CaptureSpan] = []

    public init(kind: Kind) { self.kind = kind }
    /// The subtasks that have a title (the ones to add).
    public var subtasksToAdd: [CaptureSubtask] { subtasks.filter(\.ok) }
}

// MARK: - The parser (the core's)

public enum CaptureParse {
    /// The laptop's parseTask. `today` "YYYY-MM-DD"; `plan`: the day a context plans the task for (a typed planned day replaces it);
    /// `workstreamTag(tag)`: true when a #tag names a workstream (the first such tag leaves `facts.tags` and becomes `workstreamTag`);
    /// `commands` false reads a leading / or > as part of a task (the iPad has no Claude panel or palette). "@fri" reads as "by fri".
    public static func parse(_ text: String, today: String, plan: String? = nil, workstreamTag: ((String) -> Bool)? = nil,
                             ignore: [CaptureIgnore] = [], commands: Bool = true) -> CaptureParsed {
        let at = Units(text)
        let ign = "[" + ignore.map { g in
            "{\"start\":\(at.u16(g.start)),\"end\":\(at.u16(g.end)),\"kind\":\"\(g.kind.rawValue)\"}"
        }.joined(separator: ",") + "]"
        var raw = RustCore.capture(text, today: today, plan: plan, ignore: ign, commands: commands)
        // which #tags name a workstream is the folder's to say: ask again with those (the core takes the first)
        if let wt = workstreamTag {
            let ws = (raw["facts"]?["tags"]?.array ?? []).compactMap(\.string).filter(wt)
            if !ws.isEmpty { raw = RustCore.capture(text, today: today, plan: plan, workstreamTags: ws, ignore: ign, commands: commands) }
        }
        return read(raw, text: text, at: at)
    }

    /// The laptop's captureland.parseLine: `parse` with the folder deciding which #tag names a workstream. "@fri" (only at a word's
    /// start, so "bob@x.com" is left alone) reads as "by fri"; spans and `ignore` stay in the typed text's positions.
    public static func parseLine(_ text: String, in snapshot: Snapshot?, today: String, plan: String? = nil,
                                 ignore: [CaptureIgnore] = [], commands: Bool = true) -> CaptureParsed {
        var wt: ((String) -> Bool)?
        if let snap = snapshot { wt = { (t: String) -> Bool in tagWorkstream(t, in: snap) != nil } }
        return parse(text, today: today, plan: plan, workstreamTag: wt, ignore: ignore, commands: commands)
    }

    /// "4pm", "4:30pm", "at 16:00" -> "HH:MM".
    public static func timeOf(_ s: String) -> String? { captureTimeOf(text: s) }
    /// "1h30", "90 min", "~2h" -> minutes.
    public static func estimateOf(_ s: String) -> Int? { captureEstimateOf(text: s).map { Int($0) } }
    /// 90 -> "1h30m".
    public static func estToken(_ minutes: Int) -> String? { captureEstToken(minutes: Int64(minutes)) }
    /// "tomorrow", "next fri", "in 3 weeks", "12 nov", "3/12" (3 December), "eow" ... -> "YYYY-MM-DD" from `today`, else nil.
    public static func parseNaturalDate(_ input: String, today: String) -> String? { captureNaturalDate(text: input, today: today) }

    /// Character positions of the typed line and the core's UTF-16 ones, both ways.
    struct Units {
        /// u16[i]: where the i-th Character starts in UTF-16 units (one more at the end)
        let starts: [Int]
        init(_ text: String) {
            var s = [0]
            for c in text { s.append(s[s.count - 1] + c.utf16.count) }
            starts = s
        }
        func u16(_ ch: Int) -> Int { starts[max(0, min(starts.count - 1, ch))] }
        /// the Character a UTF-16 position falls in (`end`: the one after, unless it starts there)
        func ch(_ u: Int, end: Bool = false) -> Int {
            var lo = 0, hi = starts.count - 1
            while lo < hi { let m = (lo + hi + 1) / 2; if starts[m] <= u { lo = m } else { hi = m - 1 } }
            return end && starts[lo] < u ? lo + 1 : lo
        }
    }

    static func read(_ v: JSONValue, text: String, at: Units) -> CaptureParsed {
        switch v["kind"]?.string {
        case "task": break
        case "claude", "palette":
            var p = CaptureParsed(kind: v["kind"]?.string == "claude" ? .claude : .palette); p.text = v["text"]?.string ?? ""; return p
        default: return CaptureParsed(kind: .empty)
        }
        var out = CaptureParsed(kind: .task)
        out.ok = v["ok"]?.bool ?? false
        out.title = v["title"]?.string ?? ""
        out.facts = facts(v["facts"])
        out.flags = flags(v["flags"])
        out.subtasks = (v["subtasks"]?.array ?? []).map { s in
            CaptureSubtask(ok: s["ok"]?.bool ?? false, title: s["title"]?.string ?? "", facts: facts(s["facts"]), flags: flags(s["flags"]))
        }
        out.matchText = v["match"]?["text"]?.string ?? ""
        out.matchTags = (v["match"]?["tags"]?.array ?? []).compactMap(\.string)
        out.workstreamTag = v["match"]?["workstreamTag"]?.string
        out.spans = (v["spans"]?.array ?? []).compactMap { s in
            guard let k = s["kind"]?.string.flatMap(CaptureSpan.Kind.init(rawValue:)) else { return nil }
            let a = Int(s["start"]?.number ?? 0), b = Int(s["end"]?.number ?? 0)
            return CaptureSpan(start: at.ch(a), end: at.ch(b, end: true), kind: k, part: Int(s["part"]?.number ?? 0), tag: s["tag"]?.string)
        }
        return out
    }

    static func facts(_ v: JSONValue?) -> CaptureFacts {
        var f = CaptureFacts()
        f.due = v?["due"]?.string
        f.key = v?["key"]?.bool ?? false
        f.plan = (v?["plan"]?.array ?? []).compactMap(\.string)
        f.est = v?["est"]?.string
        if let w = v?["waiting"], let on = w["on"]?.string { f.waiting = CaptureWaiting(on: on, since: w["since"]?.string ?? "") }
        if let e = v?["every"], let freq = e["freq"]?.string { f.every = CaptureRepeat(freq: freq, on: e["on"]?.string, from: e["from"]?.string) }
        f.tags = (v?["tags"]?.array ?? []).compactMap(\.string)
        f.sometime = v?["sometime"]?.string
        f.ask = v?["ask"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        return f
    }

    static func flags(_ v: JSONValue?) -> [CaptureFlag] {
        (v?.array ?? []).compactMap { x in
            guard let c = x["code"]?.string.flatMap(CaptureFlag.Code.init(rawValue:)) else { return nil }
            return CaptureFlag(code: c, text: x["text"]?.string, time: x["time"]?.string, date: x["date"]?.string)
        }
    }

    // plain day arithmetic for the preview's words (no Calendar, no time zone): days since 1970-01-01, and back
    static func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    static func dayNumber(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }
    static func civil(_ n: Int) -> (y: Int, m: Int, d: Int) {
        let z = n + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }
    static func isoOf(_ y: Int, _ m: Int, _ d: Int) -> String {
        let ys = String(y)
        return String(repeating: "0", count: max(0, 4 - ys.count)) + ys + "-" + pad2(m) + "-" + pad2(d)
    }
    static func isoOf(_ n: Int) -> String { let c = civil(n); return isoOf(c.y, c.m, c.d) }
    static func partsOf(_ iso: String) -> (y: Int, m: Int, d: Int)? {
        let p = iso.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        return (y, m, d)
    }
}

// MARK: - Which workstream the words name (vindex.js matchCapture, captureland.js)

public struct CaptureCandidate: Equatable {
    public var workstream: Workstream
    /// "fullname", "id", "alias", "name", "start" or "group"
    public var how: String
    /// the words it matched, in the order typed
    public var words: [String]
}

public struct CaptureMatch: Equatable {
    /// the best match, or nil (the Inbox)
    public var workstream: Workstream?
    /// the others, best first
    public var alternatives: [Workstream]
    public var matches: [CaptureCandidate]
}

public struct CaptureLanding: Equatable {
    public enum How: String { case tag, words, context, inbox }
    /// where it goes; nil = the Inbox
    public var workstream: Workstream?
    public var how: How
    /// a guess from the words (the laptop draws its chip outlined)
    public var guessed: Bool { how == .words }
    /// the words the guess came from ("phys")
    public var from: String
    /// the task file it is written into
    public var file: String
    public var label: String
    /// the other places it could go, in the laptop's Tab order: the guess, workstreams sharing its first word, the last used, the Inbox (nil)
    public var alternatives: [Workstream?]
}

extension CaptureParse {
    /// everyday words that never match a name (or the start of one): "call the dentist" must not land in Theory of Knowledge.
    /// An id or alias still matches exactly.
    static let stopWords: Set<String> = Set(("the and for with from into onto over about this that these those then than are was were has have had not but all any "
        + "can get got one out our you your its his her him she they them who why how what when where which will would should could may might must "
        + "also just only very more most some such each both few now off too via per due ask buy see let put set use try").split(separator: " ").map(String.init))

    static func isAZ09(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
    /// a name's words: lower case, split on anything that is not a-z or 0-9
    static func nameWords(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: { !isAZ09($0) }).map(String.init)
    }
    /// The words of a line that can name a workstream: quoted runs, @, # and / words left out, ends trimmed to a-z 0-9.
    static func captureWords(_ text: String) -> [String] {
        let s = CaptureRx.replace(#""[^"]*"|“[^”]*”|'[^']*'(?=\s|$)"#, in: text, with: " ")
        return s.split(whereSeparator: { $0.isWhitespace }).compactMap { w -> String? in
            guard let f = w.first, f != "@", f != "#", f != "/" else { return nil }
            var c = Array(w.lowercased())
            while let x = c.first, !isAZ09(x) { c.removeFirst() }
            while let x = c.last, !isAZ09(x) { c.removeLast() }
            return c.isEmpty ? nil : String(c)
        }
    }

    /// Every workstream in sidebar order (groups in order, each group's workstreams).
    static func sidebar(_ s: Snapshot) -> [Workstream] { s.groups.flatMap { s.workstreams(in: $0) } }

    /// A group's `default:` workstream (an id in the group, or a folder name in it), or nil.
    public static func groupDefault(_ g: WorkGroup, in s: Snapshot) -> Workstream? {
        guard let d = g.defaultWorkstream, !d.isEmpty else { return nil }
        if let w = s.workstreams[d], w.group == g.id { return w }
        return s.workstreams.values.first { $0.folder == g.id + "/" + d }
    }

    /// Which workstream the words name: its id, an alias, its whole name, a word or the start of a word of its name (3 letters or
    /// more, not an everyday word); a group's id, label or the start of a word of its label names the group's default workstream.
    /// Whole words; the strongest kind of match, then the most words, then active ones, then the earliest word, then sidebar order.
    public static func matchCapture(_ text: String, in s: Snapshot) -> CaptureMatch {
        let words = captureWords(text)
        let all = sidebar(s)
        var order: [String: Int] = [:]
        for (k, w) in all.enumerated() where order[w.id] == nil { order[w.id] = k }
        struct Cand { var ws: Workstream; var tier: Int; var how: String; var words: Set<Int>; var first: Int }
        var cand: [String: Cand] = [:]
        var seen: [String] = []
        func add(_ ws: Workstream?, _ tier: Int, _ wi: Int, _ how: String) {
            guard let ws else { return }
            var c = cand[ws.id] ?? Cand(ws: ws, tier: 9, how: "", words: [], first: wi)
            if cand[ws.id] == nil { seen.append(ws.id) }
            if tier < c.tier { c.tier = tier; c.how = how }
            c.words.insert(wi); c.first = min(c.first, wi)
            cand[ws.id] = c
        }
        // a workstream's whole name typed out ("physics ia", "chemistry ee") is as explicit as its id, short words included
        for ws in all {
            let nw = nameWords(ws.name)
            guard nw.count >= 2, nw.count <= words.count else { continue }
            for i in 0...(words.count - nw.count) where (0..<nw.count).allSatisfy({ words[i + $0] == nw[$0] }) {
                for k in 0..<nw.count { add(ws, 0, i + k, "fullname") }
                break
            }
        }
        for (wi, w) in words.enumerated() {
            let loose = w.count >= 3 && !stopWords.contains(w)
            for ws in all {
                if ws.id.lowercased() == w { add(ws, 0, wi, "id") }
                else if ws.aliases.contains(where: { $0.lowercased() == w }) { add(ws, 0, wi, "alias") }
                else if loose {
                    let nw = nameWords(ws.name)
                    if nw.contains(w) { add(ws, 1, wi, "name") } else if nw.contains(where: { $0.hasPrefix(w) }) { add(ws, 2, wi, "start") }
                }
            }
            for g in s.groups {
                guard let def = groupDefault(g, in: s) else { continue }
                if g.id.lowercased() == w || g.label.lowercased() == w { add(def, 0, wi, "group") }
                else if loose {
                    let nw = nameWords(g.label)
                    if nw.contains(w) { add(def, 1, wi, "group") } else if nw.contains(where: { $0.hasPrefix(w) }) { add(def, 2, wi, "group") }
                }
            }
        }
        let ranked = seen.compactMap { cand[$0] }.sorted { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            if a.words.count != b.words.count { return a.words.count > b.words.count }
            let aa = a.ws.status == "active" ? 0 : 1, ba = b.ws.status == "active" ? 0 : 1
            if aa != ba { return aa < ba }
            if a.first != b.first { return a.first < b.first }
            return (order[a.ws.id] ?? Int.max) < (order[b.ws.id] ?? Int.max)
        }
        let matches = ranked.map { c in CaptureCandidate(workstream: c.ws, how: c.how, words: c.words.sorted().map { words[$0] }) }
        return CaptureMatch(workstream: matches.first?.workstream, alternatives: matches.dropFirst().map(\.workstream), matches: matches)
    }

    /// The workstream a #tag names ("#physics-hl" reads as "physics hl"), or nil.
    public static func tagWorkstream(_ tag: String, in s: Snapshot) -> Workstream? {
        guard !tag.isEmpty else { return nil }
        let words = CaptureRx.replace(#"[_\-]+"#, in: tag, with: " ")
        return matchCapture(words, in: s).workstream
    }

    static func firstWord(_ name: String) -> String { nameWords(name).first ?? "" }

    /// Words that are about college applications even when no school is named (the core's `COLLEGE_WORDS`).
    public static let collegeWords: Set<String> = ["college", "colleges", "admission", "admissions", "applicant", "portal", "portals", "uc",
        "ucs", "fafsa", "css", "scholarship", "scholarships", "supplement", "supplements", "transcript", "transcripts", "recommendation",
        "recommendations"]

    /// The Applications group's home for college words: its `default:`, else its overview workstream, with the word that sent it
    /// there; nil when the words have none, there is no Applications group, or its home is parked.
    public static func collegeHome(_ text: String, in s: Snapshot) -> (workstream: Workstream, word: String)? {
        guard let word = captureWords(text).first(where: { collegeWords.contains($0) }),
              let g = s.groups.first(where: { $0.id == "applications" || $0.label.lowercased() == "applications" || $0.kind == "applications" })
        else { return nil }
        let home = groupDefault(g, in: s)
            ?? s.workstreams(in: g).first { $0.id == "overview" || $0.name.lowercased().contains("overview") }
        guard let h = home, !h.parked else { return nil }
        return (h, word)
    }

    /// Where a parsed line lands: a #tag naming a workstream, then the words, then the context's workstream (the page it was added
    /// from), then the Inbox. `recent`: the last workstreams used (ids), for the alternatives.
    public static func land(_ p: CaptureParsed, in s: Snapshot, context: String? = nil, recent: [String] = []) -> CaptureLanding {
        var ws: Workstream?
        var how = CaptureLanding.How.inbox
        var from: [String] = []
        if let tag = p.workstreamTag, let w = tagWorkstream(tag, in: s) { ws = w; how = .tag }
        if ws == nil && p.kind == .task {
            let m = matchCapture(p.matchText, in: s)
            if let w = m.workstream { ws = w; how = .words; from = m.matches[0].words }
        }
        if ws == nil, let c = context, let w = s.workstreams[c] { ws = w; how = .context }
        // college words with no school named ("check UC portals") go to the Applications overview, not the Inbox (the core's
        // capture.rs college_home, Flow map suggestion 4)
        if ws == nil && p.kind == .task, let h = collegeHome(p.matchText, in: s) { ws = h.workstream; how = .words; from = [h.word] }
        var alts: [Workstream?] = []
        func push(_ w: Workstream?) { if !alts.contains(where: { $0?.id == w?.id }) { alts.append(w) } }
        if let g = ws {
            push(g)
            let fw = firstWord(g.name)
            if !fw.isEmpty { for o in sidebar(s) where o.id != g.id && !o.parked && firstWord(o.name) == fw { push(o) } }
        } else { push(nil) }
        for id in recent.prefix(3) { if let w = s.workstreams[id] { push(w) } }
        push(nil)
        return CaptureLanding(workstream: ws, how: how, from: how == .words ? from.joined(separator: " ") : "",
                              file: ws?.tasksFile ?? "inbox.yaml", label: ws?.name ?? "Inbox", alternatives: alts)
    }
}

// MARK: - The preview's wording (capturechips.js)

public struct CaptureChip: Equatable {
    public enum Kind: String { case ws, due, dropped, plan, est, key, every, waiting, ask, tag, subs }
    public var kind: Kind
    public var text: String
    /// the workstream chip: " from “phys”" for a guess, " this page" for the context's workstream, else ""
    public var tail = ""
    /// the workstream chip: its id (nil = the Inbox)
    public var workstream: String?
}

extension CaptureParse {
    /// "today", "tomorrow", else "Fri 30 Oct"
    public static func dayWords(_ iso: String, today: String) -> String {
        if iso == today { return "today" }
        if let tp = partsOf(today), iso == isoOf(dayNumber(tp.y, tp.m, tp.d) + 1) { return "tomorrow" }
        return Days.label(iso)
    }

    /// One chip per fact, in the laptop's order: the workstream (or "Inbox"), the deadline, a dropped time, planned days, estimate,
    /// "★ key date", repeat, waiting, #tags, "3 subtasks".
    public static func chips(_ p: CaptureParsed, landing: CaptureLanding?, today: String) -> [CaptureChip] {
        guard p.kind == .task else { return [] }
        var out: [CaptureChip] = []
        let f = p.facts
        if let land = landing {
            let tail = land.guessed && !land.from.isEmpty ? " from “\(land.from)”" : land.how == .context ? " this page" : ""
            out.append(CaptureChip(kind: .ws, text: land.label, tail: tail, workstream: land.workstream?.id))
        }
        if let due = f.due {
            var t = "due " + dayWords(due, today: today)
            if let a = partsOf(today), let b = partsOf(due) {
                let n = dayNumber(b.y, b.m, b.d) - dayNumber(a.y, a.m, a.d)
                if n >= 2 { t += " · in \(n) days" }
            }
            out.append(CaptureChip(kind: .due, text: t))
        }
        for fl in p.flags where fl.code == .timeDropped { out.append(CaptureChip(kind: .dropped, text: fl.text ?? fl.time ?? "")) }
        for pl in f.plan {
            let parts = pl.split(separator: " ").map(String.init)
            out.append(CaptureChip(kind: .plan, text: "on " + dayWords(parts.first ?? pl, today: today) + (parts.count > 1 ? " " + parts[1] : "")))
        }
        if let v = f.sometime, let i = Sometime.info(v, today: today) { out.append(CaptureChip(kind: .plan, text: i.label.lowercased())) }
        if let est = f.est { out.append(CaptureChip(kind: .est, text: est)) }
        if f.key { out.append(CaptureChip(kind: .key, text: "★ key date")) }
        if let e = f.every {
            out.append(CaptureChip(kind: .every, text: e.rule.rule(anchor: nil)?.words ?? "Repeats"))
        }
        if let w = f.waiting { out.append(CaptureChip(kind: .waiting, text: "waiting on " + w.on)) }
        if let who = f.ask { out.append(CaptureChip(kind: .ask, text: AskNext.chip(who))) }
        for t in f.tags { out.append(CaptureChip(kind: .tag, text: "#" + t)) }
        let subs = p.subtasksToAdd.count
        if subs > 0 { out.append(CaptureChip(kind: .subs, text: subs == 1 ? "1 subtask" : "\(subs) subtasks")) }
        return out
    }
}

// MARK: - Regular expressions, compiled once

enum CaptureRx {
    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ pattern: String) -> NSRegularExpression {
        lock.lock(); defer { lock.unlock() }
        if let r = cache[pattern] { return r }
        // the patterns are constants of this file; a bad one is a programming error the tests catch
        let r = try! NSRegularExpression(pattern: pattern, options: [])
        cache[pattern] = r
        return r
    }

    /// The groups of the first match (0 = the whole match; nil for a group that took no part), or nil when it does not match.
    static func groups(_ pattern: String, _ s: String) -> [String?]? {
        guard let m = re(pattern).firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i -> String? in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: s) else { return nil }
            return String(s[rr])
        }
    }

    static func test(_ pattern: String, _ s: String) -> Bool {
        re(pattern).firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    static func replace(_ pattern: String, in s: String, with template: String) -> String {
        re(pattern).stringByReplacingMatches(in: s, options: [], range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
}
