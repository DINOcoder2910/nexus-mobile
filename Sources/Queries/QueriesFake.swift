import Foundation
import NexusCore

/// The pretend G14 for `-NexusTestQueries` (UITests/QueriesTests): the sample's Nexus project has a mailbox, and four invented people
/// wrote to it. It answers the queries' commands and the mail commands sent with that box as the laptop's enquiries.rs does, opens no
/// other app and reaches no network. `-NexusTestQueriesOffline`: nothing answers, as with no connection.
@MainActor
final class QueriesFake {
    static let shared = QueriesFake()
    nonisolated static let on = ProcessInfo.processInfo.arguments.contains("-NexusTestQueries")
    nonisolated static let offline = ProcessInfo.processInfo.arguments.contains("-NexusTestQueriesOffline")

    private typealias Fields = [(String, JSONValue)]
    private struct Someone {
        var id: String
        var name: String
        var email: String
        var phone: String
        var prefers: String
        var ask: String
        var words: String
        var wrote: Double
        var closed = false
        var marks: [(id: String, at: Double, out: Bool, channel: String)] = []
        /// calls: ended 0 when it wasn't said
        var calls: [(id: String, at: Double, ended: Double, missed: Bool, note: String)] = []
        /// their mails after the first, and his
        var more: [(id: String, at: Double, out: Bool, words: String)] = []
        var drafts: [String: (subject: String, body: String)] = [:]
        var was: [String: (channel: String, draft: (subject: String, body: String)?)] = [:]
        var writingUntil: Double = 0
    }
    private var people: [Someone] = []
    private var outbox: [String: (at: Double, args: JSONValue)] = [:]
    private var count = 0

    private static var now: Double { Date().timeIntervalSince1970 * 1000 }

    init() {
        let now = Self.now
        let hour = 3_600_000.0
        var asha = Someone(id: "q0000000000a1", name: "Asha Sample", email: "asha@example.com", phone: "+1 202 555 0142", prefers: "whatsapp",
                           ask: "Wants to try the glasses for her father",
                           words: "Hello,\n\nMy father lost his sight last year. Could he try the glasses before we buy a pair? We are free most weekends.\n\nAsha",
                           wrote: now - 3 * hour)
        asha.drafts = [
            "email": (subject: "Trying the glasses", body: "Hi Asha,\n\nThank you for writing. We would love your father to try them. Would a Saturday suit you both?\n\nBest,\nThe team"),
            "sms": (subject: "", body: "Hi Asha, thanks for writing about the glasses. Would a Saturday suit you and your father to try them?"),
            "whatsapp": (subject: "", body: "Hi Asha, thank you for writing about the glasses & your father. Would a Saturday suit you both to try them?"),
        ]
        var sam = Someone(id: "q0000000000a2", name: "Sam Placeholder", email: "", phone: "202 555 0117", prefers: "",
                          ask: "Asks what the glasses cost", words: "How much are they, and do you post them abroad?", wrote: now - 28 * hour)
        sam.drafts = [
            "sms": (subject: "", body: "Hi Sam, thanks for asking. We are still testing, so there is no price yet. May I write when there is?"),
            "whatsapp": (subject: "", body: "Hi Sam, thanks for asking. We are still testing, so there is no price yet. May I write when there is?"),
        ]
        var trust = Someone(id: "q0000000000a3", name: "Example Sight Trust", email: "hello@example.org", phone: "", prefers: "email",
                            ask: "Offers a day of testing with ten people", words: "We run a weekly group and could host a testing day.", wrote: now - 98 * hour)
        trust.more = [(id: "o1", at: now - 50 * hour, out: true, words: "Thank you, we would like that very much. Could we speak this week?")]
        var lee = Someone(id: "q0000000000a4", name: "Lee Example", email: "lee@example.com", phone: "", prefers: "", ask: "Wanted a brochure",
                          words: "Please send me a brochure.", wrote: now - 200 * hour)
        lee.closed = true
        people = [asha, sam, trust, lee]
    }

