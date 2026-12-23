import Foundation

/// A person's page as one timeline (Dec 23 2026; nexus desktop/src/brain/Person.tsx `beats` and `metRows`): meetings, mail, chats,
/// what is kept about them and their Log, newest first, and one line for all that is empty.
public extension PersonPage {
    struct Beat: Identifiable, Equatable {
        public enum Kind: String { case recording, meeting, session, mail, school, chat, kept, log }
        public var id: String
        public var day: String
        public var kind: Kind
        public var title: String
        /// a second line (a recording's gist)
        public var sub: String
        /// what it is, at the row's end: "mail", "kept", a meeting's time
        public var note: String
        /// what it opens: a recording's or a session's path, a mail's id, a kept thing's path
        public var opens: String
        /// a meeting's own session note
        public var session: String
        public var unread: Bool
        public init(id: String, day: String, kind: Kind, title: String, sub: String = "", note: String, opens: String = "", session: String = "", unread: Bool = false) {
            self.id = id; self.day = day; self.kind = kind; self.title = title; self.sub = sub; self.note = note
            self.opens = opens; self.session = session; self.unread = unread
        }
    }

    /// A past meeting from the calendar; `time` as it is shown, "" for all day.
    struct Met: Equatable {
        public var title: String
        public var day: String
        public var time: String
        public init(title: String, day: String, time: String) { self.title = title; self.day = day; self.time = time }
    }

    struct Kept: Equatable {
        public var id: String
        public var path: String
        public var title: String
        public var day: String
        public init(id: String, path: String, title: String, day: String) { self.id = id; self.path = path; self.title = title; self.day = day }
    }

    /// What the `person` command answers that the timeline and the band need (nexus desktop/backend/src/person.rs).
    struct Answer: Equatable {
        public struct Owed: Equatable { public var id: String; public var title: String; public var due: String }
        public var recordings: [Beat] = []
        public var meetings: [Met] = []
        public var mail: [Beat] = []
        public var chat: Beat?
        public var kept: [Kept] = []
        public var youOwe: [Owed] = []
        public var lastDay: String?
        public var lastHow: String = ""
        public var nextTitle: String?
        public var nextDay: String = ""
        public var nextTime: String = ""

        public init() {}
        public init(_ v: JSONValue) {
            func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
            for r in v["met"]?.array ?? [] {
                recordings.append(Beat(id: s(r, "path"), day: s(r, "day"), kind: .recording, title: s(r, "title"), sub: s(r, "gist"), note: "recorded", opens: s(r, "path")))
            }
            for m in v["meetings"]?.array ?? [] {
                // a recorded meeting shows once, as its recording
                if let r = m["recording"], r != .null, r != .string("") { continue }
                meetings.append(Met(title: s(m, "title"), day: s(m, "day"), time: m["allDay"]?.bool == true ? "" : s(m, "start")))
            }
            for m in v["mail"]?.array ?? [] {
                mail.append(Beat(id: "m-" + s(m, "id"), day: s(m, "day"), kind: .mail, title: Self.subject(s(m, "subject")), note: "mail", opens: s(m, "id"), unread: m["unread"]?.bool ?? false))
            }
            for m in v["schoolMail"]?.array ?? [] {
                let day: String = m["at"]?.number.map { Days.iso(Date(timeIntervalSince1970: $0 / 1000)) } ?? s(m, "time")
                mail.append(Beat(id: "s-" + s(m, "id"), day: day, kind: .school, title: Self.subject(s(m, "subject")), note: "school mail", unread: m["unread"]?.bool ?? false))
            }
            if let c = v["chat"], let name = c["name"]?.string, let last = c["last"]?.string {
                chat = Beat(id: "chat", day: String(last.prefix(10)), kind: .chat, title: "WhatsApp: " + name, note: "last heard")
            }
            for k in v["kept"]?.array ?? [] {
                kept.append(Kept(id: s(k, "id"), path: s(k, "path"), title: s(k, "title"), day: String(s(k, "added").prefix(10))))
            }
            for t in v["youOwe"]?.array ?? [] { youOwe.append(Owed(id: s(t, "id"), title: s(t, "title"), due: s(t, "due"))) }
            if let l = v["lastContact"], let d = l["day"]?.string { lastDay = d; lastHow = s(l, "how") }
            if let n = v["next"], let t = n["title"]?.string { nextTitle = t; nextDay = s(n, "day"); nextTime = n["allDay"]?.bool == true ? "" : s(n, "start") }
        }
        static func subject(_ t: String) -> String { t.isEmpty ? "(no subject)" : t }
    }

    /// The one timeline, newest first (things of a day in this order: recordings, meetings, sessions, mail, chat, kept, Log). A
    /// session written the day of a meeting in the calendar is that meeting's notes; a Log line about a recording listed here is
    /// that meeting again, so it is left out; a meeting both calendars hold shows once.
    static func beats(_ a: Answer, device: [Met] = [], sessions: [WorkstreamText.Session], kept: [Kept], log: [LogLine]) -> [Beat] {
        var all: [Beat] = a.recordings
        var met: [Met] = a.meetings
        for m in device where !met.contains(where: { $0.day == m.day && $0.title.lowercased() == m.title.lowercased() }) {
            // recorded: the recording stands for it when it carries the meeting's name
            if a.recordings.contains(where: { $0.day == m.day && $0.title.lowercased() == m.title.lowercased() }) { continue }
            met.append(m)
        }
        var used = Set<String>()
        for (k, m) in met.enumerated() {
            let s = sessions.first { $0.date == m.day && !used.contains($0.path) }
            if let s { used.insert(s.path) }
            all.append(Beat(id: "met\(k)", day: m.day, kind: .meeting, title: m.title, note: m.time.isEmpty ? "met" : m.time, session: s?.path ?? ""))
        }
        for s in sessions where !used.contains(s.path) {
            all.append(Beat(id: s.path, day: s.date, kind: .session, title: s.title, note: "session", opens: s.path))
        }
        all += a.mail
        if let c = a.chat { all.append(c) }
        for k in kept { all.append(Beat(id: "k-" + k.id, day: k.day, kind: .kept, title: k.title, note: "kept", opens: k.path)) }
        let listed = Set(a.recordings.map(\.opens))
        for (k, l) in log.enumerated() where l.recording.isEmpty || !listed.contains(l.recording) {
            all.append(Beat(id: "log\(k)", day: l.day, kind: .log, title: l.text, note: "", opens: l.recording))
        }
        let sorted = all.enumerated().sorted { x, y in
            x.element.day != y.element.day ? x.element.day > y.element.day : x.offset < y.offset
        }
        return sorted.map(\.element)
    }

    /// All that is empty, in one line: "Nothing waiting on Ana, nothing you owe them, no meeting booked"; nil when nothing is.
    static func emptyLine(_ name: String, theyOwe: Bool, youOwe: Bool, last: Bool, next: Bool) -> String? {
        var out: [String] = []
        if !theyOwe { out.append("nothing waiting on \(callThem(name))") }
        if !youOwe { out.append("nothing you owe them") }
        if !last { out.append("no contact on record") }
        if !next { out.append("no meeting booked") }
        guard let f = out.first else { return nil }
        out[0] = f.prefix(1).uppercased() + f.dropFirst()
        return out.joined(separator: ", ")
    }
}
