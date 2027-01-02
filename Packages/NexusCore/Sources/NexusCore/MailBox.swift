import Foundation
import Yams

/// Mail on the iPad and iPhone (nexus docs/areas.md "Mail"): the laptop's Gmail, through the hub (`POST /v2/mail` {cmd, args}), which
/// hands each question to the G14's Nexus; it answers with the laptop's own commands (`mailList`, `mailThread`, `mailSend`, …), so the
/// shapes here are the laptop's. Claude Duet is the brain: what it labels (default "Needs reply") is its own list, and its drafts wait
/// in the conversation to finish and send. Nothing is ever sent but by the Send button. This is the reading of the answers and the
/// words; the screens are the app's (Sources/Mail).
public enum MailBox {
    public struct Status: Equatable {
        public var connected = false
        public var email = ""
        public var flagLabel = "Needs reply"
        public var unread = 0
        public var flagged = 0
        public var error = ""
        public var reconnect = false
        public var labels: [(id: String, name: String)] = []
        /// Claude Duet's other lists (Waiting on them, Deadline, …), "Duet/" already off their names, with how many each holds
        public var duetLabels: [(id: String, name: String, count: Int)] = []
        /// conversations snoozed and messages waiting to send on the G14 (Snooze, Send later, Undo send)
        public var snoozed = 0
        public var outbox = 0
        public init() {}
        public static func == (a: Status, b: Status) -> Bool {
            a.connected == b.connected && a.email == b.email && a.flagLabel == b.flagLabel && a.unread == b.unread && a.flagged == b.flagged
                && a.error == b.error && a.reconnect == b.reconnect && a.labels.map(\.id) == b.labels.map(\.id)
                && a.snoozed == b.snoozed && a.outbox == b.outbox
                && a.duetLabels.map { "\($0.id)=\($0.name)=\($0.count)" } == b.duetLabels.map { "\($0.id)=\($0.name)=\($0.count)" }
        }
        /// the label id of Duet's label, when Gmail has it (as "Needs reply" or "Duet/Needs reply")
        public var flagId: String? {
            let f = flagLabel.lowercased()
            return labels.first { $0.name.lowercased() == f || $0.name.lowercased() == "duet/" + f }?.id
        }
    }

    /// One of the lists along the top of Mail: the Inbox, Duet's lists, Starred, Drafts, Sent, then your own labels.
    public struct ViewItem: Identifiable, Equatable {
        public let id: String
        public let label: String
        public let icon: String
        public let count: Int
        /// Claude Duet's (drawn in Claude's colour)
        public let duet: Bool
        public init(id: String, label: String, icon: String, count: Int, duet: Bool) {
            self.id = id; self.label = label; self.icon = icon; self.count = count; self.duet = duet
        }
    }

    /// "Duet/Waiting on them" -> "Waiting on them" (a name without the prefix stays itself)
    public static func duetName(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespaces)
        guard let slash = t.firstIndex(of: "/"), t[..<slash].trimmingCharacters(in: .whitespaces).lowercased() == "duet" else { return t }
        let rest = t[t.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? t : rest
    }

    static let duetIcons: [String: String] = ["waiting on them": "clock", "deadline": "calendar", "school": "graduationcap",
                                              "applications": "doc.on.doc", "read later": "bookmark"]

    /// The laptop's `views` in Mail.tsx: Duet's other lists sit under its Needs reply; a label that is Duet's (or the bare "Duet"
    /// parent) isn't listed again with your own.
    public static func views(_ s: Status) -> [ViewItem] {
        let flag = s.flagId
        var v = [ViewItem(id: "inbox", label: "Inbox", icon: "tray", count: s.unread, duet: false),
                 ViewItem(id: "flagged", label: s.flagLabel, icon: "sparkles", count: s.flagged, duet: true)]
        for d in s.duetLabels {
            let n = duetName(d.name)
            v.append(ViewItem(id: "label:" + d.id, label: n, icon: duetIcons[n.lowercased()] ?? "tag", count: d.count, duet: true))
        }
        v.append(ViewItem(id: "starred", label: "Starred", icon: "star", count: 0, duet: false))
        v.append(ViewItem(id: "snoozed", label: "Snoozed", icon: "clock", count: s.snoozed, duet: false))
        if s.outbox > 0 { v.append(ViewItem(id: "outbox", label: "Scheduled", icon: "calendar.badge.clock", count: s.outbox, duet: false)) }
        v.append(ViewItem(id: "drafts", label: "Drafts", icon: "pencil", count: 0, duet: false))
        v.append(ViewItem(id: "sent", label: "Sent", icon: "paperplane", count: 0, duet: false))
        v.append(ViewItem(id: "all", label: "All mail", icon: "archivebox", count: 0, duet: false))
        v.append(ViewItem(id: "people", label: "People", icon: "person.2", count: 0, duet: false))
        let duetIds = Set(s.duetLabels.map(\.id))
        for l in s.labels {
            let n = l.name.lowercased()
            if l.id == flag || duetIds.contains(l.id) || n == "duet" || n == s.flagLabel.lowercased() { continue }
            v.append(ViewItem(id: "label:" + l.id, label: l.name, icon: "tag", count: 0, duet: false))
        }
        return v
    }