    /// nil: not one of these commands (the pretend Gmail answers it, MailFake)
    func answer(_ cmd: String, _ a: JSONValue) throws -> JSONValue? {
        let mine = cmd.hasPrefix("quer") || !(a["box"]?.string ?? "").isEmpty
        guard mine else { return nil }
        if Self.offline { throw MailError(words: "The Internet connection appears to be offline.") }
        let project = a["project"]?.string ?? a["box"]?.string ?? ""
        tick()
        switch cmd {
        case "queries": return page(project)
        case "queryDo": return try change(project, a)
        case "queryUndo": return undo(a)
        case "mailSync": return .object([("ok", .bool(true))])
        case "mailTemplates", "mailContacts": return .object([("items", .array([]))])
        case "mailSaveDraft": return .object([("draftId", .string("qd1"))])
        case "mailSend":
            count += 1
            let id = "qout\(count)"
            let at = a["at"]?.number ?? Self.now + 8000
            outbox[id] = (at: at, args: a)
            return .object([("ok", .bool(true)), ("queued", .string(id)), ("at", .number(at)), ("later", .bool(a["at"] != nil))])
        case "mailUnsend":
            guard let o = outbox.removeValue(forKey: a["id"]?.string ?? "") else { throw MailError(words: "It has already gone.") }
            return .object([("ok", .bool(true)), ("args", o.args.setting("box", nil))])
        default: throw MailError(words: "Not here: \(cmd)")
        }
    }

    /// what waited long enough has gone: whoever it was to has been followed up
    private func tick() {
        let now = Self.now
        for (id, o) in outbox where o.at <= now {
            outbox[id] = nil
            let to = o.args["to"]?.string ?? ""
            guard let i = people.firstIndex(where: { !$0.email.isEmpty && to.contains($0.email) }) else { continue }
            people[i].more.append((id: id, at: now, out: true, words: o.args["body"]?.string ?? ""))
        }
    }

    private func change(_ project: String, _ a: JSONValue) throws -> JSONValue {
        let id = a["id"]?.string ?? ""
        let what = a["do"]?.string ?? ""
        let channel = a["channel"]?.string ?? ""
        guard let i = people.firstIndex(where: { $0.id == id }) else { throw MailError(words: "That person isn't there.") }
        count += 1
        var token = ""
        var words = ""
        let label = channel == "sms" ? "SMS" : (channel == "whatsapp" ? "WhatsApp" : "email")
        switch what {
        case "sent", "replied":
            people[i].marks.append((id: "m\(count)", at: Self.now, out: what == "sent", channel: channel))
            words = (what == "sent" ? "Followed up by " : "Replied by ") + label
            token = "mark:m\(count)"
        case "called":
            let at: Double = a["at"]?.number ?? Self.now
            let missed: Bool = a["answered"]?.bool == false
            let minutes: Double = missed ? 0 : (a["minutes"]?.number ?? 0)
            people[i].calls.append((id: "c\(count)", at: at, ended: minutes > 0 ? at + minutes * 60_000 : 0, missed: missed, note: a["note"]?.string ?? ""))
            words = missed ? "Logged a call, no answer" : "Logged a call"
            token = "call:c\(count)"
        case "close":
            people[i].closed = true
            words = "Closed"
            token = "close"
        case "reopen":
            people[i].closed = false
            words = "Open again"
            token = "reopen"
        case "draft":
            people[i].was["d\(count)"] = (channel: channel, draft: people[i].drafts[channel])
            people[i].drafts[channel] = (subject: a["subject"]?.string ?? "", body: a["body"]?.string ?? "")
            words = "Saved the \(label) draft"
            token = "draft:d\(count)"
        case "redraft":
            people[i].writingUntil = Self.now + 2000
            words = "Claude is writing it again"
        default: throw MailError(words: "do is sent, replied, close, reopen, draft or redraft")
        }
        var o: Fields = [("ok", .bool(true)), ("words", .string(words))]
        if !token.isEmpty { o.append(("undo", .object([("project", .string(project)), ("id", .string(id)), ("token", .string(token))]))) }
        return .object(o)
    }

