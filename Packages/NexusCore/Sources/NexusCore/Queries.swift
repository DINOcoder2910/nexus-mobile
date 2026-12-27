import Foundation

/// The people who write to a side project's own mailbox (Dec 22 2026, the laptop's desktop/backend/src/enquiries.rs and
/// screens/Queries.tsx), as the project's page shows them: what they asked, how to reach them, a follow-up drafted for each way they
/// left, and where it stands. The answers come from the G14 through the hub's mail door (`queries`, `queryDo`, `queryUndo`); nothing
/// here can send: an email is made out to the person, for his own press of Send, and SMS and WhatsApp are links with the words in them.
public enum Queries {
    public enum Channel: String, CaseIterable, Sendable {
        case email, sms, whatsapp
        public var label: String {
            switch self {
            case .email: return "Email"
            case .sms: return "SMS"
            case .whatsapp: return "WhatsApp"
            }
        }
        /// "You followed up by SMS"
        public var by: String {
            switch self {
            case .email: return "by email"
            case .sms: return "by SMS"
            case .whatsapp: return "on WhatsApp"
            }
        }
    }

    public enum Status: String, Sendable { case new, followed, replied, closed }

    public struct Contact: Equatable, Sendable {
        public var what: String
        public var value: String
    }
    /// what was said (a mail), or a press that says a text was sent or answered (`mark`, no words)
    public struct Line: Equatable, Identifiable, Sendable {
        public var id: String
        public var at: Double
        public var mine: Bool
        public var channel: Channel
        public var words: String
        public var mark: Bool
        /// a call: made in Nexus (recorded) or logged by hand; `words` is what came of it
        public var call: Call?
        public init(id: String, at: Double, mine: Bool, channel: Channel, words: String, mark: Bool, call: Call? = nil) {
            self.id = id
            self.at = at
            self.mine = mine
            self.channel = channel
            self.words = words
            self.mark = mark
            self.call = call
        }
    }
    public struct Call: Equatable, Sendable {
        /// 0 when it wasn't said
        public var minutes: Int
        /// nobody picked up
        public var missed: Bool
        public var recorded: Bool
        public init(minutes: Int = 0, missed: Bool = false, recorded: Bool = false) {
            self.minutes = minutes
            self.missed = missed
            self.recorded = recorded
        }
    }
    public struct Draft: Equatable, Sendable {
        public var subject: String
        public var body: String
        public init(subject: String = "", body: String = "") { self.subject = subject; self.body = body }
    }
    public struct Person: Equatable, Identifiable, Sendable {
        public var id: String
        public var name = ""
        public var email = ""
        public var phone = ""
        public var contacts: [Contact] = []
        public var prefers = ""
        public var ask = ""
        public var status = Status.new
        public var followedAt: Double = 0
        /// nil when it was a call, or he hasn't
        public var followedBy: Channel?
        /// when they last wrote (ms), and when they first did
        public var heard: Double = 0
        public var wrote: Double = 0
        /// the log: mails, marks and calls, oldest first
        public var lines: [Line] = []
        public var drafts: [Channel: Draft] = [:]
        /// what the composer opens with (`mail`); nil when they left no address or there is no draft
        public var compose: Compose?
        /// their number as WhatsApp takes it, when the country is known
        public var wa: String?
        /// Claude is writing the drafts
        public var drafting = false
        public init(id: String) { self.id = id }