    /// One thing Claude suggests from a mail: a task, a key date, an event (a time on a day) or keeping the mail in a class.
    public struct Suggestion: Identifiable, Equatable {
        public var id: String
        public var what: String
        public var title: String
        public var due: String?
        public var time: String?
        public var why: String
        public var subject: String?
        public init(id: String, what: String, title: String, due: String?, time: String?, why: String, subject: String?) {
            self.id = id; self.what = what; self.title = title; self.due = due; self.time = time; self.why = why; self.subject = subject
        }
        public var icon: String {
            switch what {
            case "date": return "star"
            case "event": return "clock"
            case "save": return "folder"
            default: return "checkmark.circle"
            }
        }
    }

    /// What Claude read in one conversation (the laptop's `mailSuggested`): its one line, the class the sender is in, and its suggestions.
    public struct Read: Equatable {
        public var key: String
        public var summary: String
        public var subjectName: String
        public var error: String
        public var reading: Bool
        public var suggestions: [Suggestion]
        public init(key: String, summary: String = "", subjectName: String = "", error: String = "", reading: Bool = false, suggestions: [Suggestion] = []) {
            self.key = key; self.summary = summary; self.subjectName = subjectName; self.error = error; self.reading = reading; self.suggestions = suggestions
        }
        /// nothing to show for it
        public var isEmpty: Bool { summary.isEmpty && !reading && error.isEmpty && suggestions.isEmpty }
    }

    /// `mailSuggested`'s `{items: {<threadId>: {…}}}`
    public static func reads(_ v: JSONValue) -> [String: Read] {
        var out: [String: Read] = [:]
        for (id, r) in v["items"]?.object ?? [] {
            let sugs: [Suggestion] = (r["suggestions"]?.array ?? []).compactMap { x in
                guard let sid = x["id"]?.string, let title = x["title"]?.string else { return nil }
                return Suggestion(id: sid, what: x["what"]?.string ?? "task", title: title, due: x["due"]?.string, time: x["time"]?.string,
                                  why: x["why"]?.string ?? "", subject: x["subject"]?.string)
            }
            let key = r["key"]?.string ?? id
            out[id] = Read(key: key.isEmpty ? id : key, summary: r["summary"]?.string ?? "", subjectName: r["subjectName"]?.string ?? "",
                           error: r["error"]?.string ?? "", reading: r["reading"]?.bool ?? false, suggestions: sugs)
        }
        return out
    }

    /// A suggestion's day and time: "Fri 4 Dec 17:00" (empty without a day).
    public static func suggestionWhen(_ s: Suggestion) -> String {
        guard let due = s.due, let d = Days.date(due) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEE d MMM"
        let t = (s.time ?? "").trimmingCharacters(in: .whitespaces)
        return f.string(from: d) + (t.isEmpty ? "" : " " + t)
    }

    /// The Add button's words for what is ticked.
    public static func addWords(picked: Int, of all: Int) -> String {
        if picked == all { return all == 1 ? "Add it" : "Add all \(all)" }
        return "Add \(picked)"
    }

    /// One line of Home's Needs reply: mail Claude Duet labelled, or a followed WhatsApp chat waiting on you.
    public struct ReplyItem: Identifiable, Equatable {
        public var kind: String
        public var key: String
        public var from: String
        public var line: String
        public var at: Double
        /// the conversation to open (mail), or nil (WhatsApp is the laptop's)
        public var thread: String?
        public var id: String { kind + "-" + key }
        public var isMail: Bool { kind == "mail" }
        public init(kind: String, key: String, from: String, line: String, at: Double, thread: String?) {
            self.kind = kind; self.key = key; self.from = from; self.line = line; self.at = at; self.thread = thread
        }
    }

    /// `needsReply`'s `{items: [{kind, id, from, line, at, open: {place, at?}}]}`, newest first
    public static func needsReply(_ v: JSONValue) -> [ReplyItem] {
        let items: [ReplyItem] = (v["items"]?.array ?? []).compactMap { r in
            guard let id = r["id"]?.string else { return nil }
            let kind = r["kind"]?.string ?? "mail"
            let open = r["open"]
            let thread: String? = kind == "mail" && open?["place"]?.string != "whatsapp" ? (open?["at"]?.string ?? id) : nil
            return ReplyItem(kind: kind, key: id, from: r["from"]?.string ?? "", line: r["line"]?.string ?? "", at: r["at"]?.number ?? 0, thread: thread)
        }
        return items.sorted { $0.at > $1.at }
    }