    private func undo(_ a: JSONValue) -> JSONValue {
        let parts = (a["token"]?.string ?? "").split(separator: ":").map(String.init)
        guard let kind = parts.first, let i = people.firstIndex(where: { $0.id == a["id"]?.string }) else {
            return .object([("ok", .bool(false)), ("kept", .string("they are gone"))])
        }
        let x = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "mark": people[i].marks.removeAll { $0.id == x }
        case "call": people[i].calls.removeAll { $0.id == x }
        case "close": people[i].closed = false
        case "reopen": people[i].closed = true
        default: if let w = people[i].was[x] { people[i].drafts[w.channel] = w.draft }
        }
        return .object([("ok", .bool(true)), ("kept", .null)])
    }

    private func page(_ project: String) -> JSONValue {
        guard project == "nexus" else {
            return .object([("project", .string(project)), ("name", .string("")), ("mailbox", .null), ("people", .array([]))])
        }
        var box: Fields = [("address", .string("hello@project.example")), ("connected", .bool(true)), ("reconnect", .bool(false))]
        box.append(("syncedAt", .number(Self.now - 120_000)))
        box.append(("readAt", .number(Self.now - 120_000)))
        box.append(("reading", .bool(false)))
        box.append(("error", .null))
        box.append(("country", .string("")))
        return .object([("project", .string(project)), ("name", .string("Nexus")), ("mailbox", .object(box)), ("people", .array(people.map(shown)))])
    }

    private func shown(_ p: Someone) -> JSONValue {
        var said: [JSONValue] = [message("i1", p.wrote, out: false, p.words)]
        var heard = p.wrote
        var last: (at: Double, channel: String)?
        for m in p.more {
            said.append(message(m.id, m.at, out: m.out, m.words))
            if m.out { last = (at: m.at, channel: "email") } else { heard = max(heard, m.at) }
        }
        var marks: [JSONValue] = []
        for m in p.marks {
            marks.append(.object([("id", .string(m.id)), ("at", .number(m.at)), ("dir", .string(m.out ? "out" : "in")), ("channel", .string(m.channel)), ("by", .string("you"))]))
            if m.out { last = (at: m.at, channel: m.channel) } else { heard = max(heard, m.at) }
        }
        var calls: [JSONValue] = []
        for c in p.calls {
            var o: Fields = [("id", .string(c.id)), ("at", .number(c.at)), ("missed", .bool(c.missed)), ("note", .string(c.note))]
            if c.ended > 0 { o.append(("ended", .number(c.ended))) }
            calls.append(.object(o))
            if c.at > (last?.at ?? 0) { last = (at: c.at, channel: "call") }
        }
        var status = "new"
        if let l = last { status = heard > l.at ? "replied" : "followed" }
        if p.closed { status = "closed" }
        var drafts: Fields = []
        for (c, d) in p.drafts { drafts.append((c, .object([("subject", .string(d.subject)), ("body", .string(d.body)), ("at", .number(0))]))) }
        var o: Fields = [("id", .string(p.id)), ("at", .number(p.wrote)), ("name", .string(p.name)), ("email", .string(p.email)), ("phone", .string(p.phone))]
        o.append(("contacts", .array([])))
        o.append(("prefers", .string(p.prefers)))
        o.append(("ask", .string(p.ask)))
        o.append(("status", .string(status)))
        if let l = last { o.append(("followed", .object([("at", .number(l.at)), ("channel", .string(l.channel))]))) } else { o.append(("followed", .null)) }
        o.append(("heard", .number(heard)))
        o.append(("messages", .array(said)))
        o.append(("marks", .array(marks)))
        o.append(("calls", .array(calls)))
        o.append(("drafts", .object(drafts)))
        o.append(("compose", compose(p)))
        if let w = Queries.waNumber(p.phone, country: "") { o.append(("wa", .string(w))) } else { o.append(("wa", .null)) }
        o.append(("drafting", .bool(p.writingUntil > Self.now)))
        return .object(o)
    }

    private func message(_ id: String, _ at: Double, out: Bool, _ words: String) -> JSONValue {
        .object([("id", .string(id)), ("at", .number(at)), ("dir", .string(out ? "out" : "in")), ("channel", .string("email")), ("subject", .string("")), ("words", .string(words))])
    }

    private func compose(_ p: Someone) -> JSONValue {
        guard !p.email.isEmpty, let d = p.drafts["email"], !d.body.isEmpty else { return .null }
        let first = "To: \(p.name) <\(p.email)>. Move this to the To field and delete this line."
        var o: Fields = [("to", .string("")), ("cc", .string("")), ("bcc", .string(""))]
        o.append(("subject", .string(d.subject)))
        o.append(("body", .string(first + "\n\n" + d.body)))
        return .object(o)
    }
}