        /// the call his last word to them was, when it was one
        public var lastCall: Call? { followedAt > 0 ? lines.last { $0.call != nil && $0.at == followedAt }?.call : nil }
        public var who: String { [name, email, phone].first { !$0.isEmpty } ?? "Someone" }
        /// new, or answered since: waiting on him
        public var needsYou: Bool { status == .new || status == .replied }
        /// the ways he can write to them
        public var channels: [Channel] { Channel.allCases.filter { $0 == .email ? !email.isEmpty : !phone.isEmpty } }
        /// the way they asked for when he can, else the first
        public var firstChannel: Channel { channels.first { $0.rawValue == prefers } ?? channels.first ?? .email }
        /// "Prefers WhatsApp", empty when they didn't say
        public var prefersWords: String {
            if prefers.isEmpty { return "" }
            if prefers == "phone" { return "Prefers a call" }
            if prefers == "email" { return "Prefers email" }
            return "Prefers " + (Channel(rawValue: prefers)?.label ?? prefers)
        }
    }
    public struct Compose: Equatable, Sendable {
        public var subject = ""
        public var body = ""
        public var threadId = ""
        public var inReplyTo = ""
        public var references = ""
    }
    public struct Mailbox: Equatable, Sendable {
        public var address = ""
        public var connected = false
        public var reconnect = false
        public var syncedAt: Double = 0
        public var readAt: Double = 0
        public var reading = false
        public var unreadable = 0
        public var error = ""
        public var country = ""
    }
    public struct Page: Equatable, Sendable {
        public var project = ""
        public var name = ""
        public var mailbox: Mailbox?
        public var people: [Person] = []
        /// a project with no mailbox and nobody kept shows nothing
        public var shows: Bool { mailbox != nil || !people.isEmpty }
        public var open: [Person] { people.filter { $0.status != .closed } }
        public var closed: [Person] { people.filter { $0.status == .closed } }
        public var waiting: Int { people.filter(\.needsYou).count }
        /// Claude is reading or writing: worth looking again soon
        public var busy: Bool { mailbox?.reading == true || (mailbox?.connected == true && people.contains { $0.drafting }) }
        /// what is wrong with the mailbox, in a line
        public var trouble: String {
            guard let b = mailbox else { return "" }
            return b.reconnect ? "Its sign-in has ended. Connect it again in Nexus on the laptop." : b.error
        }
        /// what the list says when nobody is waiting
        public var emptyWords: String {
            if let b = mailbox, b.reading || (b.connected && b.readAt == 0) { return "Reading the mailbox. The people who wrote show here." }
            return closed.isEmpty ? "Nobody has written yet. When someone does, they show here with a follow-up drafted." : "Nobody is waiting on you."
        }
    }

    // MARK: reading the answer

    public static func page(_ v: JSONValue) -> Page {
        var p = Page()
        p.project = v["project"]?.string ?? ""
        p.name = v["name"]?.string ?? ""
        if let m = v["mailbox"], let address = m["address"]?.string {
            var b = Mailbox()
            b.address = address
            b.connected = m["connected"]?.bool ?? false
            b.reconnect = m["reconnect"]?.bool ?? false
            b.syncedAt = m["syncedAt"]?.number ?? 0
            b.readAt = m["readAt"]?.number ?? 0
            b.reading = m["reading"]?.bool ?? false
            b.unreadable = Int(m["unreadable"]?.number ?? 0)
            b.error = m["error"]?.string ?? ""
            b.country = m["country"]?.string ?? ""
            p.mailbox = b
        }
        p.people = ordered((v["people"]?.array ?? []).compactMap(person))
        return p
    }