    /// One conversation in a list.
    public struct Row: Identifiable, Equatable {
        public var id: String
        public var subject: String
        public var from: String
        public var snippet: String
        public var at: Double
        public var unread: Bool
        public var starred: Bool
        public var labels: [String]
        public var count: Int
        /// the Gmail draft's id, for a row in Drafts
        public var draft: String?
        /// who wrote it, as an address
        public var addr: String
        /// in Snoozed: when it comes back; in Scheduled: when it sends (ms)
        public var until: Double? = nil
        /// in Scheduled: Send later (not Undo send's few seconds)
        public var later = false
        /// in Snoozed: Remind me if no reply (it comes back only if nobody answered)
        public var nudge = false
        /// the Inbox tab the laptop's sorter put it in (mailsort.rs: people, school, tutors, github, subscriptions, receipts, newsletters, updates)
        public var bucket = ""
        /// a person, the school or a tutor wrote it, or it is starred: the Important tab
        public var important = false
        public init(id: String, subject: String, from: String, snippet: String, at: Double, unread: Bool, starred: Bool, labels: [String], count: Int, draft: String?, addr: String = "") {
            self.id = id; self.subject = subject; self.from = from; self.snippet = snippet; self.at = at
            self.unread = unread; self.starred = starred; self.labels = labels; self.count = count; self.draft = draft; self.addr = addr
        }
    }

    public struct Attachment: Identifiable, Equatable {
        public var id: String
        public var name: String
        public var size: Int
        public var mime: String
        public init(id: String, name: String, size: Int, mime: String) { self.id = id; self.name = name; self.size = size; self.mime = mime }
    }

    public struct Message: Identifiable, Equatable {
        public var id: String
        public var from: String
        public var fromAddr: String
        public var mine: Bool
        public var to: String
        public var cc: String
        public var replyTo: String
        public var subject: String
        public var messageId: String
        public var references: String
        public var at: Double
        public var text: String
        public var draft: Bool
        public var attachments: [Attachment]
        /// the invitation in it, for its card
        public var invite: MailInvite.Ask?
        public init(id: String, from: String, fromAddr: String, mine: Bool, to: String, cc: String, replyTo: String, subject: String, messageId: String,
                    references: String, at: Double, text: String, draft: Bool, attachments: [Attachment], invite: MailInvite.Ask? = nil) {
            self.id = id; self.from = from; self.fromAddr = fromAddr; self.mine = mine; self.to = to; self.cc = cc; self.replyTo = replyTo
            self.subject = subject; self.messageId = messageId; self.references = references; self.at = at; self.text = text; self.draft = draft
            self.attachments = attachments; self.invite = invite
        }
    }

    public struct Conversation: Equatable {
        public var id: String
        public var subject: String
        public var labels: [String]
        public var starred: Bool
        public var messages: [Message]
        public var link: String
        public init(id: String, subject: String, labels: [String], starred: Bool, messages: [Message], link: String) {
            self.id = id; self.subject = subject; self.labels = labels; self.starred = starred; self.messages = messages; self.link = link
        }
    }

    /// What the composer holds; its fields are `mailSend`'s and `mailSaveDraft`'s arguments.
    public struct Draft: Equatable {
        public enum Kind: String { case new, reply, replyAll, forward, draft }
        public var kind: Kind
        public var to = ""
        public var cc = ""
        /// from an email link that names one (EmailLink)
        public var bcc = ""
        public var subject = ""
        public var body = ""
        public var threadId = ""
        public var inReplyTo = ""
        public var references = ""
        public var draftId = ""
        /// Remind me if no reply: when (ms), kept with the conversation once it is sent
        public var remind: Double? = nil
        /// files going with it (round 7 on the laptop)
        public var files: [File] = []
        /// the project whose own mailbox it goes from (Queries; empty: his Gmail), and that mailbox's address, for showing
        public var box = ""
        public var from = ""
        public init(kind: Kind) { self.kind = kind }
        public var args: JSONValue {
            var o: [(String, JSONValue)] = [("to", .string(to)), ("cc", .string(cc)), ("subject", .string(subject)), ("body", .string(body))]
            if !bcc.isEmpty { o.append(("bcc", .string(bcc))) }
            if !threadId.isEmpty { o.append(("threadId", .string(threadId))) }
            if !inReplyTo.isEmpty { o.append(("inReplyTo", .string(inReplyTo))) }
            if !references.isEmpty { o.append(("references", .string(references))) }
            if !draftId.isEmpty { o.append(("draftId", .string(draftId))) }
            if let r = remind { o.append(("remind", .number(r))) }
            if !box.isEmpty { o.append(("box", .string(box))) }
            if !files.isEmpty {
                o.append(("files", .array(files.map { .object([("name", .string($0.name)), ("type", .string($0.type)), ("data", .string($0.data))]) })))
            }
            return .object(o)
        }
    }

    /// a file on a message: its name, type and bytes as base64
    public struct File: Equatable, Identifiable {
        public var id: String { name + String(size) }
        public var name: String
        public var type: String
        public var size: Int
        public var data: String
        public init(name: String, type: String, data: Data) {
            self.name = name; self.type = type; self.size = data.count; self.data = data.base64EncodedString()
        }
    }
    /// what Gmail takes on one message
    public static let filesMax = 25 * 1_048_576

