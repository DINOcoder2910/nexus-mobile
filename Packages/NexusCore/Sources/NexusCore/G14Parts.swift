import Foundation

/// What the G14 runs and how it updates itself (Dec 24 2026, the laptop's Roadmap › Ships › What you're on "The G14"): each part with
/// its version, a newer one when there is one, his Update press and the "Update by itself" switch. Two files in the data folder:
/// `shipping/updates.json`, his settings, written here and on the laptop (no file, or no `auto`: it updates by itself; an ask counts
/// while it is later than that part's `last.at`), and `shipping/parts.json`, the G14's own word, read only. The same rules and words
/// as the laptop's backend g14parts.rs and desktop/src/claude/partswords.ts.
public enum G14Parts {
    public static let format = "nexus-parts/1"
    public static let file = "shipping/updates.json"
    public static let partsFile = "shipping/parts.json"

    // MARK: his settings

    public struct Settings: Equatable {
        public var at: String?
        public var by: String?
        public var auto = true
        /// a part's key -> when he last pressed Update on it
        public var ask: [String: String] = [:]
        public init() {}
    }

    /// the file as every app reads it: by itself unless he turned that off, asks that are times only; an unknown format reads as no file
    public static func read(_ f: JSONValue?) -> Settings {
        var s = Settings()
        guard let f, f["format"]?.string == format else { return s }
        s.at = f["at"]?.string
        s.by = f["by"]?.string
        s.auto = f["auto"]?.bool != false
        for (k, v) in f["ask"]?.object ?? [] {
            if let t = v.string { s.ask[k] = t }
        }
        return s
    }

    public enum Press: Equatable {
        case part(String)
        /// every part with a newer version that doesn't update itself
        case all
    }

    public struct Refused: Error, Equatable, LocalizedError {
        public let why: String
        public var errorDescription: String? { why }
    }

    /// a change over the file as it is (an ask from another device is kept); `word` is the G14's, which says what can be asked for
    public static func set(_ disk: JSONValue?, word: Word?, auto: Bool? = nil, update: Press? = nil, by: String, now: Date = Date()) throws -> Settings {
        var s = read(disk)
        let at = stamp(now)
        if let a = auto { s.auto = a }
        let parts: [Part] = word?.parts ?? []
        switch update {
        case .part(let key):
            guard let p = parts.first(where: { $0.key == key }) else { throw Refused(why: "the G14 has no part called \(key)") }
            if p.state == .itself { throw Refused(why: "\(p.label) updates itself") }
            s.ask[key] = at
        case .all:
            for p in parts where p.newer != nil && p.state != .itself { s.ask[p.key] = at }
        case nil: break
        }
        s.at = at; s.by = by
        return s
    }