    static func person(_ v: JSONValue) -> Person? {
        guard let id = v["id"]?.string, !id.isEmpty else { return nil }
        let text = { (k: String) in (v[k]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        var p = Person(id: id)
        p.name = text("name")
        p.email = text("email")
        p.phone = text("phone")
        p.prefers = text("prefers")
        p.ask = text("ask")
        p.status = Status(rawValue: text("status")) ?? .new
        p.heard = v["heard"]?.number ?? v["at"]?.number ?? 0
        p.wrote = v["at"]?.number ?? 0
        p.followedAt = v["followed"]?["at"]?.number ?? 0
        p.followedBy = Channel(rawValue: v["followed"]?["channel"]?.string ?? "")
        p.contacts = (v["contacts"]?.array ?? []).compactMap { c in
            guard let value = c["value"]?.string, !value.isEmpty else { return nil }
            return Contact(what: c["what"]?.string ?? "", value: value)
        }
        let said: [Line] = (v["messages"]?.array ?? []).compactMap { line($0, mark: false) }
        let marks: [Line] = (v["marks"]?.array ?? []).compactMap { line($0, mark: true) }
        let calls: [Line] = (v["calls"]?.array ?? []).compactMap(callLine)
        p.lines = (said + marks + calls).sorted { $0.at < $1.at }
        for c in Channel.allCases {
            guard let d = v["drafts"]?[c.rawValue], let body = d["body"]?.string else { continue }
            p.drafts[c] = Draft(subject: d["subject"]?.string ?? "", body: body)
        }
        if let c = v["compose"], let body = c["body"]?.string {
            p.compose = Compose(subject: c["subject"]?.string ?? "", body: body, threadId: c["threadId"]?.string ?? "",
                                inReplyTo: c["inReplyTo"]?.string ?? "", references: c["references"]?.string ?? "")
        }
        p.wa = v["wa"]?.string
        p.drafting = v["drafting"]?.bool ?? false
        return p
    }

    private static func line(_ m: JSONValue, mark: Bool) -> Line? {
        guard let id = m["id"]?.string else { return nil }
        let words = m["words"]?.string ?? ""
        return Line(id: id, at: m["at"]?.number ?? 0, mine: m["dir"]?.string == "out", channel: Channel(rawValue: m["channel"]?.string ?? "") ?? .email,
                    words: words.isEmpty ? (m["subject"]?.string ?? "") : words, mark: mark)
    }

    private static func callLine(_ c: JSONValue) -> Line? {
        guard let id = c["id"]?.string else { return nil }
        let at: Double = c["at"]?.number ?? 0
        let ended: Double = c["ended"]?.number ?? 0
        let minutes: Int = ended > at ? max(1, Int(((ended - at) / 60_000).rounded())) : 0
        let call = Call(minutes: minutes, missed: c["missed"]?.bool ?? false, recorded: !(c["recording"]?.string ?? "").isEmpty)
        return Line(id: id, at: at, mine: true, channel: .sms, words: c["note"]?.string ?? "", mark: false, call: call)
    }

    /// Those who need him first, then those he followed up with, then the closed ones; the latest to write first in each.
    public static func ordered(_ people: [Person]) -> [Person] {
        func rank(_ s: Status) -> Int {
            switch s {
            case .new, .replied: return 0
            case .followed: return 1
            case .closed: return 2
            }
        }
        return people.sorted { a, b in
            let x = rank(a.status), y = rank(b.status)
            return x != y ? x < y : a.heard > b.heard
        }
    }

    // MARK: words

    /// "4:05pm", "yesterday", "Monday", "3 Dec", inside a sentence
    public static func day(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        MailBox.when(ms, now: now, calendar: calendar).replacingOccurrences(of: "Yesterday", with: "yesterday")
    }

    /// whole days since, by the calendar
    static func daysSince(_ ms: Double, now: Date, calendar: Calendar) -> Int {
        let then = calendar.startOfDay(for: Date(timeIntervalSince1970: ms / 1000))
        return max(0, calendar.dateComponents([.day], from: then, to: calendar.startOfDay(for: now)).day ?? 0)
    }
    private static func ago(_ days: Int) -> String { days == 0 ? "today" : (days == 1 ? "yesterday" : "\(days) days ago") }
    private static func count(_ days: Int) -> String { "\(days) \(days == 1 ? "day" : "days")" }

    /// Where it stands and when they were last in touch, over the log (the laptop's `lastContact`).
    public static func lastWords(_ p: Person, now: Date, calendar: Calendar = .current) -> String {
        let heard: String = ago(daysSince(p.heard, now: now, calendar: calendar))
        if p.followedAt <= 0 { return "They wrote \(heard). You haven't answered yet." }
        if p.heard > p.followedAt { return "They replied \(heard). You haven't answered yet." }
        let days: Int = daysSince(p.followedAt, now: now, calendar: calendar)
        let since: String = days == 0 ? "No reply yet." : "No reply for \(count(days))."
        if let c = p.lastCall {
            if c.missed { return "You called \(ago(days)), no answer. " + since }
            return "You last spoke \(ago(days)), on a call" + (c.minutes > 0 ? ", \(c.minutes) min." : ".")
        }
        return "You followed up \((p.followedBy ?? .email).by) \(ago(days)). " + since
    }

    /// "Call, 12 min, yesterday" (a call's line)
    public static func callWords(_ l: Line, now: Date, calendar: Calendar = .current) -> String {
        guard let c = l.call else { return "" }
        let when: String = day(l.at, now: now, calendar: calendar)
        if c.missed { return "You called, no answer, " + when }
        return "Call, " + (c.minutes > 0 ? "\(c.minutes) min, " : "") + when + (c.recorded ? ", recorded" : "")
    }

    /// The row's chip: New, Replied, Closed, and after a follow-up how long they haven't replied ("No reply, 4 days").
    public static func statusWords(_ p: Person, now: Date, calendar: Calendar = .current) -> String {
        switch p.status {
        case .new: return "New"
        case .replied: return "Replied"
        case .closed: return "Closed"
        case .followed:
            let days: Int = daysSince(p.followedAt, now: now, calendar: calendar)
            if let c = p.lastCall, !c.missed { return "Called " + ago(days) }
            return days == 0 ? "Followed up today" : "No reply, " + count(days)
        }
    }

    /// "You followed up by SMS, yesterday" (a mark's line)
    public static func markWords(_ l: Line, now: Date, calendar: Calendar = .current) -> String {
        (l.mine ? "You followed up " : "They replied ") + l.channel.by + ", " + day(l.at, now: now, calendar: calendar)
    }

    /// "Read 5 min ago", for the list's head
    public static func readWords(_ b: Mailbox, now: Date, calendar: Calendar = .current) -> String {
        if b.reading { return "Reading…" }
        if b.syncedAt <= 0 { return "Not read yet" }
        let mins = Int((now.timeIntervalSince1970 - b.syncedAt / 1000) / 60)
        if mins < 1 { return "Read just now" }
        if mins < 60 { return "Read \(mins) min ago" }
        let d = day(b.syncedAt, now: now, calendar: calendar)
        return d.first?.isNumber == true && d.hasSuffix("m") ? "Read at " + d : "Read " + d
    }

    public static func waitingWords(_ n: Int) -> String { n == 0 ? "" : "\(n) \(n == 1 ? "needs" : "need") you" }

    // MARK: links (they open an app with the words in it; he presses Send there)

    /// A number as WhatsApp takes it: with its country code (`+…`, `00…`, or `country` put before it), digits only. The laptop's
    /// `wa_number`.
    public static func waNumber(_ phone: String, country: String) -> String? {
        let t = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = digits(t)
        let code = digits(country)
        let full: String
        if t.hasPrefix("+") {
            full = d
        } else if d.hasPrefix("00") && !d.hasPrefix("000") {
            full = String(d.dropFirst(2))
        } else if code.isEmpty {
            return nil
        } else if d.count > 10 && d.hasPrefix(code) {
            full = d
        } else {
            full = code + String(d.drop { $0 == "0" })
        }
        return (8...15).contains(full.count) ? full : nil
    }

    static func digits(_ t: String) -> String { t.filter { ("0"..."9").contains($0) } }

    /// 1 to 4 digits, a + allowed: "91"; nil when it isn't a country code
    public static func countryCode(_ typed: String) -> String? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = t.hasPrefix("+") ? String(t.dropFirst()) : t
        return !d.isEmpty && d.count <= 4 && d == digits(d) ? d : nil
    }

    /// Messages with their number and the words in it.
    public static func smsLink(_ p: Person, text: String) -> URL? {
        let plus = p.phone.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("+")
        let number = p.wa.map { "+" + $0 } ?? ((plus ? "+" : "") + digits(p.phone))
        guard digits(number).count >= 3 else { return nil }
        return URL(string: "sms:\(number)&body=\(encoded(text))")
    }

    /// Their WhatsApp chat with the words in its box. `number`: `waNumber`'s.
    public static func waLink(_ number: String, text: String) -> URL? {
        guard !number.isEmpty, number == digits(number) else { return nil }
        return URL(string: "https://wa.me/\(number)?text=\(encoded(text))")
    }

    private static let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    static func encoded(_ t: String) -> String { t.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }

    // MARK: email

    /// Who their email goes to, as a To line: the name without anything that could put someone else there (it was typed on a website).
    public static func toLine(_ p: Person) -> String {
        let name = String(p.name.filter { !"<>,;\"".contains($0) && !$0.isNewline }).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? p.email : "\(name) <\(p.email)>"
    }

    /// A gap the draft leaves for what only he knows ("[price]"), as it stands there; nil when there is none.
    public static func gap(_ body: String) -> String? {
        guard let r = body.range(of: "\\[[^\\]\n]{2,60}\\](?!\\()", options: .regularExpression) else { return nil }
        return String(body[r])
    }

    /// Their email from the project's mailbox, for Send on their page or for the composer: to them and nobody else, whatever the
    /// answer holds (Dec 26, his ask: he is on that person's page, so who it is for is no question).
    public static func mail(_ p: Person, on page: Page) -> MailBox.Draft? {
        guard let c = p.compose, !p.email.isEmpty, let b = page.mailbox, b.connected else { return nil }
        var d = MailBox.Draft(kind: .new)
        d.subject = c.subject
        d.body = c.body
        // (a G14 from before Dec 26 still puts who it is for on the first line)
        if stillAddressed(d.body) {
            let rest = d.body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first.map(String.init) ?? ""
            d.body = String(rest.drop(while: { $0.isNewline }))
        }
        d.to = toLine(p)
        d.threadId = c.threadId
        d.inReplyTo = c.inReplyTo
        d.references = c.references
        d.box = page.project
        d.from = b.address
        return d
    }

    /// The words still start with the line that says who it is for, which is his to take off before Send.
    public static func stillAddressed(_ body: String) -> Bool {
        let first = body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first.hasPrefix("To: ") && first.contains("delete this line")
    }
}