    /// someone from your mail, for the To line (`mailContacts`)
    public struct Person: Equatable, Identifiable {
        public var id: String { addr }
        public var name: String
        public var addr: String
        /// their role on their page in Nexus ("counsellor"), and that page's name ("" for neither)
        public var role = ""
        public var page = ""
        /// the last mail with them: when (ms) and its subject
        public var at: Double = 0
        public var subject = ""
        /// every address they write from (their card and Mail's People)
        public var addrs: [String] = []
        public init(name: String, addr: String) { self.name = name; self.addr = addr }
    }
    public static func people(_ v: JSONValue) -> [Person] {
        (v["items"]?.array ?? []).compactMap(onePerson)
    }
    /// what is being typed on a To line: after its last comma
    public static func typed(_ line: String) -> String { splitLine(line, typing: true).tail.trimmingCharacters(in: .whitespaces) }
    /// the line with what was being typed replaced by a picked person, ready for the next
    public static func pick(_ line: String, _ p: Person) -> String {
        joinLine(splitLine(line, typing: true).chips + [person(p.name, p.addr)], "")
    }

    /// Templates (the laptop keeps them and hands them to the G14): words sent again and again
    public struct Template: Equatable, Identifiable {
        public var id: String { name }
        public var name: String
        public var subject: String
        public var body: String
        public init(name: String, subject: String = "", body: String) { self.name = name; self.subject = subject; self.body = body }
    }
    public static func templates(_ v: JSONValue) -> [Template] {
        (v["items"]?.array ?? []).compactMap { t in
            guard let n = t["name"]?.string, let b = t["body"]?.string, !n.isEmpty else { return nil }
            return Template(name: n, subject: t["subject"]?.string ?? "", body: b)
        }
    }
    /// the first name of the first person on a To line ("Ana Lopez <ana@…>" → Ana); "" when it has only an address
    public static func firstName(_ to: String) -> String {
        let one = (to.split(separator: ",").first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        guard let lt = one.firstIndex(of: "<") else { return "" }
        let name = one[..<lt].trimmingCharacters(in: CharacterSet(charactersIn: "\" ").union(.whitespaces))
        let words: [String] = name.split(separator: " ").map(String.init)
        guard let head = words.first else { return "" }
        // a teacher's title keeps the name after it ("Ms Rao", not "Ms")
        let titles: Set<String> = ["mr", "mrs", "ms", "miss", "dr", "prof", "mr.", "mrs.", "ms.", "dr.", "prof."]
        let first: String = titles.contains(head.lowercased()) && words.count > 1 ? head + " " + words[1] : head
        return first.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
    }
    /// before Send: a file the words mention but nothing attached, or a new mail with no subject (the question, or nil). As the laptop's sendWorry.
    public static func sendWorry(kind: Draft.Kind, subject: String, body: String, files: Int) -> String? {
        var mine: String = body
        if let r = mine.range(of: "\\n*On [^\\n]+ wrote:\\n>", options: .regularExpression) { mine = String(mine[..<r.lowerBound]) }
        if let r = mine.range(of: "---------- Forwarded message") { mine = String(mine[..<r.lowerBound]) }
        if let r = mine.range(of: "\n-- \n") { mine = String(mine[..<r.lowerBound]) }
        let pattern: String = "\\b(attach(ed|ing|ment|ments)?|enclosed|pfa)\\b|\\bhere('s| is| are) the (file|pdf|doc)"
        let mentions: Bool = mine.lowercased().range(of: pattern, options: .regularExpression) != nil
        if files == 0 && mentions { return "You mention a file, but nothing is attached" }
        if kind == .new && subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "This mail has no subject" }
        return nil
    }
    /// a template put in a body: its words at the top ({name}: the first name in To, else "there"), above a reply's quote
    public static func useTemplate(_ t: Template, body: String, to: String) -> String {
        let first: String = firstName(to)
        let name: String = first.isEmpty ? "there" : first
        // a template written in the rich text box is markdown, which escapes a closing brace ({name\}): either way is the first name
        let words: String = t.body.replacingOccurrences(of: #"\{name\\?\}"#, with: NSRegularExpression.escapedTemplate(for: name),
                                                        options: [.regularExpression, .caseInsensitive])
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return words }
        if body.hasPrefix("\n") { return words + body }
        return words + "\n\n" + body
    }

    // MARK: reading the answers

    public static func status(_ v: JSONValue) -> Status {
        var s = Status()
        s.connected = v["connected"]?.bool ?? false
        s.email = v["email"]?.string ?? ""
        s.flagLabel = v["flagLabel"]?.string ?? "Needs reply"
        s.unread = Int(v["unread"]?.number ?? 0)
        s.flagged = Int(v["flagged"]?.number ?? 0)
        s.error = v["error"]?.string ?? ""
        s.reconnect = v["reconnect"]?.bool ?? false
        s.snoozed = Int(v["snoozed"]?.number ?? 0)
        s.outbox = Int(v["outbox"]?.number ?? 0)
        s.labels = (v["labels"]?.array ?? []).compactMap { l in
            guard let id = l["id"]?.string, let name = l["name"]?.string else { return nil }
            return (id: id, name: name)
        }
        s.duetLabels = (v["duetLabels"]?.array ?? []).compactMap { l in
            guard let id = l["id"]?.string, let name = l["name"]?.string else { return nil }
            return (id: id, name: duetName(name), count: Int(l["count"]?.number ?? 0))
        }
        return s
    }

    /// The Inbox's tabs, as the laptop's (Mail.tsx TABS): Important first (Dec 21 2026), then All and the sorter's buckets.
    public struct Tab: Identifiable, Equatable {
        public let id: String
        public let label: String
        public let icon: String
    }
    public static let tabs: [Tab] = [
        Tab(id: "important", label: "Important", icon: "pin"),
        Tab(id: "all", label: "All", icon: "tray"),
        Tab(id: "people", label: "People", icon: "person.2"),
        Tab(id: "school", label: "School", icon: "graduationcap"),
        Tab(id: "tutors", label: "Tutors", icon: "lightbulb"),
        Tab(id: "github", label: "GitHub", icon: "chevron.left.forwardslash.chevron.right"),
        Tab(id: "subscriptions", label: "Subscriptions", icon: "arrow.triangle.2.circlepath"),
        Tab(id: "receipts", label: "Receipts", icon: "creditcard"),
        Tab(id: "newsletters", label: "Newsletters", icon: "newspaper"),
        Tab(id: "updates", label: "Updates", icon: "bell"),
    ]
    /// a row is in a tab: All holds every row, Important the ones the laptop marked, the rest by bucket (none: People)
    public static func inTab(_ r: Row, _ tab: String) -> Bool {
        switch tab {
        case "all": return true
        case "important": return r.important
        default: return (r.bucket.isEmpty ? "people" : r.bucket) == tab
        }
    }
    /// the tabs show only when the G14's Nexus sorts (an older one sends no buckets)
    public static func sorted(_ rows: [Row]) -> Bool { rows.contains { !$0.bucket.isEmpty } }
    /// a list's next page, if Gmail has one
    /// Gmail gives so much a minute (the laptop's mailspend.rs), so an answer can come in part. `rest`: this page has more to come in that
    /// many ms; `slow`: Gmail asked for a wait that long, and what was kept came instead.
    public struct Wait: Equatable {
        public var ms: Double
        public var slow: Bool
        /// the page to ask again ("" the first)
        public var page: String
        public init(ms: Double, slow: Bool, page: String) { self.ms = ms; self.slow = slow; self.page = page }
    }
    public static func wait(_ v: JSONValue) -> Wait? {
        if let ms = v["slow"]?.number, ms > 0 { return Wait(ms: ms, slow: true, page: next(v) ?? "") }
        if let r = v["rest"], let ms = r["in"]?.number { return Wait(ms: ms, slow: false, page: r["page"]?.string ?? "") }
        return nil
    }
    public static let slowWords = "Gmail needs a minute. New mail comes by itself."
    /// Google's own words for the same, from a G14 that doesn't say `slow` yet
    public static func isSlow(_ words: String) -> Bool {
        let w = words.lowercased()
        return w.contains("quota exceeded") || w.contains("rate limit exceeded") || w.contains("user-rate limit")
    }

    public static func next(_ v: JSONValue) -> String? { v["next"]?.string.flatMap { $0.isEmpty ? nil : $0 } }

    public static func rows(_ v: JSONValue) -> [Row] {
        (v["items"]?.array ?? []).compactMap { r in
            guard let id = r["id"]?.string else { return nil }
            var row = Row(id: id, subject: r["subject"]?.string ?? "", from: r["from"]?.string ?? "", snippet: r["snippet"]?.string ?? "",
                          at: r["at"]?.number ?? 0, unread: r["unread"]?.bool ?? false, starred: r["starred"]?.bool ?? false,
                          labels: (r["labels"]?.array ?? []).compactMap(\.string), count: Int(r["count"]?.number ?? 1), draft: r["draft"]?.string,
                          addr: r["addr"]?.string ?? "")
            row.until = r["until"]?.number
            row.nudge = r["nudge"]?.bool ?? false
            row.bucket = r["bucket"]?.string ?? ""
            row.important = r["important"]?.bool ?? false
            return row
        }
    }

    /// Scheduled (`mailOutbox`): each waiting message as a row, "To …", its time as `until`, a failure in place of its words
    public static func outboxRows(_ v: JSONValue) -> [Row] {
        var out: [Row] = []
        for o in v["items"]?.array ?? [] {
            guard let id = o["id"]?.string else { continue }
            let error = o["error"]?.string ?? ""
            let words = error.isEmpty ? (o["snippet"]?.string ?? "") : "Not sent yet: " + error
            let subject = o["subject"]?.string ?? ""
            var row = Row(id: id, subject: subject.isEmpty ? "(no subject)" : subject, from: "To " + (o["to"]?.string ?? ""), snippet: words,
                          at: o["at"]?.number ?? 0, unread: false, starred: false, labels: [], count: 1, draft: nil)
            row.until = o["at"]?.number
            row.later = o["later"]?.bool ?? false
            out.append(row)
        }
        return out
    }

    /// what Undo send or Edit took back (`mailUnsend`'s args), for the composer again
    public static func unsent(_ v: JSONValue) -> Draft {
        let a = v["args"] ?? .null
        var d = draft(a)
        let mode = a["mode"]?.string ?? ""
        d.kind = d.draftId.isEmpty ? (Draft.Kind(rawValue: mode) ?? (d.threadId.isEmpty ? .new : .reply)) : .draft
        if d.kind == .draft && d.draftId.isEmpty { d.kind = .new }
        return d
    }

    public static func conversation(_ v: JSONValue) -> Conversation? {
        guard let id = v["id"]?.string else { return nil }
        let msgs: [Message] = (v["messages"]?.array ?? []).compactMap { m in
            guard let mid = m["id"]?.string else { return nil }
            let text = m["text"]?.string ?? m["html"]?.string.map(plainText) ?? ""
            let atts: [Attachment] = (m["attachments"]?.array ?? []).compactMap { a in
                guard let aid = a["id"]?.string else { return nil }
                return Attachment(id: aid, name: a["name"]?.string ?? "attachment", size: Int(a["size"]?.number ?? 0), mime: a["mime"]?.string ?? "")
            }
            return Message(id: mid, from: m["from"]?.string ?? "", fromAddr: m["fromAddr"]?.string ?? "", mine: m["mine"]?.bool ?? false,
                           to: m["to"]?.string ?? "", cc: m["cc"]?.string ?? "", replyTo: m["replyTo"]?.string ?? "", subject: m["subject"]?.string ?? "",
                           messageId: m["messageId"]?.string ?? "", references: m["references"]?.string ?? "", at: m["at"]?.number ?? 0,
                           text: text, draft: m["draft"]?.bool ?? false, attachments: atts, invite: MailInvite.Ask(m["invite"]))
        }
        return Conversation(id: id, subject: v["subject"]?.string ?? "", labels: (v["labels"]?.array ?? []).compactMap(\.string),
                            starred: v["starred"]?.bool ?? false, messages: msgs, link: v["link"]?.string ?? "")
    }

    public static func draft(_ v: JSONValue) -> Draft {
        var d = Draft(kind: .draft)
        d.to = v["to"]?.string ?? ""
        d.cc = v["cc"]?.string ?? ""
        d.bcc = v["bcc"]?.string ?? ""
        d.subject = v["subject"]?.string ?? ""
        d.body = v["body"]?.string ?? ""
        d.threadId = v["threadId"]?.string ?? ""
        d.inReplyTo = v["inReplyTo"]?.string ?? ""
        d.references = v["references"]?.string ?? ""
        d.draftId = v["draftId"]?.string ?? ""
        // Undo or Edit on a message with files or a reminder: they come back with it
        d.remind = v["remind"]?.number
        d.files = (v["files"]?.array ?? []).compactMap { f in
            guard let name = f["name"]?.string, let data = Data(base64Encoded: f["data"]?.string ?? "") else { return nil }
            return File(name: name, type: f["type"]?.string ?? "application/octet-stream", data: data)
        }
        return d
    }

    // MARK: addresses

    /// The addresses of a To or Cc line (a comma inside quotes or angle brackets is a name's).
    public static func addresses(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quoted = false
        var angled = false
        for ch in s {
            if ch == "\"" { quoted.toggle() } else if ch == "<" { angled = true } else if ch == ">" { angled = false }
            if (ch == "," || ch == ";") && !quoted && !angled {
                let t = cur.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { out.append(t) }
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        let t = cur.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { out.append(t) }
        return out
    }

    /// "Ana <ana@x.com>" -> "ana@x.com"
    public static func address(_ s: String) -> String {
        var a = s
        if let l = s.firstIndex(of: "<"), let r = s[l...].firstIndex(of: ">") { a = String(s[s.index(after: l)..<r]) }
        return a.trimmingCharacters(in: CharacterSet(charactersIn: "\" ").union(.whitespaces)).lowercased()
    }

    /// A deadline a message names ("by Friday", "due 12 Dec", "before Monday"), as words the capture box reads after "by", or nil:
    /// the laptop's `deadlineHint` (desktop/src/dates.ts), word for word.
    public static func deadlineHint(_ text: String) -> String? {
        let day = "(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?"
        let mon = "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*"
        let pattern = "\\b(?:by|due(?: on| by)?|before|deadline(?: is)?:?|until|no later than)\\s+((?:next |this )?" + day + "\\b|tomorrow|tonight|today|\\d{1,2}(?:st|nd|rd|th)?(?: of)? " + mon + "\\b|" + mon + " \\d{1,2}(?:st|nd|rd|th)?\\b)"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let flat = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        let ns = flat as NSString
        guard let m = re.firstMatch(in: flat, range: NSRange(location: 0, length: ns.length)), m.range(at: 1).location != NSNotFound else { return nil }
        var w = ns.substring(with: m.range(at: 1)).lowercased()
        if w.hasPrefix("this ") { w.removeFirst(5) }
        w = w.replacingOccurrences(of: "(\\d)(?:st|nd|rd|th)", with: "$1", options: .regularExpression)
        if let r = w.range(of: " of ") { w.replaceSubrange(r, with: " ") }
        return w == "tonight" ? "today" : w
    }

    /// "Ana <ana@x.com>" -> "Ana"; a bare address stays itself
    public static func name(_ s: String) -> String {
        // a bare name ("Sonia (Theo Fenwick's office)") stays as written; only an address is lowercased
        guard let l = s.firstIndex(of: "<") else { return s.contains("@") ? address(s) : s.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces)) }
        let n = s[..<l].trimmingCharacters(in: CharacterSet(charactersIn: "\" ").union(.whitespaces))
        return n.isEmpty ? address(s) : n
    }

    /// A name and address as a To line takes them (a name with a comma or brackets in quotes).
    public static func person(_ name: String, _ addr: String) -> String {
        if name.isEmpty || name == addr { return addr }
        let special = CharacterSet(charactersIn: "()<>@,;:\\\".[]")
        if name.unicodeScalars.contains(where: { special.contains($0) }) {
            let clean = name.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\\", with: "")
            return "\"\(clean)\" <\(addr)>"
        }
        return "\(name) <\(addr)>"
    }

    static func prefixed(_ subject: String, _ p: String) -> String {
        let s = subject.trimmingCharacters(in: .whitespaces)
        return s.lowercased().hasPrefix(p.lowercased() + ":") ? s : "\(p): \(s)"
    }

    /// A reply, a reply to all or a forward of one message, ready for the composer (the laptop's replyTo in Mail.tsx).
    public static func reply(to c: Conversation, message m: Message, kind: Draft.Kind, me: String, when: String) -> Draft {
        var d = Draft(kind: kind)
        let subject = m.subject.isEmpty ? c.subject : m.subject
        if kind == .forward {
            var head = ["---------- Forwarded message ---------", "From: \(m.from) <\(m.fromAddr)>", "Date: \(when)", "Subject: \(subject)", "To: \(m.to)"]
            if !m.cc.isEmpty { head.append("Cc: \(m.cc)") }
            d.subject = prefixed(subject, "Fwd")
            d.body = "\n\n" + head.joined(separator: "\n") + "\n\n" + m.text
            return d
        }
        let meLower = me.lowercased()
        let to = m.mine ? addresses(m.to) : [m.replyTo.isEmpty ? person(m.from, m.fromAddr) : m.replyTo]
        let toSet = Set(to.map(address))
        var cc: [String] = []
        if kind == .replyAll {
            let pool = m.mine ? addresses(m.cc) : addresses(m.to) + addresses(m.cc)
            var seen = Set<String>()
            for x in pool {
                let a = address(x)
                if a == meLower || toSet.contains(a) || seen.contains(a) { continue }
                seen.insert(a)
                cc.append(x)
            }
        }
        d.to = to.joined(separator: ", ")
        d.cc = cc.joined(separator: ", ")
        d.subject = prefixed(subject, "Re")
        if !m.text.isEmpty {
            let quoted = m.text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            d.body = "\n\nOn \(when), \(m.from) wrote:\n" + quoted
        }
        d.threadId = c.id
        d.inReplyTo = m.messageId
        d.references = m.references
        return d
    }

    // MARK: words

    /// A row's time: the clock today, Yesterday, the weekday this week, else the day and month.
    public static func when(_ ms: Double, now: Date, calendar: Calendar = .current) -> String {
        if ms <= 0 { return "" }
        let d = Date(timeIntervalSince1970: ms / 1000)
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_GB")
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 {
            f.dateFormat = "h:mma"
            return f.string(from: d).lowercased()
        }
        if days == 1 { return "Yesterday" }
        if days > 1 && days < 7 { f.dateFormat = "EEEE"; return f.string(from: d) }
        f.dateFormat = "d MMM"
        return f.string(from: d)
    }

    /// The first letter for a person's round mark, and which of the ten colours is theirs (the same person, the same colour).
    public static func initial(_ name: String) -> String {
        let t = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'( "))
        return t.first.map { String($0).uppercased() } ?? "?"
    }
    public static func hue(_ name: String) -> Int {
        let t = name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'( ")).lowercased()
        var h: UInt32 = 0
        for u in t.unicodeScalars { h = h &* 31 &+ u.value }
        return Int(h % 10)
    }

    /// An HTML body as plain words (a mail with no text part).
    public static func plainText(_ html: String) -> String {
        var s = html
        for (pattern, with) in [("(?is)<(script|style|head)[^>]*>.*?</\\1>", ""), ("(?i)<br\\s*/?>", "\n"), ("(?i)</(p|div|h[1-6]|li|tr)>", "\n\n"), ("<[^>]+>", "")] {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        for (e, c) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] { s = s.replacingOccurrences(of: e, with: c) }
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "2048" -> "2 KB"
    public static func size(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1_048_576 { return "\(Int((Double(n) / 1024).rounded())) KB" }
        return String(format: "%.1f MB", Double(n) / 1_048_576)
    }
}

