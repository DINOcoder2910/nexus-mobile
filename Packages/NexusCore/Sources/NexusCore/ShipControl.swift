import Foundation

/// Where ships run and how hard (the Nexus repo's Roadmap › Ships "Shipping", Dec 12 2026): his settings in the data folder's
/// `shipping/control.json`, which the G14's ship queue and the Duo's tester read every pass (nexus tools/shipping-control.mjs), and
/// what each machine says back (`shipping/g14.json`, `shipping/duo.json`). The same reading and wording as the laptop's backend
/// shipctl.rs and desktop/src/claude/shipwords.ts.
public enum ShipControl {
    public static let format = "nexus-shipping/1"
    public static let file = "shipping/control.json"
    public static let g14File = "shipping/g14.json"
    public static let duoFile = "shipping/duo.json"
    public static let g14Modes = ["normal", "cycle", "full", "paused"]
    public static let duoModes = ["off", "on", "all"]

    public struct Control: Equatable {
        public var at: String?
        public var by: String?
        public var g14Mode = "normal"
        public var high = 90
        public var low = 20
        public var duoMode = "on"
        public var level = 2
        public var sleepAllIn = true
        public var duoAt: String?
        public init() {}
    }

    /// the Duo's levels by what they are (his Dec 16 ask): level N = at most N lanes (N tests of one branch at once, ~1.2 GB each),
    /// like nexus tools/shipping-control.mjs LEVELS and desktop shipwords.ts
    public struct Level { public let n: Int; public let name: String; public let gb: Double; public let what: String }
    public static let levelMax = 8
    public static let levels: [Level] = (1...levelMax).map { n in
        let gb = (Double(n) * 1.2 * 2).rounded() / 2
        let when = n == 1 ? "only with plenty free" : n <= 2 ? "your apps come first" : n == 3 ? "may feel slower" : n <= 6 ? "low priority, fewer if memory runs short" : "for when you barely use it"
        let g = gb == gb.rounded() ? String(Int(gb)) : String(gb)
        return Level(n: n, name: "\(n) lane\(n == 1 ? "" : "s")", gb: gb, what: "about \(g) GB, \(when)")
    }

    private static func pct(_ v: JSONValue?, _ d: Int) -> Int {
        guard let n = v?.number, n.isFinite else { return d }
        return max(5, min(100, Int(n.rounded())))
    }

    /// the file as every app reads it: well-formed parts, defaults for the rest
    public static func read(_ f: JSONValue?) -> Control {
        var c = Control()
        guard let f, f["format"]?.string == format else { return c }
        c.at = f["at"]?.string
        c.by = f["by"]?.string
        let g = f["g14"], d = f["duo"]
        if let m = g?["mode"]?.string, g14Modes.contains(m) { c.g14Mode = m }
        c.high = pct(g?["high"], 90); c.low = pct(g?["low"], 20)
        if c.high - c.low < 20 { c.high = 90; c.low = 20 }
        if let m = d?["mode"]?.string, duoModes.contains(m) { c.duoMode = m }
        if let l = d?["level"]?.number, (1...levelMax).contains(Int(l)), Double(Int(l)) == l { c.level = Int(l) }
        c.sleepAllIn = d?["sleepAllIn"]?.bool != false
        c.duoAt = d?["at"]?.string
        return c
    }

    /// a change over the file as it is: G14 mode, Duo mode, level or the sleep switch; All in remembers when it was picked
    public static func set(_ disk: JSONValue?, g14Mode: String? = nil, duoMode: String? = nil, level: Int? = nil, sleepAllIn: Bool? = nil,
                           by: String, now: Date = Date()) -> Control {
        var c = read(disk)
        let at = ISO8601DateFormatter().string(from: now)
        if let m = g14Mode, g14Modes.contains(m) { c.g14Mode = m }
        if let m = duoMode, duoModes.contains(m) {
            if m == "all" && c.duoMode != "all" { c.duoAt = at }
            c.duoMode = m
        }
        if let l = level, (1...levelMax).contains(l) { c.level = l }
        if let s = sleepAllIn { c.sleepAllIn = s }
        c.at = at; c.by = by
        return c
    }

