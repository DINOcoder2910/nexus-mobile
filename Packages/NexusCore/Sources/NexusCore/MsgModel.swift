// Nexus Messages on the iPad and iPhone: a conversation's history (the lines this device kept, each {seq, at, id, from, dev, m}
// with `m` the opened message) folded into what the chat shows. The same rules as the laptop's msg.rs `fold`: replies, reactions
// (one per person), edits and deletes by their sender only, read ticks (writing counts as reading), call notes.
import Foundation

public struct MsgFile: Equatable {
    public var name: String
    public var mime: String
    public var size: Int
    public var kind: String
    public var voice: Bool
    public var dur: Double
    public init(name: String, mime: String, size: Int, kind: String, voice: Bool, dur: Double) {
        self.name = name; self.mime = mime; self.size = size; self.kind = kind; self.voice = voice; self.dur = dur
    }
}

public struct MsgReaction: Equatable {
    public var emoji: String
    public var who: [String]
    public init(emoji: String, who: [String]) { self.emoji = emoji; self.who = who }
}

/// a poll in a message (msg.rs): its question, its answers with who picked each, one pick or several
public struct MsgPoll: Equatable {
    public var q: String
    public var multi: Bool
    public var opts: [MsgReaction]
    /// a quiz: the right answer's place, and why (shown once you've answered; each person's first answer counts)
    public var answer: Int? = nil
    public var why: String? = nil
    /// ended by whoever asked (the laptop's round 52): no more votes count
    public var closed = false
    public init(q: String, multi: Bool, opts: [MsgReaction], answer: Int? = nil, why: String? = nil) { self.q = q; self.multi = multi; self.opts = opts; self.answer = answer; self.why = why }
}

/// a Nexus task shared into a chat (msg.rs `card`): a friend can add it to their own Nexus
/// a link's card as the sender's laptop made it (round 28): only an http(s) url, short words and a small data: picture
public struct MsgLink: Equatable {
    public var url: String, title: String, desc: String, site: String
    public var img: String?
    public init?(_ v: JSONValue?) {
        let url = v?["url"]?.string ?? "", title = v?["title"]?.string ?? ""
        guard url.hasPrefix("https://") || url.hasPrefix("http://"), !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        self.url = url; self.title = String(title.prefix(200))
        desc = String((v?["desc"]?.string ?? "").prefix(300)); site = String((v?["site"]?.string ?? "").prefix(80))
        let i = v?["img"]?.string ?? ""
        img = i.count < 400_000 && ["data:image/jpeg;base64,", "data:image/png;base64,", "data:image/webp;base64,", "data:image/gif;base64,"].contains(where: { i.hasPrefix($0) }) ? i : nil
    }
}

/// a study call planned in a chat (the laptop's round 39): what for, when (ms), voice or video, who's in
public struct MsgPlan: Equatable {
    public var title: String, at: Double, video: Bool, going: [String]
    public init(title: String, at: Double, video: Bool, going: [String]) { self.title = title; self.at = at; self.video = video; self.going = going }
}

/// a study session started in a study group (the laptop's msg.rs `session`): a shared countdown to `until` (ms) anyone can join
/// (`rsvp` events), who's in
public struct MsgSession: Equatable {
    public var title: String
    public var mins: Int
    public var until: Double
    public var video: Bool
    public var going: [String]
    public init(title: String, mins: Int, until: Double, video: Bool, going: [String]) {
        self.title = title; self.mins = mins; self.until = until; self.video = video; self.going = going
    }
    /// seconds left at `now` (ms), never below nought
    public func left(now: Double) -> Double { max(0, (until - now) / 1000) }
    /// the minutes a timer joined at `now` runs for, to the session's end (5 at the least, as the laptop's Join)
    public func joinMinutes(now: Double) -> Int {
        let raw: Double = ((until - now) / 60_000).rounded()
        let m: Double = Swift.min(600, Swift.max(5, raw))
        return Int(m)
    }
    /// the focus of a timer already running since `since` (ms) that joins at `now`: a focus counts from the timer's own start
    public func focusMinutes(now: Double, since: Double) -> Int {
        joinMinutes(now: now) + Int((max(0, now - since) / 60_000).rounded())
    }
    /// "42:10 left · 2 in", or "50 min · over" once it has ended (the laptop's SessionBody)
    public func line(now: Double) -> String {
        let s: Double = left(now: now)
        if s <= 0 { return "\(mins) min · over" }
        return "\(MsgModel.clock(s)) left · \(going.count) in"
    }
}