// MARK: - search: tap filters and saved searches

/// Mail's saved searches: `mail/searches.yaml` in the data folder, the same file the laptop writes (nexus mail.rs `SEARCHES`), so a
/// search saved on one device shows on every one. Only a name and Gmail's search words, never any mail.
public enum MailSearches {
    public static let file = "mail/searches.yaml"

    public struct Saved: Equatable, Identifiable, Sendable {
        public var name: String
        public var q: String
        public var id: String { q }
        public init(name: String, q: String) { self.name = name; self.q = q }
    }

    /// a tap filter: Gmail's own search word for it
    public struct Filter: Identifiable, Sendable {
        public let id: String, word: String, label: String, icon: String
    }
    public static let filters: [Filter] = [
        Filter(id: "unread", word: "is:unread", label: "Unread", icon: "envelope.badge"),
        Filter(id: "files", word: "has:attachment", label: "Attachments", icon: "paperclip"),
        Filter(id: "week", word: "newer_than:7d", label: "This week", icon: "clock"),
        Filter(id: "starred", word: "is:starred", label: "Starred", icon: "star"),
    ]

    static func words(_ q: String) -> [String] { q.split(whereSeparator: \.isWhitespace).map(String.init) }
    public static func has(_ q: String, _ w: String) -> Bool { words(q).contains { $0.lowercased() == w } }
    /// a filter word on or off in the search, the rest kept as typed
    public static func toggle(_ q: String, _ w: String) -> String {
        (has(q, w) ? words(q).filter { $0.lowercased() != w } : words(q) + [w]).joined(separator: " ")
    }

