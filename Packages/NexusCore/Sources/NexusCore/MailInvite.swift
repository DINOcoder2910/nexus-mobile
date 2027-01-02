import Foundation

/// An invitation in a mail, answered from it (nexus desktop/src/mail/Mail.tsx `InviteCard`, desktop/backend/src/cal/invite.rs): what the
/// mail says, what the G14 says of its event (`mailInvite`), which of the device's own events it is, and what else is on then. The app
/// half is Sources/Mail/MailInviteCard.swift.
public enum MailInvite {
    /// a day and "HH:MM" on his clock ("" = the whole day)
    public struct Start: Equatable, Sendable {
        public var day: String
        public var time: String
        public init(day: String, time: String) { self.day = day; self.time = time }
    }

    /// The invitation as the mail has it. An older G14 leaves out uid, rid and stamp.
    public struct Ask: Equatable, Sendable {
        public var title: String
        public var day: String
        public var time: String
        public var end: String
        public var place: String
        public var cancelled: Bool
        public var uid: String
        /// RECURRENCE-ID: the one day of a series it is about
        public var rid: Start?
        public var stamp: String

        public init(title: String, day: String, time: String = "", end: String = "", place: String = "", cancelled: Bool = false,
                    uid: String = "", rid: Start? = nil, stamp: String = "") {
            self.title = title; self.day = day; self.time = time; self.end = end; self.place = place; self.cancelled = cancelled
            self.uid = uid; self.rid = rid; self.stamp = stamp
        }

        public init?(_ v: JSONValue?) {
            guard let v, let day = v["day"]?.string, Days.isIso(day) else { return nil }
            self.init(title: v["title"]?.string ?? "", day: day, time: v["time"]?.string ?? "", end: v["end"]?.string ?? "",
                      place: v["place"]?.string ?? "", cancelled: v["cancelled"]?.bool ?? false, uid: v["uid"]?.string ?? "",
                      rid: MailInvite.start(v["rid"]), stamp: v["stamp"]?.string ?? "")
        }

        private var ridJSON: JSONValue {
            guard let r = rid else { return .null }
            return .object([("day", .string(r.day)), ("time", .string(r.time))])
        }

        /// what `mailInvite` is asked with
        public func args(thread: String) -> [(String, JSONValue)] {
            [("title", .string(title)), ("day", .string(day)), ("time", .string(time)), ("end", .string(end)), ("place", .string(place)),
             ("cancelled", .bool(cancelled)), ("uid", .string(uid)), ("rid", ridJSON), ("stamp", .string(stamp)), ("thread", .string(thread))]
        }

        /// what `calInviteFind` is asked with
        public var findArgs: [(String, JSONValue)] { [("uid", .string(uid)), ("day", .string(day)), ("rid", ridJSON)] }
    }

    static func start(_ v: JSONValue?) -> Start? {
        guard let day = v?["day"]?.string, !day.isEmpty else { return nil }
        return Start(day: day, time: v?["time"]?.string ?? "")
    }