/// a shared to-do list (the laptop's round 46): anyone ticks (done = who) or adds
public struct MsgList: Equatable {
    public struct Item: Equatable { public var text: String; public var done: String? }
    public var title: String, items: [Item]
}

public struct MsgCard: Equatable {
    public var title: String
    public var due: String?
    public init(title: String, due: String?) { self.title = title; self.due = due }
}

public struct MsgItem: Identifiable, Equatable {
    public var id: String
    public var from: String
    public var name: String
    public var mine: Bool
    public var system: Bool
    public var at: Double
    public var text: String
    public var gist: String
    public var file: MsgFile?
    public var broken: Bool
    public var replyName: String?
    /// the id of the message this one answers (a tap on the quote goes there)
    public var replyId: String? = nil
    public var replyText: String?
    public var edited: Bool
    public var deleted: Bool
    public var reactions: [MsgReaction]
    public var read: Bool
    public var call: Bool
    public var missed: Bool
    /// the words @mention me (msg.rs `mentions`): it reaches me even in a muted chat
    public var mention: Bool = false
    /// forwarded from another chat
    public var fwd: Bool = false
    /// a poll (its answers in `opts[i].emoji`, who picked it in `who`)
    public var poll: MsgPoll? = nil
    /// a shared task
    public var card: MsgCard? = nil
    public var link: MsgLink? = nil
    public var plan: MsgPlan? = nil
    public var list: MsgList? = nil
    /// a study session's countdown (study groups)
    public var session: MsgSession? = nil
    /// disappearing messages: when it goes (ms), from the chat's timer when it was sent
    public var expires: Double? = nil
}

public enum MsgModel {
    static func str(_ v: JSONValue?, _ k: String) -> String { v?[k]?.string ?? "" }

    /// a message the list and notifications show (not a reaction, an edit, a read)
    public static func shown(_ m: JSONValue?) -> Bool {
        let t = str(m, "t")
        return t == "text" || t == "file" || t == "calllog" || t == "poll" || t == "plan" || t == "list" || t == "session"
    }
    /// "1:05:00" or "42:10" (the laptop's timer.ts `fmtClock`)
    public static func clock(_ secs: Double) -> String {
        let n = Int(secs.rounded(.up))
        let h = n / 3600
        let m = (n % 3600) / 60
        let s = n % 60
        if h > 0 { return "\(h):" + String(format: "%02d:%02d", m, s) }
        return "\(m):" + String(format: "%02d", s)
    }
    public static func mmss(_ s: Double) -> String {
        let n = Int(s.rounded())
        return "\(n / 60):" + String(format: "%02d", n % 60)
    }
    /// what a message says in a list or a notification
    public static func gist(_ m: JSONValue?) -> String {
        let t = str(m, "t")
        if t == "poll" { return "📊 \(str(m, "q"))" }
        if t == "plan" { return "📅 \(str(m, "title"))" }
        if t == "list" { return "☑ \(str(m, "title"))" }
        if t == "session" { return "⏱ \(str(m, "title")) · \(Int(m?["mins"]?.number ?? 0)) min" }
        if str(m?["card"], "kind") == "task" { return "✅ \(str(m?["card"], "title"))" }
        if t == "calllog" {
            let what = m?["video"]?.bool == true ? "🎥 Video call" : "📞 Voice call"
            return m?["missed"]?.bool == true ? "\(what) · missed" : "\(what) · \(mmss(m?["secs"]?.number ?? 0))"
        }
        if t != "file" { return str(m, "text") }
        let what: String
        switch str(m, "kind") {
        case "image": what = "📷 Photo"
        case "video": what = "🎬 Video"
        case "audio": what = m?["voice"]?.bool == true ? "🎤 Voice note (\(mmss(m?["dur"]?.number ?? 0)))" : "🎵 \(str(m, "name"))"
        default: what = "📎 \(str(m, "name"))"
        }
        let cap = str(m, "text")
        return cap.isEmpty ? what : "\(what): \(cap)"
    }
    public static func kind(ofMime mime: String) -> String {
        if mime.hasPrefix("image/") { return "image" }
        if mime.hasPrefix("video/") { return "video" }
        if mime.hasPrefix("audio/") { return "audio" }
        return "file"
    }