    /// the file's words for a Control
    public static func json(_ c: Control) -> JSONValue {
        var duo: [(String, JSONValue)] = [("mode", .string(c.duoMode)), ("level", .number(Double(c.level))), ("sleepAllIn", .bool(c.sleepAllIn))]
        if let a = c.duoAt { duo.append(("at", .string(a))) }
        return .object([("format", .string(format)), ("at", c.at.map { .string($0) } ?? .null), ("by", c.by.map { .string($0) } ?? .null),
                        ("g14", .object([("mode", .string(c.g14Mode)), ("high", .number(Double(c.high))), ("low", .number(Double(c.low)))])),
                        ("duo", .object(duo))])
    }

    // MARK: the ship line

    public struct Chip: Equatable, Identifiable {
        public var id: String { name }
        public let name: String
        public let title: String
        public var whereAt: String? = nil
        public var since: Date? = nil
        public var first = false
        /// how many times it failed to ship and since when it has been trying (the queue's count, `tries` in g14.json; Dec 19)
        public var fails = 0
        public var trying: Date? = nil
    }
    public struct Line: Equatable {
        public var waiting: [Chip] = []
        public var testing: [Chip] = []
        public var failed: [Chip] = []
        public var landed: [Chip] = []
    }
    public struct MachineLine: Equatable { public let state: String; public let tone: G14Status.Tone; public let detail: String }

    private static func nameWord(_ n: String) -> String {
        n.replacingOccurrences(of: "claude/project-thread-", with: "").replacingOccurrences(of: "project-thread-", with: "")
    }
    private static func fresh(_ w: JSONValue?, _ secs: Double, _ now: Date) -> Bool {
        guard let at = G14Status.date(w?["at"]?.string) else { return false }
        return now.timeIntervalSince(at) < secs
    }

    /// the four lanes from the hub's `machine.queue` and the Duo's word
    public static func line(_ q: JSONValue?, duo: JSONValue?, g14: JSONValue? = nil, now: Date = Date()) -> Line {
        var out = Line()
        var seen = Set<String>()
        let duoTesting = duo?["testing"]?["name"]?.string
        for b in q?["branches"]?.array ?? [] {
            guard let name = b["name"]?.string else { continue }
            let title = (b["title"]?.string ?? "").trimmingCharacters(in: .whitespaces)
            var c = Chip(name: name, title: title.isEmpty ? nameWord(name) : title, since: G14Status.date(b["since"]?.string), first: b["first"]?.bool == true)
            switch b["state"]?.string ?? "" {
            case "running": c.whereAt = "G14"; c.since = G14Status.date(q?["now"]?["started"]?.string) ?? c.since; out.testing.append(c)
            case "failed": out.failed.append(c)
            case "duo": c.whereAt = "Duo"; out.testing.append(c)
            default:
                if duoTesting == name { c.whereAt = "Duo"; c.since = G14Status.date(duo?["testing"]?["started"]?.string) ?? c.since; out.testing.append(c) } else { out.waiting.append(c) }
            }
            seen.insert(name)
        }
        // what each machine says it is testing, as a card even when the hub's list lacks it (his Dec 13 ask: the Duo's test was
        // only words under the Duo while Testing said nothing)
        if let t = duo?["testing"], let name = t["name"]?.string, !name.isEmpty, fresh(duo, 3 * 3600, now), !seen.contains(name) {
            let title = (t["title"]?.string ?? "").trimmingCharacters(in: .whitespaces)
            out.testing.append(Chip(name: name, title: title.isEmpty ? nameWord(name) : title, whereAt: "Duo", since: G14Status.date(t["started"]?.string)))
            seen.insert(name)
        }
        let running = q?["now"] ?? (fresh(g14, 3600, now) ? g14?["running"] : nil)
        let names = (running?["names"]?.array ?? []).compactMap { $0.string }.filter { !$0.isEmpty && !seen.contains($0) }
        for n in names {
            let title = names.count == 1 ? (running?["title"]?.string ?? "").trimmingCharacters(in: .whitespaces) : ""
            out.testing.append(Chip(name: n, title: title.isEmpty ? nameWord(n) : title, whereAt: "G14", since: G14Status.date(running?["started"]?.string)))
            seen.insert(n)
        }
        // each card's tries (Dec 19, his "how many failures, how much time since they have been trying to ship and failing"): the
        // queue's own count (nexus tools/ship-queue.mjs triesFor), and the time since its name first came into the queue
        let tries = g14?["tries"]
        func withTries(_ cs: [Chip]) -> [Chip] {
            cs.map { chip in
                guard let t = tries?[chip.name] else { return chip }
                var c = chip
                if let n = t["fails"]?.number, n >= 1 { c.fails = Int(n) }
                c.trying = G14Status.date(t["since"]?.string)
                return c
            }
        }
        out.waiting = withTries(out.waiting); out.testing = withTries(out.testing); out.failed = withTries(out.failed)
        out.waiting.sort { a, b in a.first != b.first ? a.first : (a.trying ?? a.since ?? .distantFuture) < (b.trying ?? b.since ?? .distantFuture) }
        for h in (q?["last"]?.array ?? []).reversed() {
            guard h["ok"]?.bool == true, let at = G14Status.date(h["at"]?.string), now.timeIntervalSince(at) < 86400 else { continue }
            for n in (h["name"]?.string ?? "").split(separator: "+").map(String.init) where !n.isEmpty && !seen.contains(n) {
                out.landed.append(Chip(name: n, title: nameWord(n), since: at)); seen.insert(n)
            }
        }
        return out
    }