    /// the time of a press, to the thousandth like the laptop's: a try that ended within the same second is still the earlier one
    static func stamp(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    /// the file's words for his settings
    public static func json(_ s: Settings) -> JSONValue {
        let ask: [(String, JSONValue)] = s.ask.keys.sorted().map { ($0, .string(s.ask[$0] ?? "")) }
        return .object([("format", .string(format)), ("at", s.at.map { .string($0) } ?? .null), ("by", s.by.map { .string($0) } ?? .null),
                        ("auto", .bool(s.auto)), ("ask", .object(ask))])
    }

    // MARK: the G14's word

    /// `itself` ("self" in the file): it updates itself, no button
    public enum State: String, Equatable { case ok, building, swapping, failed, itself = "self" }
    public struct Newer: Equatable { public var at: String; public var changes: Int }
    public struct Try: Equatable { public var at: String; public var back: Bool; public var why: String }
    public struct Part: Equatable, Identifiable {
        public var id: String { key }
        public var key: String
        public var label: String
        public var what = ""
        public var sha: String?
        public var built: String?
        public var newer: Newer?
        public var state = State.ok
        public var up = true
        public var note = ""
        public var last: Try?
        var going: Bool { state == .building || state == .swapping }
    }
    public struct Word: Equatable {
        public var at: String?
        public var waits = ""
        public var parts: [Part] = []
    }

    /// the G14's file, or nil while it hasn't written one (or in a format this app doesn't know)
    public static func word(_ f: JSONValue?) -> Word? {
        guard let f, f["format"]?.string == format else { return nil }
        var w = Word(at: f["at"]?.string, waits: f["waits"]?.string ?? "")
        for p in f["parts"]?.array ?? [] {
            guard let key = p["key"]?.string, !key.isEmpty else { continue }
            var x = Part(key: key, label: p["label"]?.string ?? key)
            x.what = p["what"]?.string ?? ""
            if let s = p["sha"]?.string, !s.isEmpty { x.sha = s }
            x.built = p["built"]?.string
            if let n = p["newer"], n.object != nil {
                let changes: Double = n["changes"]?.number ?? 0
                x.newer = Newer(at: n["at"]?.string ?? "", changes: Int(max(0, min(changes, 100_000))))
            }
            x.state = State(rawValue: p["state"]?.string ?? "") ?? .ok
            x.up = p["up"]?.bool == true
            x.note = p["note"]?.string ?? ""
            if let l = p["last"], l.object != nil {
                x.last = Try(at: l["at"]?.string ?? "", back: l["back"]?.bool == true, why: l["why"]?.string ?? "")
            }
            w.parts.append(x)
        }
        return w
    }

    // MARK: the words

    public enum Tone: String, Equatable { case quiet, ready, busy, bad }
    public struct Line: Equatable { public let text: String; public var bad = false }
    public struct Row: Equatable, Identifiable {
        public var id: String { key }
        public let key: String
        public let label: String
        public let what: String
        public let version: String
        public let tone: Tone
        public let lines: [Line]
        /// "Update", "Try again" or none
        public let press: String?
    }
    /// the card in one line, `more` beneath it; `all`: two or more wait for his press
    public struct Head: Equatable { public let text: String; public let more: String; public let tone: Tone; public let all: Bool }

    public static let none = "The G14 hasn’t said what it runs yet"
    /// what the switch does, as the laptop's says on hover
    public static func autoWords(_ on: Bool) -> String {
        on ? "A new version goes in when it’s ready; if it doesn’t work, the old one comes back." : "New versions wait for you to press Update."
    }

    private static func cap(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private static func stop(_ s: String) -> String {
        let w = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = w.last else { return w }
        return ".!?".contains(end) ? w : "\(w)."
    }
    private static func sentence(_ s: String) -> String { cap(stop(s)) }
    /// a time's day on this device's clock
    private static func localDay(_ iso: String?) -> String { G14Status.date(iso).map { Days.iso($0) } ?? "" }
    /// "the Sync hub", but "Search by meaning" and "Nexus on the G14"
    private static func the(_ p: Part) -> String {
        let first = p.label.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return first == "Search" || first == "Nexus" ? p.label : "the \(p.label)"
    }
    private static func updates(_ n: Int) -> String { "\(n) update\(n == 1 ? "" : "s")" }
    /// "today", "yesterday", "Thu" within the week ahead, else "Tue 15 Dec" (the laptop's dates.ts dayName)
    private static func dayName(_ today: String, _ iso: String) -> String {
        let n = Days.between(today, iso)
        switch n {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case 2...6: return Days.shortDay(iso)
        default: return Days.label(iso)
        }
    }

    /// his press still counts: later than the part's last try, and there is something to put in
    public static func asked(_ p: Part, _ s: Settings) -> Bool {
        guard let at = G14Status.date(s.ask[p.key]), p.state != .itself, !p.going, p.newer != nil || p.state == .failed else { return false }
        guard let last = G14Status.date(p.last?.at) else { return true }
        return at > last
    }

    /// something is on its way: the screen looks more often
    public static func moving(_ w: Word?, _ s: Settings) -> Bool {
        (w?.parts ?? []).contains { $0.going || asked($0, s) }
    }

    /// a part's row. Its version is the day and commit it runs; the ship's own number is only on the laptop, which has the ships' list.
    public static func row(_ p: Part, _ w: Word?, _ s: Settings, today: String) -> Row {
        var version = "Not known"
        if let sha = p.sha {
            let day = localDay(p.built)
            version = (day.isEmpty ? "" : "\(Days.label(day)) · ") + sha.prefix(7)
        }
        var lines: [Line] = []
        var tone = Tone.quiet
        var press: String?
        if p.state == .itself {
            lines.append(Line(text: "Updates itself"))
        } else if p.going {
            tone = .busy
            lines.append(Line(text: p.state == .building ? "Building the new version…" : "Putting the new version in…"))
        } else if asked(p, s) {
            tone = .busy
            let waits = w?.waits ?? ""
            let when = !waits.isEmpty ? waits : !p.note.isEmpty ? p.note : "It goes in when the G14 next looks"
            lines.append(Line(text: "Asked for. \(sentence(when))"))
        } else if p.state == .failed {
            tone = .bad; press = "Try again"
            let why = p.last?.why ?? ""
            lines.append(Line(text: why.isEmpty ? "Couldn’t update." : "Couldn’t update: \(stop(why))", bad: true))
            if p.last?.back == true { lines.append(Line(text: "The old version is back and works.")) }
        } else if let n = p.newer {
            tone = .ready; press = "Update"
            let on = localDay(n.at)
            let count = n.changes > 0 ? "\(n.changes) change\(n.changes == 1 ? "" : "s") newer" : "A newer one"
            lines.append(Line(text: on.isEmpty ? count : "\(count), \(dayName(today, on))"))
            if !p.note.isEmpty { lines.append(Line(text: sentence(p.note))) }
        } else if !p.note.isEmpty {
            lines.append(Line(text: sentence(p.note)))
        }
        if !p.up && !p.going { lines.append(Line(text: "It isn’t running.", bad: true)); tone = .bad }
        return Row(key: p.key, label: p.label, what: p.what, version: version, tone: tone, lines: lines, press: press)
    }

    /// the card in one line, the thing most worth knowing first
    public static func head(_ w: Word, _ s: Settings) -> Head {
        let list = w.parts
        let busy = list.filter { $0.going }
        let wait = list.filter { asked($0, s) }
        let failed = list.filter { $0.state == .failed && !asked($0, s) }
        let ready = list.filter { $0.newer != nil && $0.state == .ok && !asked($0, s) }
        let down = list.filter { !$0.up && !$0.going }
        let unknown = list.filter { $0.sha == nil && $0.state != .itself }
        // what stands, most pressing first; the first is the head line, the rest go beneath
        var said: [(text: String, tone: Tone)] = []
        if let b = busy.first { said.append((busy.count == 1 ? "Updating \(the(b))…" : "Updating \(busy.count) parts…", .busy)) }
        if let f = failed.first {
            let back = failed.allSatisfy { $0.last?.back == true }
            if failed.count == 1 {
                said.append(("\(cap(the(f))) couldn’t update\(back ? ": the old version is back and works" : "")", .bad))
            } else {
                said.append(("\(failed.count) parts couldn’t update\(back ? ": the old versions are back and work" : "")", .bad))
            }
        }
        if let d = down.first {
            let verb = d.label.lowercased().hasSuffix("helpers") ? "aren’t" : "isn’t"
            said.append((down.count == 1 ? "\(cap(the(d))) \(verb) running" : "\(down.count) parts aren’t running", .bad))
        }
        if !ready.isEmpty { said.append(("\(updates(ready.count)) ready", .ready)) }
        if !wait.isEmpty { said.append(("\(updates(wait.count)) asked for", .busy)) }
        if said.isEmpty { said.append((unknown.isEmpty ? "Everything is up to date" : "No updates ready", .quiet)) }
        if !unknown.isEmpty { said.append(("\(unknown.count) version\(unknown.count == 1 ? "" : "s") not known yet", .quiet)) }
        let more = said.dropFirst().map { $0.text }.joined(separator: " · ")
        let waiting = ready.count + failed.filter { $0.newer != nil }.count
        return Head(text: said[0].text, more: more, tone: said[0].tone, all: waiting > 1)
    }

    /// when the G14 last said what it runs, once that is over two hours ago; else empty
    public static func stale(_ w: Word?, now: Date = Date()) -> String {
        guard let w else { return "" }
        var ago = "a while ago"
        if let at = G14Status.date(w.at) {
            let secs = now.timeIntervalSince(at)
            if secs < 2 * 3600 { return "" }
            let h = Int(secs / 3600)
            ago = h < 24 ? "\(h) h ago" : "\(h / 24) d ago"
        }
        return "The G14 last answered \(ago), so this may have changed."
    }
}