    /// `@first name` (so `@full name` too) or `@everyone` as a word, any case, not an email address (msg.rs `mentions`)
    public static func mentions(_ text: String, _ name: String) -> Bool {
        guard let first = name.lowercased().split(separator: " ").first.map(String.init), !first.isEmpty else { return false }
        return text.lowercased().split(whereSeparator: { $0.isWhitespace }).contains { raw in
            let w = raw.drop { !$0.isLetter && !$0.isNumber && $0 != "@" }
            guard w.first == "@" else { return false }
            let word = String(w.dropFirst().prefix { $0.isLetter || $0.isNumber })
            return word == first || word == "everyone"
        }
    }

    /// the pinned messages' ids, the latest pin first (msg.rs: a sealed {t:"pin", to, on}); `fold` drops deleted ones
    public static func pinned(lines: [JSONValue], items: [MsgItem]) -> [MsgItem] {
        var ids: [String] = []
        for l in lines where str(l["m"], "t") == "pin" {
            let to = str(l["m"], "to")
            ids.removeAll { $0 == to }
            if l["m"]?["on"]?.bool != false { ids.insert(to, at: 0) }
        }
        return ids.compactMap { id in items.first { $0.id == id && !$0.deleted } }
    }

    /// The chat as shown: its messages, oldest first. `members`: the conversation's members (for read ticks).
    /// the chat's disappearing-messages timer now (seconds, 0 off), as msg.rs
    public static func timer(_ lines: [JSONValue]) -> Double {
        lines.last(where: { str($0["m"], "t") == "timer" }).map { max(0, $0["m"]?["secs"]?.number ?? 0) } ?? 0
    }
    /// the ids of lines to drop from this device's history: messages whose time is up and what pointed at them (msg.rs `prune`)
    public static func expired(_ lines: [JSONValue], now: Double) -> Set<String> {
        var timer = 0.0, gone = Set<String>()
        for l in lines {
            let t = str(l["m"], "t")
            if t == "timer" { timer = l["m"]?["secs"]?.number ?? 0 }
            else if ["text", "file", "broken", "poll"].contains(t), timer > 0, (l["at"]?.number ?? 0) + timer * 1000 <= now { gone.insert(str(l, "id")) }
        }
        if gone.isEmpty { return gone }
        for l in lines where gone.contains(str(l["m"], "to")) { gone.insert(str(l, "id")) }
        return gone
    }
    public static func timerWord(_ secs: Double) -> String {
        let s = Int(secs)
        if s % (7 * 86400) == 0 && s >= 7 * 86400 { let w = s / (7 * 86400); return w == 1 ? "1 week" : "\(w) weeks" }
        if s % 86400 == 0 { let d = s / 86400; return d == 1 ? "1 day" : "\(d) days" }
        if s % 3600 == 0 { let h = s / 3600; return h == 1 ? "1 hour" : "\(h) hours" }
        let m = max(1, s / 60); return m == 1 ? "1 minute" : "\(m) minutes"
    }