    // MARK: the lanes at work this moment (Dec 22), the same words as desktop shipwords.ts

    /// counted by the run itself: lanes on the machine, and shared Linux machines at work for it (machines, never lanes)
    public struct Live: Equatable { public let here: Int; public let shared: Int }
    private static func nLanes(_ n: Int) -> String { "\(n) lane\(n == 1 ? "" : "s")" }
    private static func nShared(_ n: Int) -> String { "\(n) shared machine\(n == 1 ? "" : "s")" }
    /// a machine's count while it is fresh: it goes out again every 5 min while a run goes
    private static func live(_ w: JSONValue?, _ now: Date) -> Live? {
        guard let l = w?["live"], fresh(l, 12 * 60, now), let here = l["here"]?.number else { return nil }
        return Live(here: Int(here), shared: Int(l["shared"]?.number ?? 0))
    }
    /// how many really run, of how many the run may use (`cap`; none set: as many as memory allows)
    private static func lanesWords(_ l: Live?, cap: Int?) -> String {
        guard let l else { return (cap.map { "up to \(nLanes($0))" } ?? "every lane memory allows") + " (no count yet)" }
        if l.here == 0 { return l.shared > 0 ? "\(nShared(l.shared)) running" : "0 lanes running, building or checking" }
        var out = nLanes(l.here)
        if let cap, cap > l.here { out = "\(l.here) of \(nLanes(cap))" }
        if l.shared > 0 { out += " and \(nShared(l.shared))" }
        return out + " running"
    }

    /// every lane at work now, over both machines; nil = that machine is testing and its count isn't in (said, never guessed)
    public struct RunningNow: Equatable {
        public let total: Int
        public let g14: Int?
        public let duo: Int?
        public let shared: Int
        public var lead: String {
            let n = ShipControl.nLanes(total)
            return g14 == nil || duo == nil ? "At least \(n) running now" : "\(n) running now"
        }
        public var each: String {
            var parts = ["G14 \(g14.map(String.init) ?? "no count yet")", "Duo \(duo.map(String.init) ?? "no count yet")"]
            if shared > 0 { parts.append("plus \(ShipControl.nShared(shared)), up to 4 lanes each") }
            return parts.joined(separator: " · ")
        }
    }
    public static func runningNow(_ c: Control, g14: JSONValue?, duo: JSONValue?, queue q: JSONValue?, now: Date = Date()) -> RunningNow {
        let none = Live(here: 0, shared: 0)
        let gBusy = g14Line(c, word: g14, queue: q, now: now).tone == .busy || (fresh(g14, 20 * 60, now) && g14?["running"]?.object != nil)
        let dBusy = duoLine(c, word: duo, now: now).tone == .busy
        let g: Live? = gBusy ? live(g14, now) : none
        let d: Live? = dBusy ? live(duo, now) : none
        return RunningNow(total: (g?.here ?? 0) + (d?.here ?? 0), g14: g?.here, duo: d?.here, shared: (g?.shared ?? 0) + (d?.shared ?? 0))
    }

    /// a long time in a few words, as the laptop's shipwords.ts span: "40 min", "5 h 10 min", "2 d 3 h"
    public static func span(_ seconds: Double) -> String {
        let m = max(0, Int((seconds / 60).rounded()))
        if m < 60 { return "\(m) min" }
        let h = m / 60
        if h < 24 { return m % 60 > 0 ? "\(h) h \(m % 60) min" : "\(h) h" }
        return h % 24 > 0 ? "\(h / 24) d \(h % 24) h" : "\(h / 24) d"
    }

