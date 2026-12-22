import Foundation

/// The people who write to a side project's own mailbox (Dec 22 2026, the laptop's desktop/backend/src/enquiries.rs and
/// screens/Queries.tsx), as the project's page shows them: what they asked, how to reach them, a follow-up drafted for each way they
/// left, and where it stands. The answers come from the G14 through the hub's mail door (`queries`, `queryDo`, `queryUndo`); nothing
/// here can send: an email opens in the composer with nobody in To, and SMS and WhatsApp are links with the words in them.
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
        public var followedBy: Channel?
        /// when they last wrote (ms)
        public var heard: Double = 0
        /// mails and marks, oldest first
        public var lines: [Line] = []
        public var drafts: [Channel: Draft] = [:]
        /// what the composer opens with (`mail`); nil when they left no address or there is no draft
        public var compose: Compose?
        /// their number as WhatsApp takes it, when the country is known
        public var wa: String?
        /// Claude is writing the drafts
        public var drafting = false
        public init(id: String) { self.id = id }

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
        p.followedAt = v["followed"]?["at"]?.number ?? 0
        p.followedBy = Channel(rawValue: v["followed"]?["channel"]?.string ?? "")
        p.contacts = (v["contacts"]?.array ?? []).compactMap { c in
            guard let value = c["value"]?.string, !value.isEmpty else { return nil }
            return Contact(what: c["what"]?.string ?? "", value: value)
        }
        let said: [Line] = (v["messages"]?.array ?? []).compactMap { line($0, mark: false) }
        let marks: [Line] = (v["marks"]?.array ?? []).compactMap { line($0, mark: true) }
        p.lines = (said + marks).sorted { $0.at < $1.at }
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

    /// The row's chip: New, Replied, Followed up yesterday, Closed.
    public static func statusWords(_ p: Person, now: Date, calendar: Calendar = .current) -> String {
        switch p.status {
        case .new: return "New"
        case .replied: return "Replied"
        case .closed: return "Closed"
        case .followed: return ("Followed up " + day(p.followedAt, now: now, calendar: calendar)).trimmingCharacters(in: .whitespaces)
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

    /// The composer's start for their email, from the project's mailbox. To and Cc are always empty, whatever the answer holds (his
    /// rule: he puts in who it goes to himself); the words' first line says who it is for.
    public static func mail(_ p: Person, on page: Page) -> MailBox.Draft? {
        guard let c = p.compose, let b = page.mailbox, b.connected else { return nil }
        var d = MailBox.Draft(kind: .new)
        d.subject = c.subject
        d.body = c.body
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