    public static func parse(_ text: String?) -> [Saved] {
        guard let text, let any = try? Yams.load(yaml: text), let list = any as? [Any] else { return [] }
        var out: [Saved] = []
        for case let x as [String: Any] in list {
            let q = "\(x["q"] ?? "")".trimmingCharacters(in: .whitespaces)
            if q.isEmpty || out.contains(where: { $0.q == q }) { continue }
            let n = (x["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            out.append(Saved(name: n.isEmpty ? q : n, q: q))
        }
        return out
    }

    static func quote(_ s: String) -> String {
        (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    public static func serialize(_ list: [Saved]) -> String {
        var s = "# Mail › saved searches. Nexus writes this when you save or remove one in Mail (laptop, iPad or iPhone).\n# name: what Mail's list shows; q: Gmail's search words (from:, has:attachment, is:unread, newer_than:7d ...).\n"
        if list.isEmpty { s += "[]\n" }
        for x in list { s += "- name: \(quote(x.name))\n  q: \(quote(x.q))\n" }
        return s
    }

    /// save (the same words again renames, never doubles) or remove
    public static func saving(_ list: [Saved], name: String, q: String) -> [Saved] {
        let q = q.trimmingCharacters(in: .whitespaces), n = name.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        var out = list
        if let i = out.firstIndex(where: { $0.q == q }) { out[i].name = n.isEmpty ? q : n } else { out.append(Saved(name: n.isEmpty ? q : n, q: q)) }
        return out
    }
    public static func removing(_ list: [Saved], q: String) -> [Saved] { list.filter { $0.q != q } }
}

// MARK: - rules: Nexus's own filters

/// Mail's rules: `mail/rules.yaml` in the data folder, the same file the laptop writes (nexus mailrules.rs), Nexus's own filters
/// in place of Gmail's. The computers (the laptop, the G14) run them at every sync; the iPad adds one from a row's menu.
public enum MailRules {
    public static let file = "mail/rules.yaml"

    public struct Rule: Equatable, Sendable {
        public var from: String, subject: String, label: String, skipInbox: Bool, read: Bool
        public init(from: String, subject: String = "", label: String = "", skipInbox: Bool = false, read: Bool = false) {
            self.from = from.trimmingCharacters(in: .whitespaces).lowercased(); self.subject = subject; self.label = label; self.skipInbox = skipInbox; self.read = read
        }
        public var key: String { "\(from.lowercased())|\(subject.lowercased())" }
        var does: Bool { !label.trimmingCharacters(in: .whitespaces).isEmpty || skipInbox || read }
    }

    public static func parse(_ text: String?) -> [Rule] {
        guard let text, let any = try? Yams.load(yaml: text), let list = any as? [Any] else { return [] }
        var out: [Rule] = []
        for case let x as [String: Any] in list {
            let s = { (k: String) in "\(x[k] ?? "")".trimmingCharacters(in: .whitespaces) }
            let r = Rule(from: s("from"), subject: s("subject"), label: s("label"), skipInbox: x["skip_inbox"] as? Bool ?? false, read: x["mark_read"] as? Bool ?? false)
            if r.from.isEmpty || !r.does || out.contains(where: { $0.key == r.key }) { continue }
            out.append(r)
        }
        return out
    }

    public static func serialize(_ list: [Rule]) -> String {
        var s = "# Mail › rules: what Nexus does with new mail, on every sync (Settings › Mail, or Mail's row menu \"Always move mail from …\").\n# from: an address or @domain; subject: words its subject has; label: a Gmail label it gets; skip_inbox: out of the Inbox; mark_read.\n"
        if list.isEmpty { s += "[]\n" }
        for r in list {
            s += "- from: \(MailSearches.quote(r.from))\n"
            if !r.subject.isEmpty { s += "  subject: \(MailSearches.quote(r.subject))\n" }
            if !r.label.isEmpty { s += "  label: \(MailSearches.quote(r.label))\n" }
            if r.skipInbox { s += "  skip_inbox: true\n" }
            if r.read { s += "  mark_read: true\n" }
        }
        return s
    }

    /// added, or the one with the same key changed
    public static func saving(_ list: [Rule], _ r: Rule) -> [Rule] {
        var out = list
        if let i = out.firstIndex(where: { $0.key == r.key }) { out[i] = r } else { out.append(r) }
        return out
    }
    public static func removing(_ list: [Rule], key: String) -> [Rule] { list.filter { $0.key != key } }
}