    /// a card's tries in words once it has failed: ("failed 3 times", "trying for 2 d 3 h"), else nil
    public static func triesWords(_ c: Chip, now: Date = Date()) -> (fails: String, trying: String)? {
        guard c.fails > 0 else { return nil }
        return (c.fails == 1 ? "failed once" : "failed \(c.fails) times", c.trying.map { "trying for \(span(now.timeIntervalSince($0)))" } ?? "")
    }

    /// the G14 in a line
    public static func g14Line(_ c: Control, word w: JSONValue?, queue q: JSONValue?, now: Date = Date()) -> MachineLine {
        let ok = fresh(w, 20 * 60, now)
        if q?["running"]?.bool == false { return MachineLine(state: "Not running", tone: .bad, detail: "The ship queue loop has stopped on the G14") }
        if c.g14Mode == "paused" || q?["paused"]?.bool == true { return MachineLine(state: "Paused", tone: .warn, detail: c.g14Mode == "paused" ? "Nothing starts until you set it going" : "Paused on the G14 itself") }
        let nowRun = q?["now"]?.object != nil
        if nowRun || (ok && w?["running"]?.object != nil) {
            let started = G14Status.date(q?["now"]?["started"]?.string ?? w?["running"]?["started"]?.string)
            let lanes = lanesWords(ok ? live(w, now) : nil, cap: ok ? w?["lanes"]?.number.map { Int($0) } : nil)
            return MachineLine(state: "Testing", tone: .busy, detail: [lanes, started.map { "for \(G14Status.dur(now.timeIntervalSince($0)))" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        if ok, let wt = w?["waits"]?.string, !wt.isEmpty { return MachineLine(state: "Waiting", tone: .warn, detail: wt.prefix(1).uppercased() + wt.dropFirst()) }
        let any = (q?["branches"]?.array ?? []).contains { $0["state"]?.string != "failed" }
        return MachineLine(state: "Ready", tone: .ok, detail: any ? "Starts the next run soon" : "Nothing waiting")
    }

    /// the cycle's top as the G14 runs it: under a charge limit (ASUS Battery Care, `battery.cap` in g14.json) it is the limit less 3,
    /// the same as nexus tools/shipping-control.mjs g14Plan and shipwords.ts cycleTop (Dec 14: the words said 90% under a 60% limit)
    public static func cycleTop(_ c: Control, word w: JSONValue?) -> Int {
        guard let cap = w?["battery"]?["cap"]?.number, cap.isFinite, cap < 100 else { return c.high }
        return max(c.low + 5, min(c.high, Int(cap) - 3))
    }

    /// the cycle (or the mode) in words
    public static func g14Words(_ c: Control, word w: JSONValue?) -> String {
        switch c.g14Mode {
        case "cycle":
            let top = cycleTop(c, word: w)
            if w?["phase"]?.string == "full" { return "Flat out until \(c.low)%, then gentle" }
            if w?["phase"]?.string == "charge" { return "Gentle (1 lane) until it’s back at \(top)%" }
            return "Charges to \(top)%, flat out down to \(c.low)%, then gentle until it’s back at \(top)%"
        case "full": return "On a charger that keeps up (the Duo’s): no battery waits"
        case "paused": return "Nothing starts; a run going finishes"
        default: return "As fast as memory allows; waits if its battery falls under half"
        }
    }

    /// the Duo in a line
    public static func duoLine(_ c: Control, word w: JSONValue?, now: Date = Date()) -> MachineLine {
        if c.duoMode == "off" { return MachineLine(state: "Off", tone: .quiet, detail: "Tests nothing; a test going is handed back to the G14") }
        guard fresh(w, 3 * 3600, now), let w else { return MachineLine(state: "Not heard from", tone: .quiet, detail: "The Duo tester writes here once it runs this version") }
        let full = w["mode"]?.string == "full"
        if let t = w["testing"], t.object != nil {
            let lanes = lanesWords(live(w, now), cap: w["lanes"]?.number.map { Int($0) })
            let since = G14Status.date(t["started"]?.string).map { "for \(G14Status.dur(now.timeIntervalSince($0)))" } ?? ""
            return MachineLine(state: full ? "Testing, all in" : "Testing", tone: .busy, detail: [lanes, since].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        if let wt = w["waits"]?.string, !wt.isEmpty, wt != "Off" { return MachineLine(state: "Waiting", tone: .warn, detail: wt.prefix(1).uppercased() + wt.dropFirst()) }
        return MachineLine(state: full ? "All in, ready" : "Ready", tone: .ok, detail: w["why"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Takes a branch when two or more wait")
    }
}