    // MARK: the G14's answer

    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        public var day: String
        /// accepted, tentative, declined, needsAction
        public var myStatus: String
        /// an answer to it is for this event or for all of them
        public var repeats: Bool
    }

    /// `mailInvite`'s answer. Its clash and clear are left alone: the G14 has no day plan.
    public struct At: Equatable, Sendable {
        public var event: Event?
        public var answer: Bool
        public var when: Start
        public var end: String
        public var was: Start?
        public var lookup: Bool

        public init?(_ v: JSONValue) {
            guard let when = MailInvite.start(v["when"]) else { return nil }
            self.when = when
            end = v["when"]?["end"]?.string ?? ""
            was = MailInvite.start(v["was"])
            lookup = v["lookup"]?.bool ?? false
            if let e = v["event"], let id = e["id"]?.string {
                event = Event(id: id, title: e["title"]?.string ?? "", day: e["day"]?.string ?? when.day, myStatus: e["myStatus"]?.string ?? "needsAction",
                              repeats: (e["recurring"]?.bool ?? false) && !(e["seriesId"]?.string ?? "").isEmpty)
            }
            answer = event != nil && (v["answer"]?.bool ?? false)
        }
    }

    // MARK: its event among the device's own

    /// A UID as it is compared (invite.rs `uid_key`): Outlook gives each day of a series an id with the day written into it, and wraps an
    /// id made elsewhere; EventKit adds "/RID=…" to a day of a series that was changed. All undone here.
    public static func uidKey(_ uid: String) -> String {
        var u = uid.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = u.range(of: "/RID=") { u = String(u[..<r.lowerBound]) }
        let up = Array(u.uppercased().utf8)
        let hex = up.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) }
        guard hex, up.count >= 80, up.count % 2 == 0, up.starts(with: Array("040000008200E00074C5B7101A82E008".utf8)) else { return u }
        let wrapped = Array("7643616C2D55696401000000".utf8) // "vCal-Uid", 1
        let rest = Array(up[80...])
        if rest.starts(with: wrapped) {
            let inner = Array(rest[wrapped.count...])
            var bytes: [UInt8] = []
            for i in stride(from: 0, to: inner.count - 1, by: 2) {
                guard let b = UInt8(String(decoding: inner[i...(i + 1)], as: UTF8.self), radix: 16), b != 0 else { break }
                bytes.append(b)
            }
            return String(decoding: bytes, as: UTF8.self)
        }
        return String(decoding: up[..<32], as: UTF8.self) + "00000000" + String(decoding: up[40...], as: UTF8.self)
    }

    public static func titleKey(_ t: String) -> String { t.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }

    /// One of the device's events, as far as finding the invitation's goes.
    public struct Mine: Equatable, Sendable {
        public var uid: String
        public var title: String
        public var start: Start
        public var endDay: String
        /// a day of a series: the start the series gave it
        public var orig: Start?
        /// he is invited and can answer
        public var answers: Bool
        public init(uid: String, title: String, start: Start, endDay: String, orig: Start? = nil, answers: Bool = false) {
            self.uid = uid; self.title = title; self.start = start; self.endDay = endDay; self.orig = orig; self.answers = answers
        }
    }

    /// Which of them it is: by UID (one he can answer first), its day by RECURRENCE-ID, else the series' next day; then the only one with
    /// that start and title.
    public static func find(_ ask: Ask, in all: [Mine], today: String) -> Int? {
        let uid = uidKey(ask.uid)
        let same: [Int] = uid.isEmpty ? [] : all.indices.filter { uidKey(all[$0].uid) == uid }
        let hit = byUid(ask, same.filter { all[$0].answers }, all, today) ?? byUid(ask, same, all, today)
        if let hit { return hit }
        let title = titleKey(ask.title)
        guard !title.isEmpty else { return nil }
        let alike = all.indices.filter { all[$0].start == Start(day: ask.day, time: ask.time) && titleKey(all[$0].title) == title }
        return alike.count == 1 ? alike[0] : nil
    }

    private static func byUid(_ ask: Ask, _ same: [Int], _ all: [Mine], _ today: String) -> Int? {
        if let r = ask.rid {
            let day = same.first { i in
                guard let o = all[i].orig else { return false }
                return o.day == r.day && (o.time == r.time || r.time.isEmpty)
            }
            return day ?? same.first { all[$0].orig == nil }
        }
        let from = max(today, ask.day)
        let order = same.sorted { a, b in
            let x = all[a].start, y = all[b].start
            return x.day != y.day ? x.day < y.day : x.time < y.time
        }
        return order.first { all[$0].endDay >= from } ?? order.last
    }

    // MARK: what else is on then

    /// Something on at a time, in minutes of its day.
    public struct Busy: Equatable, Sendable {
        public var title: String
        public var start: Int
        public var end: Int
        public init(title: String, start: Int, end: Int) { self.title = title; self.start = start; self.end = end }
    }

    public struct Clash: Equatable, Sendable {
        public var first: Busy
        public var more: Int
        /// "Clashes with Chemistry lab, 4pm to 5:30pm and 1 more"
        public var words: String {
            let span = "\(MailInvite.clock(first.start)) to \(MailInvite.clock(first.end))"
            return "Clashes with \(first.title), \(span)" + (more > 0 ? " and \(more) more" : "")
        }
    }

    /// An end as minutes: none (or the same) counts as a moment, one before the start is the next day's.
    public static func until(_ start: Int, _ end: Int?) -> Int {
        guard let e = end, e != start else { return start + 1 }
        return e > start ? e : 1440
    }

    /// The invitation's own time in minutes; nil for a whole day.
    public static func span(_ time: String, _ end: String) -> (from: Int, to: Int)? {
        guard let s = DayOrder.minutes(time) else { return nil }
        return (s, until(s, DayOrder.minutes(end)))
    }

    /// Whether something on the calendar is the invitation itself (in another of his calendars): that start, and its title or its event's.
    public static func isItself(_ title: String, at start: Int, ask: Ask, time: String, found: String?) -> Bool {
        guard DayOrder.minutes(time) == start else { return false }
        let t = titleKey(title)
        return t == titleKey(ask.title) || found.map { titleKey($0) == t } == true
    }

    /// Whether a task came from this mail (Add to my plan made it).
    public static func isFrom(_ t: NexusTask, thread: String) -> Bool {
        guard !thread.isEmpty else { return false }
        return t.email == "gmail/" + thread || t.sourceURL.flatMap(GmailLink.thread) == thread
    }

    /// The first of them that overlaps the time, and how many more do; touching isn't a clash.
    public static func clash(from: Int, to: Int, _ busy: [Busy]) -> Clash? {
        let hit = busy.filter { $0.start < to && $0.end > from }.sorted { a, b in a.start != b.start ? a.start < b.start : a.end < b.end }
        return hit.first.map { Clash(first: $0, more: hit.count - 1) }
    }

    /// The card's line on what else is on. Nothing for a whole day or a cancelled one; "Nothing else then" only when the calendars could be read.
    public static func clashLine(_ ask: Ask, time: String, end: String, busy: [Busy], calendars: Bool) -> (words: String, clash: Bool)? {
        guard !ask.cancelled, let s = span(time, end) else { return nil }
        if let c = clash(from: s.from, to: s.to, busy) { return (c.words, true) }
        return calendars ? ("Nothing else then", false) : nil
    }

    /// It is over: no answer to give. `day` and `minute` are the clock's own.
    public static func isOver(_ when: Start, end: String, day: String, minute: Int) -> Bool {
        if when.day != day { return when.day < day }
        return (span(when.time, end)?.to ?? 1440) <= minute
    }

    // MARK: words

    static func clock(_ m: Int) -> String { AppsResults.clockAp(String(format: "%02d:%02d", m / 60 % 24, m % 60)) }

    /// "Fri 11 Dec · 4pm–5pm", or the day alone
    public static func whenWords(_ when: Start, end: String) -> String {
        guard !when.time.isEmpty else { return Days.label(when.day) }
        let to = end.isEmpty || end == when.time ? "" : "–" + AppsResults.clockAp(end)
        return "\(Days.label(when.day)) · \(AppsResults.clockAp(when.time))\(to)"
    }

    /// "Moved: was Thu 10 Dec, 3pm": the day only when it changed
    public static func wasWords(_ was: Start?, now: Start) -> String? {
        guard let w = was else { return nil }
        let parts = [w.day != now.day ? Days.label(w.day) : "", w.time.isEmpty ? "" : AppsResults.clockAp(w.time)].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : "Moved: was " + parts.joined(separator: ", ")
    }

    public static let answers: [(status: String, label: String)] = [("accepted", "Yes"), ("tentative", "Maybe"), ("declined", "No")]

    /// what the bar says once an answer went: `Accepted "Shortlist"`
    public static func said(_ status: String, _ title: String) -> String {
        let verb = status == "accepted" ? "Accepted" : status == "tentative" ? "Maybe for" : "Declined"
        return "\(verb) \"\(title)\""
    }

    /// his answer as the device's calendar has it, for the card with the system's own sheet
    public static func standing(_ status: String) -> String {
        switch status {
        case "accepted": return "You said Yes"
        case "tentative": return "You said Maybe"
        case "declined": return "You said No"
        default: return "Not answered yet"
        }
    }
}