    public static func fold(lines: [JSONValue], me: String, members: [String], nameOf: (String) -> String, now: Double = Date().timeIntervalSince1970 * 1000) -> [MsgItem] {
        var msgs: [MsgItem] = []
        var timer = 0.0
        let myName = nameOf(me)
        var at: [String: Int] = [:]
        var reads: [String: Double] = [:]
        for l in lines {
            let id = str(l, "id")
            let from = str(l, "from")
            let b = l["m"]
            let when = l["at"]?.number ?? 0
            switch str(b, "t") {
            case "text", "file", "broken":
                reads[from] = max(reads[from] ?? 0, when)
                var replyName: String? = nil
                var replyText: String? = nil
                if let r = b?["reply"]?.string, let i = at[r] {
                    replyName = msgs[i].name
                    replyText = msgs[i].file != nil ? msgs[i].gist : msgs[i].text
                }
                let broken = str(b, "t") == "broken"
                var file: MsgFile? = nil
                if str(b, "t") == "file" {
                    file = MsgFile(name: str(b, "name"), mime: str(b, "mime"), size: Int(b?["size"]?.number ?? 0), kind: str(b, "kind"),
                                   voice: b?["voice"]?.bool == true, dur: b?["dur"]?.number ?? 0)
                }
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: false, at: when,
                                    text: broken ? "This message couldn't be opened on this device." : str(b, "text"), gist: gist(b), file: file, broken: broken,
                                    replyName: replyName, replyText: replyText, edited: false, deleted: false, reactions: [], read: false, call: false, missed: false,
                                    mention: from != me && mentions(str(b, "text"), myName), fwd: b?["fwd"]?.bool == true,
                                    card: str(b?["card"], "kind") == "task" ? MsgCard(title: str(b?["card"], "title"), due: b?["card"]?["due"]?.string) : nil))
                if timer > 0 { msgs[msgs.count - 1].expires = when + timer * 1000 }
                msgs[msgs.count - 1].link = MsgLink(b?["link"])
                if replyName != nil { msgs[msgs.count - 1].replyId = b?["reply"]?.string }
            case "timer":
                timer = max(0, b?["secs"]?.number ?? 0)
                let who = from == me ? "You" : nameOf(from)
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: true, at: when,
                                    text: timer > 0 ? "\(who) turned on disappearing messages: \(timerWord(timer))" : "\(who) turned off disappearing messages",
                                    gist: "", file: nil, broken: false, replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false,
                                    call: false, missed: false))
            case "poll":
                var opts: [MsgReaction] = []
                for o in b?["opts"]?.array ?? [] { if let t = o.string { opts.append(MsgReaction(emoji: t, who: [])) } }
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: false, at: when, text: "", gist: gist(b), file: nil, broken: false,
                                    replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false, call: false, missed: false,
                                    poll: MsgPoll(q: str(b, "q"), multi: b?["multi"]?.bool == true, opts: opts, answer: b?["answer"]?.number.map { Int($0) },
                                                  why: b?["why"]?.string.flatMap { $0.isEmpty ? nil : $0 })))
                if timer > 0 { msgs[msgs.count - 1].expires = when + timer * 1000 }
            case "plan":
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: false, at: when, text: "", gist: gist(b), file: nil, broken: false,
                                    replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false, call: false, missed: false))
                msgs[msgs.count - 1].plan = MsgPlan(title: str(b, "title"), at: b?["at"]?.number ?? 0, video: b?["video"]?.bool == true, going: [from])
                if timer > 0 { msgs[msgs.count - 1].expires = when + timer * 1000 }
            case "session":
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: false, at: when, text: "", gist: gist(b), file: nil, broken: false,
                                    replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false, call: false, missed: false))
                let mins: Int = Int(b?["mins"]?.number ?? 0)
                msgs[msgs.count - 1].session = MsgSession(title: str(b, "title"), mins: mins, until: b?["until"]?.number ?? 0, video: b?["video"]?.bool == true, going: [from])
            case "list":
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: false, at: when, text: "", gist: gist(b), file: nil, broken: false,
                                    replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false, call: false, missed: false))
                msgs[msgs.count - 1].list = MsgList(title: str(b, "title"), items: (b?["items"]?.array ?? []).compactMap { $0.string.map { MsgList.Item(text: $0, done: nil) } })
            case "tick":
                guard let i = at[str(b, "to")], var l = msgs[i].list else { continue }
                let add = str(b, "add").trimmingCharacters(in: .whitespaces)
                if !add.isEmpty { if l.items.count < 60 { l.items.append(.init(text: String(add.prefix(200)), done: nil)) } }
                else if let n = b?["i"]?.number.map({ Int($0) }), l.items.indices.contains(n) { l.items[n].done = b?["done"]?.bool == true ? (from == me ? "You" : nameOf(from)) : nil }
                msgs[i].list = l
            case "rsvp":
                // a planned call's I'm in, or joining (and leaving) a study session
                guard let i = at[str(b, "to")] else { continue }
                let on = b?["on"]?.bool == true
                if var p = msgs[i].plan {
                    p.going.removeAll { $0 == from }
                    if on { p.going.append(from) }
                    msgs[i].plan = p
                }
                if var ses = msgs[i].session {
                    ses.going.removeAll { $0 == from }
                    if on { ses.going.append(from) }
                    msgs[i].session = ses
                }
            case "pollend":
                guard let i = at[str(b, "to")], var p = msgs[i].poll, msgs[i].from == from else { continue }
                p.closed = true
                msgs[i].poll = p
            case "vote":
                // one vote per person: the latest replaces theirs
                guard let i = at[str(b, "to")], var p = msgs[i].poll else { continue }
                if p.closed { continue }
                if p.answer != nil && p.opts.contains(where: { $0.who.contains(from) }) { continue }
                for k in p.opts.indices { p.opts[k].who.removeAll { $0 == from } }
                var n = 0
                for v in b?["picks"]?.array ?? [] {
                    let k = Int(v.number ?? -1)
                    if n > 0 && !p.multi { break }
                    if k >= 0 && k < p.opts.count { p.opts[k].who.append(from) }
                    n += 1
                }
                msgs[i].poll = p
            case "calllog":
                at[id] = msgs.count
                let who = from == me ? "You" : nameOf(from)
                let g = gist(b)
                let rest = g.split(separator: " ", maxSplits: 1).last.map(String.init) ?? g
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: true, at: when, text: "\(who) called: \(rest)", gist: g,
                                    file: nil, broken: false, replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false,
                                    call: true, missed: b?["missed"]?.bool == true))
            case "meta":
                at[id] = msgs.count
                let who = from == me ? "You" : nameOf(from)
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: true, at: when, text: b?["self"]?.bool == true ? "Just you: notes, photos and files you send here reach your other devices, encrypted" : "\(who) named the group \"\(str(b, "title"))\"",
                                    gist: "", file: nil, broken: false, replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false,
                                    call: false, missed: false))
            case "pin":
                guard let i = at[str(b, "to")] else { continue }
                let who = from == me ? "You" : nameOf(from)
                let on = b?["on"]?.bool != false
                let what = String((msgs[i].file != nil && msgs[i].text.isEmpty ? msgs[i].gist : msgs[i].text).prefix(60))
                at[id] = msgs.count
                msgs.append(MsgItem(id: id, from: from, name: nameOf(from), mine: from == me, system: true, at: when, text: "\(who) \(on ? "pinned" : "unpinned") \"\(what)\"",
                                    gist: "", file: nil, broken: false, replyName: nil, replyText: nil, edited: false, deleted: false, reactions: [], read: false,
                                    call: false, missed: false))
            case "react":
                guard let i = at[str(b, "to")] else { continue }
                var rs = msgs[i].reactions
                for k in rs.indices { rs[k].who.removeAll { $0 == from } }
                rs.removeAll { $0.who.isEmpty }
                let e = str(b, "emoji")
                if !e.isEmpty {
                    if let k = rs.firstIndex(where: { $0.emoji == e }) { rs[k].who.append(from) } else { rs.append(MsgReaction(emoji: e, who: [from])) }
                }
                msgs[i].reactions = rs
            case "edit":
                guard let i = at[str(b, "to")], msgs[i].from == from, !msgs[i].deleted else { continue }
                msgs[i].text = str(b, "text")
                msgs[i].edited = true
            case "del":
                guard let i = at[str(b, "to")], msgs[i].from == from else { continue }
                msgs[i].text = ""
                msgs[i].deleted = true
                msgs[i].reactions = []
            case "read":
                reads[from] = max(reads[from] ?? 0, b?["at"]?.number ?? 0)
            default:
                continue
            }
        }
        // ticks on my messages: read once every other member has read past it
        let others = members.filter { $0 != me }
        for i in msgs.indices where msgs[i].mine && !msgs[i].system {
            let t = msgs[i].at
            msgs[i].read = !others.isEmpty && others.allSatisfy { (reads[$0] ?? 0) >= t }
        }
        return msgs.filter { ($0.expires ?? .infinity) > now }
    }

    /// "https://host:8443#nx-…" (an invite as the laptop makes it) split into the server and the code
    public static func splitInvite(_ s: String) -> (server: String, code: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hash = t.firstIndex(of: "#") else { return ("", t) }
        var server = String(t[..<hash])
        while server.hasSuffix("/") { server.removeLast() }
        return (server, String(t[t.index(after: hash)...]))
    }
}
