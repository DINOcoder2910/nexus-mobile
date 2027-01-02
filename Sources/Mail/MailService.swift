import Foundation
import NexusCore

/// Mail's questions (NexusCore MailBox): each goes to the hub (`POST /v2/mail` {cmd, args}), which hands it to the G14's Nexus, which
/// holds the Gmail sign-in the laptop handed over (the laptop's Settings › Mail › Use this Gmail on the iPad and iPhone). The answers
/// are the laptop's own. `-NexusTestMail` answers from a small pretend mailbox here instead (MailFake), for the UI tests.
@MainActor
@Observable
final class MailService {
    static let shared = MailService()
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestMail") || QueriesFake.on

    private(set) var status = MailBox.Status()
    /// The status has been asked once (so "not set up" isn't shown before the hub has answered).
    private(set) var loaded = false
    /// Why the hub couldn't be asked (no hub set up, the G14 is off, …).
    private(set) var problem: String?
    /// What was sent, archived or changed, so the lists look again.
    private(set) var version = 0
    /// a conversation to open when Mail next shows (Home's Needs reply)
    var openNext: String?
    /// words to search Mail for when it next shows (the one box's "Search mail for …")
    var searchNext: String?
    /// an email link to write from when Mail next shows (MailLinks)
    var writeNext: URL?
    /// what the three above ask, as one value to watch
    var asked: String { "\(openNext ?? "")\n\(searchNext ?? "")\n\(writeNext?.absoluteString ?? "")" }
    /// a message just sent that waits on the G14 (Undo send, Send later): Mail's bar offers Undo
    var pending: MailPending?
    private let fake = MailFake()

    func refresh() async {
        do {
            let v = try await call("mailStatus")
            status = MailBox.status(v)
            problem = nil
        } catch {
            problem = (error as? MailError)?.words ?? error.localizedDescription
        }
        loaded = true
    }

    func changed() { version += 1 }

    /// Send left a message waiting on the G14: the bar shows Undo; once its wait is over (and it wasn't taken back) a reply's
    /// Duet label comes off, as on the laptop, and the lists look again
    func queued(_ p: MailPending) {
        pending = p
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.barSeconds(p)))
            // (all of it, not its id alone: sent, taken back and sent again, the first one's wait must not end the second's)
            guard pending == p else { return }
            pending = nil
            // from a project's mailbox: look at its Sent, so its page can say he followed up (Queries)
            if !p.box.isEmpty {
                if !p.later { _ = try? await call("mailSync", [("box", .string(p.box))]) }
                changed()
                return
            }
            await answered(p.later ? "" : p.thread)
        }
    }

    /// a reply has gone: Duet's label comes off its conversation, as on the laptop, and the lists look again
    func answered(_ thread: String) async {
        if !thread.isEmpty, let flag = status.flagId {
            _ = try? await call("mailModify", [("id", .string(thread)), ("remove", .array([.string(flag)]))])
        }
        await refresh()
        changed()
    }

    /// Undo on a mail in its waiting seconds: it doesn't go, and its words come back for the composer
    func takeBack(_ p: MailPending) async throws -> MailBox.Draft {
        pending = nil
        let v = try await call("mailUnsend", [("id", .string(p.id))] + p.boxArgs)
        var back = MailBox.unsent(v)
        back.box = p.box
        await refresh()
        return back
    }

    /// The words as the mail's HTML part beside the plain text (the laptop's mailHtml): bold, lists and tables look as they did in the box.
    static func withHtml(_ d: MailBox.Draft) -> [(String, JSONValue)] {
        let args: [(String, JSONValue)] = d.args.object ?? []
        let html: String = RichWords.shared.mailHtml(d.body)
        guard !html.isEmpty else { return args }
        return args.filter { $0.0 != "html" } + [("html", .string(html))]
    }

    /// how long the bar stays: Undo send's wait and a moment more, or 8 s for Send later's note
    static func barSeconds(_ p: MailPending) -> Double {
        if p.later { return 8 }
        let nowMs: Double = Date().timeIntervalSince1970 * 1000
        let left: Double = (p.at - nowMs) / 1000
        return max(1, left + 1.5)
    }

    /// Home's Needs reply: mail Claude Duet flagged and the followed WhatsApp chats waiting (empty while Mail isn't set up)
    private(set) var needsReply: [MailBox.ReplyItem] = []
    func lookNeedsReply() async {
        if !loaded { await refresh() }
        guard status.connected, let v = try? await call("needsReply") else { needsReply = []; return }
        needsReply = MailBox.needsReply(v)
    }

    func call(_ cmd: String, _ args: [(String, JSONValue)] = []) async throws -> JSONValue {
        let a = JSONValue.object(args)
        if Self.test {
            try? await Task.sleep(for: .milliseconds(150))
            if QueriesFake.on, let v = try QueriesFake.shared.answer(cmd, a) { return v }
            return try fake.answer(cmd, a)
        }
        let d = UserDefaults.standard
        let token = (Keychain.get("hub-token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hub = HTTPSyncTransport.hubURL(d.string(forKey: "sync.hubAddress") ?? ""), !token.isEmpty else {
            throw MailError(words: "Set up sync with the hub first (Settings › Sync). Mail comes through it.")
        }
        var r = URLRequest(url: hub.appendingPathComponent("v2/mail"))
        r.httpMethod = "POST"
        r.timeoutInterval = cmd == "mailAttachment" ? 120 : 40
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue(d.string(forKey: "sync.deviceName") ?? Device.name, forHTTPHeaderField: "X-Nexus-Device")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(JSONValue.object([("cmd", .string(cmd)), ("args", a)]).text.utf8)
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self))
        if code == 404 { throw MailError(words: "The hub has no Mail yet: update it on the G14.") }
        if code == 401 { throw MailError(words: "The hub refused this \(Device.name)'s token. Check it in Settings › Sync.") }
        if let e = v?["error"]?.string { throw MailError(words: e) }
        if code != 200 { throw MailError(words: "The hub answered with an error (\(code)).") }
        return v?["ok"] ?? .null
    }
}

struct MailError: Error { let words: String }
/// what Send left waiting in the G14's outbox: its id there, when it goes (ms), and whether it was Send later
struct MailPending: Equatable {
    let id: String
    let at: Double
    let later: Bool
    let thread: String
    /// the project whose own mailbox it goes from (empty: his Gmail)
    var box: String = ""
    var boxArgs: [(String, JSONValue)] { box.isEmpty ? [] : [("box", .string(box))] }
}

/// The pretend mailbox for `-NexusTestMail`: Claude Duet's "Needs reply" mail from a mentor's office (every name here is invented) with Duet's draft in it, a class
/// mail with a PDF, a newsletter, and what was sent. It answers the commands the screens use, the laptop's way.
@MainActor
final class MailFake {
    struct Msg { var id: String; var from: String; var addr: String; var mine: Bool; var to: String; var cc: String; var text: String; var at: Double; var draft: Bool; var att: Bool; var files: [MailBox.File] = [] }
    /// `-NexusTestPdfRequest` (TestHooks+Pdf): the PDF someone sends back a moment after one is sent to them
    static var signs: ((_ to: String, _ file: MailBox.File) -> MailBox.File?)?
    struct Thread { var id: String; var subject: String; var labels: Set<String>; var msgs: [Msg] }
    private var threads: [Thread]
    private(set) var sent: [JSONValue] = []
    /// Snooze and the outbox (Undo send, Send later), as the G14's Nexus keeps them
    private var snoozed: [String: Double] = [:]
    /// Remind me if no reply: thread -> when (ms)
    private var nudges: [String: Double] = [:]
    struct Out { var id: String; var at: Double; var later: Bool; var args: JSONValue }
    private var outbox: [Out] = []
    private var queuedSoFar = 0
    private let invites = MailFakeInvites()
    /// what the last rule run moved (mailRulesUndo puts it back)
    private var ruled: [String] = []

    init() {
        let now = Date().timeIntervalSince1970 * 1000
        let min = 60_000.0
        threads = [
            Thread(id: "t3", subject: "Redox practice set", labels: ["INBOX", "UNREAD", "Label_2"], msgs: [
                Msg(id: "m3", from: "Ms Rao", addr: "ms.rao@school.example", mine: false, to: "me@example.com", cc: "",
                    text: "Hi all,\n\nThe redox set is attached. Due Thursday.\n\nMs Rao", at: now - 50 * min, draft: false, att: true)]),
            Thread(id: "t1", subject: "Project review: Wednesday, 9th December at 4:00pm", labels: ["INBOX", "Label_1", "STARRED"], msgs: [
                Msg(id: "m1", from: "Sonia (Theo Fenwick's office)", addr: "office@fenwick.example", mine: false, to: "Sam <sam@example.com>",
                    cc: "Robin <robin@example.com>, Me <me@example.com>",
                    text: "Dear Sam,\n\nMr. Fenwick can go through your project plan on Wednesday, 9th December at 4:00pm, at our Elm Street office.\nPlease confirm by tomorrow.\n\nRegards,\nSonia",
                    at: now - 26 * 60 * min, draft: false, att: false),
                Msg(id: "m5", from: "Me", addr: "me@example.com", mine: true, to: "office@fenwick.example", cc: "robin@example.com",
                    text: "Hi,\n\nThat time works for me. I will bring the project plan to Mr. Fenwick on Wednesday, 9th December at 4:00pm.\n\nThank you,\nSam",
                    at: now - 20 * min, draft: true, att: false)]),
            Thread(id: "t2", subject: "This week in revision", labels: ["INBOX", "UNREAD"], msgs: [
                Msg(id: "m2", from: "Study Weekly", addr: "news@study.example", mine: false, to: "me@example.com", cc: "",
                    text: "This week: three new chemistry papers and a revision guide.", at: now - 3 * 60 * min, draft: false, att: false)]),
            Thread(id: "t4", subject: "Notes from Tuesday", labels: ["SENT", "Label_3"], msgs: [
                Msg(id: "m4", from: "Me", addr: "me@example.com", mine: true, to: "Ben <ben@example.com>", cc: "", text: "Here are the notes.",
                    at: now - 5 * 24 * 60 * min, draft: false, att: false)]),
            // a CI notice: GitHub's tab, never Important (Dec 21 2026)
            Thread(id: "t6", subject: "[DINOcoder2910/nexus-mobile] Run failed: UI check", labels: ["INBOX"], msgs: [
                Msg(id: "m6", from: "DINOcoder2910", addr: "notifications@github.com", mine: false, to: "me@example.com", cc: "",
                    text: "UI check (simulator) failed on claude/project-thread.", at: now - 2 * 24 * 60 * min, draft: false, att: false)]),
            // a renewal: the Subscriptions tab, never Important (Dec 22 2026)
            Thread(id: "t7", subject: "Your subscription is renewing", labels: ["INBOX"], msgs: [
                Msg(id: "m7", from: "Apple", addr: "no_reply@email.apple.com", mine: false, to: "me@example.com", cc: "",
                    text: "Apple Music Individual (1 month) renews on 27 December 2026.", at: now - 3 * 24 * 60 * min, draft: false, att: false)]),
        ]
        if Self.busy { threads += Self.waiting(now) }
        if MailFakeInvites.on { threads += MailFakeInvites.threads(now) }
        // what Claude read (the laptop's suggest/pending/mail-<id>.json): the class mail and the meeting; the newsletter on Suggest
        let task: Fields = [("id", .string("s1")), ("what", .string("task")), ("title", .string("Do the redox practice set")),
                            ("due", .string(Days.iso(Date().addingTimeInterval(2 * 86_400)))), ("time", .null), ("why", .string("Due Thursday"))]
        let save: Fields = [("id", .string("s2")), ("what", .string("save")), ("title", .string("Keep the email in Chemistry HL")),
                            ("due", .null), ("time", .null), ("why", .string("Class material")), ("subject", .string("chemistry-hl"))]
        let meet: Fields = [("id", .string("s3")), ("what", .string("event")), ("title", .string("Meet Mr Fenwick at the Elm Street office")),
                            ("due", .string("2026-12-09")), ("time", .string("16:00")), ("why", .string("Confirm by tomorrow"))]
        reads = [
            "t3": (summary: "Ms Rao sent the redox practice set, due Thursday.", subjectName: "Chemistry HL", suggestions: [.object(task), .object(save)]),
            "t1": (summary: "Mr Fenwick can meet on Wednesday 9 Dec at 4pm; confirm by tomorrow.", subjectName: "", suggestions: [.object(meet)]),
        ]
    }

    /// `-NexusTestMailBusy`: more people waiting and two deadlines, for Needs you
    private static let busy = ProcessInfo.processInfo.arguments.contains("-NexusTestMailBusy")
    private static func waiting(_ now: Double) -> [Thread] {
        let hour = 3_600_000.0
        func one(_ id: String, _ from: String, _ addr: String, _ subject: String, _ text: String, _ hours: Double, _ label: String) -> Thread {
            Thread(id: id, subject: subject, labels: ["INBOX", label], msgs: [
                Msg(id: "m" + id, from: from, addr: addr, mine: false, to: "me@example.com", cc: "", text: text, at: now - hours * hour, draft: false, att: false)])
        }
        func dayMonth(_ n: Int) -> String { String(Days.label(Days.add(Days.today(), n)).dropFirst(4)) }
        return [
            one("t11", "Mr Lopez", "lopez@school.example", "Spanish oral: which slot?", "I have Tuesday period 4 or Wednesday lunch. Tell me which suits you.", 98, "Label_1"),
            one("t12", "Priya Shah", "priya@example.com", "Robotics poster, can you check the numbers?", "Printing it on Monday, so a quick look before then would help.", 9, "Label_1"),
            one("t13", "Counselling Office", "counselling@school.example", "Transcript request form", "Please send the signed form back, due \(dayMonth(4)).", 30, "Label_5"),
            one("t14", "Summer School", "hello@summer.example", "Your application is open", "Finish your personal statement, due \(dayMonth(6)).", 60, "Label_5"),
        ]
    }

    private var reads: [String: (summary: String, subjectName: String, suggestions: [JSONValue])] = [:]
    /// Suggest pressed: the next look says Claude is reading, the one after has its line
    private var asked: [String: Int] = [:]
    private(set) var accepted: [String] = []

    /// `asking`: this conversation's own look (the list's look for every row doesn't move Claude's reading on)
    private func read(_ id: String, asking: Bool) -> JSONValue? {
        if asking, let n = asked[id], n > 0 {
            asked[id] = n - 1
            if n == 1 && reads[id] == nil { reads[id] = (summary: "Three new chemistry papers and a revision guide this week.", subjectName: "", suggestions: []) }
            return .object([("kind", .string("mail")), ("key", .string(id)), ("suggestions", .array([])), ("reading", .bool(true))])
        }
        guard let r = reads[id] else { return nil }
        var o: Fields = [("kind", .string("mail")), ("key", .string(id)), ("label", .string("Email")), ("link", .string("")), ("summary", .string(r.summary))]
        o.append(("subjectName", r.subjectName.isEmpty ? JSONValue.null : JSONValue.string(r.subjectName)))
        o.append(("reading", .bool(false)))
        o.append(("suggestions", .array(r.suggestions)))
        return .object(o)
    }

    private typealias Fields = [(String, JSONValue)]

    private func status() -> JSONValue {
        let unread = threads.filter { $0.labels.contains("INBOX") && $0.labels.contains("UNREAD") }.count
        let flagged = threads.filter { $0.labels.contains("Label_1") }.count
        let l1: Fields = [("id", .string("Label_1")), ("name", .string("Needs reply"))]
        let l2: Fields = [("id", .string("Label_2")), ("name", .string("School"))]
        let l3: Fields = [("id", .string("Label_3")), ("name", .string("Duet/Waiting on them"))]
        let l4: Fields = [("id", .string("Label_4")), ("name", .string("Duet"))]
        let waiting = Double(threads.filter { $0.labels.contains("Label_3") }.count)
        let d3: Fields = [("id", .string("Label_3")), ("name", .string("Waiting on them")), ("count", .number(waiting))]
        var o: Fields = [("connected", .bool(true)), ("email", .string("me@example.com")), ("flagLabel", .string("Needs reply"))]
        o.append(("unread", .number(Double(unread))))
        o.append(("flagged", .number(Double(flagged))))
        o.append(("error", .string("")))
        o.append(("reconnect", .bool(false)))
        o.append(("labels", .array([.object(l1), .object(l2), .object(l3), .object(l4)])))
        let due = Double(threads.filter { $0.labels.contains("Label_5") }.count)
        let d5: Fields = [("id", .string("Label_5")), ("name", .string("Deadline")), ("count", .number(due))]
        o.append(("duetLabels", .array(Self.busy ? [.object(d3), .object(d5)] : [.object(d3)])))
        o.append(("snoozed", .number(Double(snoozed.count))))
        o.append(("outbox", .number(Double(outbox.count))))
        return .object(o)
    }

    private func labelList(_ t: Thread) -> JSONValue { .array(t.labels.sorted().map { JSONValue.string($0) }) }
    private func latest(_ t: Thread) -> Double { t.msgs.map(\.at).max() ?? 0 }

    private var slowOnce = ProcessInfo.processInfo.arguments.contains("-NexusTestMailSlow")
    /// two drafts nobody waits for: one left since the spring, one with nothing in it (Needs you only counts them)
    private var leftDrafts: [JSONValue] {
        let now: Double = Date().timeIntervalSince1970 * 1000
        return [("draft:old1", "Asking about the summer course", "To Harbour College", "Dear Sir or Madam", 212.0), ("draft:old2", "(no subject)", "(no one yet)", "", 3.0)].map { d in
            let o: Fields = [("id", .string(d.0)), ("subject", .string(d.1)), ("from", .string(d.2)), ("snippet", .string(d.3)), ("at", .number(now - d.4 * 86_400_000)),
                             ("count", .number(1)), ("draft", .string(String(d.0.dropFirst(6))))]
            return .object(o)
        }
    }
    private func row(_ t: Thread, draft: String? = nil) -> JSONValue {
        let last = t.msgs.last { !$0.draft } ?? t.msgs[0]
        let who = draft != nil ? "Me" : last.from
        let rid: String = draft.map { "draft:" + $0 } ?? t.id
        let snippet = String(last.text.prefix(90)).replacingOccurrences(of: "\n", with: " ")
        // (as the laptop counts a conversation: a draft in it too)
        let count = Double(draft != nil ? 1 : t.msgs.count)
        var o: Fields = [("id", .string(rid)), ("subject", .string(t.subject)), ("from", .string(who)), ("addr", .string(draft != nil ? "me@example.com" : last.addr))]
        o.append(("snippet", .string(snippet)))
        o.append(("at", .number(latest(t))))
        o.append(("unread", .bool(t.labels.contains("UNREAD"))))
        o.append(("starred", .bool(t.labels.contains("STARRED"))))
        o.append(("labels", labelList(t)))
        o.append(("count", .number(count)))
        if let d = draft { o.append(("draft", .string(d))) } else { o.append(("draft", .null)) }
        // the Inbox tab and Important mark, as the laptop's sorter gives them (mailsort.rs)
        let b = bucket(draft != nil ? "me@example.com" : last.addr)
        o.append(("bucket", .string(b)))
        o.append(("important", .bool(t.labels.contains("STARRED") || ["people", "school", "tutors"].contains(b))))
        return .object(o)
    }

    /// mailsort.rs's rules, cut down to the pretend mailbox's senders
    private func bucket(_ addr: String) -> String {
        let a = addr.lowercased()
        if a.hasSuffix("github.com") { return "github" }
        if a.hasSuffix("email.apple.com") { return "subscriptions" }
        if a.hasPrefix("news@") { return "newsletters" }
        if a.contains("no-reply") || a.contains("noreply") { return "updates" }
        return "people"
    }

    private func message(_ m: Msg, in t: Thread) -> JSONValue {
        var o: Fields = [("id", .string(m.id)), ("from", .string(m.from)), ("fromAddr", .string(m.addr)), ("mine", .bool(m.mine))]
        o.append(("to", .string(m.to)))
        o.append(("cc", .string(m.cc)))
        o.append(("replyTo", .string("")))
        o.append(("subject", .string(m.draft ? "Re: " + t.subject : t.subject)))
        o.append(("messageId", .string("<\(m.id)@example>")))
        o.append(("references", .string("")))
        o.append(("at", .number(m.at)))
        o.append(("text", .string(m.text)))
        o.append(("html", .null))
        o.append(("draft", .bool(m.draft)))
        o.append(("unread", .bool(false)))
        var atts: [JSONValue] = []
        if m.att {
            let a: Fields = [("id", .string("att1")), ("name", .string("redox-set.pdf")), ("size", .number(2048)), ("mime", .string("application/pdf"))]
            atts.append(.object(a))
        }
        for (i, f) in m.files.enumerated() {
            let a: Fields = [("id", .string("f\(i)")), ("name", .string(f.name)), ("size", .number(Double(f.size))), ("mime", .string("application/pdf"))]
            atts.append(.object(a))
        }
        o.append(("attachments", .array(atts)))
        if let i = MailFakeInvites.invite(in: t.id) { o.append(("invite", i)) }
        return .object(o)
    }

    /// the laptop's mail::tick: what's due goes, snoozes whose time came are back in the Inbox, unread
    private func tick() {
        let now = Date().timeIntervalSince1970 * 1000
        let due = outbox.filter { $0.at <= now }
        outbox.removeAll { $0.at <= now }
        for o in due { _ = deliver(o.args) }
        for (id, at) in nudges where at <= now {
            nudges[id] = nil
            if let i = threads.firstIndex(where: { $0.id == id }), threads[i].msgs.last?.mine == true { threads[i].labels.insert("INBOX"); threads[i].labels.insert("UNREAD") }
        }
        for (id, until) in snoozed where until <= now {
            snoozed[id] = nil
            if let i = threads.firstIndex(where: { $0.id == id }) { threads[i].labels.insert("INBOX"); threads[i].labels.insert("UNREAD") }
        }
    }

    private func deliver(_ a: JSONValue) -> JSONValue {
        let arg = { (k: String) in a[k]?.string ?? "" }
        sent.append(a)
        if !arg("draftId").isEmpty, let i = threads.firstIndex(where: { $0.msgs.contains { $0.draft } }) {
            threads[i].msgs.removeAll { $0.draft }
        }
        let tid = arg("threadId")
        let body = arg("body")
        let files: [MailBox.File] = (a["files"]?.array ?? []).map { f in
            let data = Data(base64Encoded: f["data"]?.string ?? "") ?? Data()
            return MailBox.File(name: f["name"]?.string ?? "", type: f["type"]?.string ?? "", data: data)
        }
        let msg = Msg(id: "s\(sent.count)", from: "Me", addr: "me@example.com", mine: true, to: arg("to"), cc: arg("cc"), text: body,
                      at: Date().timeIntervalSince1970 * 1000, draft: false, att: false, files: files)
        var into = tid
        if let i = threads.firstIndex(where: { $0.id == tid }) { threads[i].msgs.append(msg); threads[i].labels.insert("SENT") }
        else { into = "t\(100 + sent.count)"; threads.append(Thread(id: into, subject: arg("subject"), labels: ["SENT"], msgs: [msg])) }
        if let r = a["remind"]?.number { nudges[into] = r }
        if let f = msg.files.first, let back = Self.signs?(MailBox.address(arg("to")), f), let i = threads.firstIndex(where: { $0.id == into }) {
            threads[i].msgs.append(Msg(id: "back\(sent.count)", from: MailBox.name(arg("to")), addr: MailBox.address(arg("to")), mine: false, to: "me@example.com", cc: "", text: "Signed, here it is.", at: msg.at + 1000, draft: false, att: false, files: [back]))
        }
        return .object([("id", .string(msg.id)), ("threadId", .string(into))])
    }

    private var payingReads = 0
    private var admitGone: Set<String> = []
    private var admitAdded: [String: String] = [:]
    func admissions(_ cmd: String, _ a: JSONValue) -> JSONValue {
        let today = Days.today()
        let mail = a["mail"]?.string ?? ""
        switch cmd {
        case "admissionsMailAdd": admitAdded[mail] = "amt1"; return .object([("task", .string("amt1"))])
        case "admissionsMailDismiss":
            if a["back"]?.bool == true { admitGone.remove(mail); admitAdded[mail] = nil } else { admitGone.insert(mail) }
            return .object([("ok", .bool(true))])
        case "admissionsMailRead": return .object([("ok", .bool(true)), ("found", .number(4))])
        case "admissionsDay":
            let row: [(String, JSONValue)] = [("id", .string("northwestern")), ("name", .string("Northwestern")), ("round", .string("ed")),
                                              ("portal", .string("https://apply.northwestern.edu/portal/status")), ("stage", .string("today")), ("day", .string(today)), ("about", .bool(false))]
            return .object([("items", .array([.object(row)]))])
        default:
            func it(_ id: String, _ school: (String, String), _ kind: String, _ subject: String, _ back: Int, task: (String, String)? = nil) -> JSONValue {
                var o: [(String, JSONValue)] = [("id", .string(id)), ("source", .string("gmail")), ("schools", .array([.object([("id", .string(school.0)), ("name", .string(school.1))])])),
                    ("kind", .string(kind)), ("subject", .string(subject)), ("from", .string("\(school.1) Admissions")), ("at", .number(0)), ("day", .string(Days.add(today, -back))), ("snippet", .string(""))]
                if let t = task { o.append(("task", .object([("title", .string(t.0)), ("due", .string(t.1))]))) }
                if let t = admitAdded[id] { o.append(("added", .string(t))) }
                return .object(o)
            }
            let only = a["id"]?.string ?? ""
            let all = [
                it("am1", ("northwestern", "Northwestern"), "missing", "Your application is incomplete: mid-year report", 1, task: ("Send Northwestern what's missing", Days.add(today, 3))),
                it("am2", ("columbia", "Columbia"), "portal", "Your Columbia applicant portal is ready", 3, task: ("Set up the Columbia portal", Days.add(today, 2))),
                it("am3", ("northwestern", "Northwestern"), "received", "Application - Complete", 6),
                it("am4", ("ucla", "UCLA"), "news", "Bruin Day is coming", 9),
            ].filter { x in !admitGone.contains(x["id"]?.string ?? "") && (only.isEmpty || x["schools"]?.array?.first?["id"]?.string == only) }
            var dec: [(String, JSONValue)] = []
            if only.isEmpty || only == "northwestern" { dec.append(("northwestern", .object([("day", .string(today)), ("from", .string("mail")), ("about", .bool(true))]))) }
            return .object([("items", .array(all)), ("decides", .object(dec))])
        }
    }

    /// who the pretend mailbox knows: the office is Theo Fenwick's page, a counsellor
    struct Known { let name: String; let addr: String; let role: String; let page: String }
    static let known: [Known] = [
        Known(name: "Ms Rao", addr: "ms.rao@school.example", role: "", page: ""),
        Known(name: "Sonia (Theo Fenwick's office)", addr: "office@fenwick.example", role: "counsellor", page: "Theo Fenwick"),
        Known(name: "Ben", addr: "ben@example.com", role: "", page: ""),
        Known(name: "Ana Lopez", addr: "ana@example.com", role: "", page: ""),
    ]
    private func someone(_ p: Known) -> JSONValue {
        let last = threads.filter { t in t.msgs.contains { $0.addr == p.addr || $0.to.contains(p.addr) } }.max { latest($0) < latest($1) }
        var o: Fields = [("name", .string(p.name)), ("addr", .string(p.addr)), ("mine", .bool(true)), ("addrs", .array([.string(p.addr)]))]
        o.append(("at", .number(last.map { latest($0) } ?? 0)))
        o.append(("subject", .string(last?.subject ?? "")))
        o.append(("role", p.role.isEmpty ? JSONValue.null : JSONValue.string(p.role)))
        o.append(("page", p.page.isEmpty ? JSONValue.null : JSONValue.string(p.page)))
        return .object(o)
    }

    func answer(_ cmd: String, _ a: JSONValue) throws -> JSONValue {
        let arg = { (k: String) in a[k]?.string ?? "" }
        tick()
        switch cmd {
        case "mailStatus", "mailSync": return status()
        case "mailInvite", "calInviteFind", "calRsvp": return try invites.answer(cmd, a)
        case "mailList", "mailCached":
            let view = arg("view").isEmpty ? "inbox" : arg("view")
            let q = arg("q").lowercased()
            let sorted = threads.sorted { latest($0) > latest($1) }
            if view == "drafts" && q.isEmpty {
                return .object([("items", .array(sorted.filter { $0.msgs.contains { $0.draft } }.map { row($0, draft: "r1") } + leftDrafts)), ("next", .null)])
            }
            let named: [String: String] = ["inbox": "INBOX", "flagged": "Label_1", "starred": "STARRED", "sent": "SENT"]
            var want: String? = named[view]
            if want == nil && view.hasPrefix("label:") { want = String(view.dropFirst(6)) }
            if !q.isEmpty { want = nil }
            let items = sorted.filter { t in
                if let w = want, !t.labels.contains(w) { return false }
                if t.labels.contains("TRASH") { return false }
                // a few of Gmail's search words; the rest is plain text
                for w in q.split(separator: " ").map(String.init) {
                    switch w {
                    case "is:unread": if !t.labels.contains("UNREAD") { return false }
                    case "is:starred": if !t.labels.contains("STARRED") { return false }
                    case "has:attachment": if !t.msgs.contains(where: { $0.att }) { return false }
                    case _ where w.hasPrefix("newer_than:"): if latest(t) < (Date().timeIntervalSince1970 - 7 * 86_400) * 1000 { return false }
                    case _ where w.hasPrefix("from:"): if !t.msgs.contains(where: { ($0.from + " " + $0.addr).lowercased().contains(w.dropFirst(5)) }) { return false }
                    default: if !(t.subject + " " + t.msgs.map { $0.from + " " + $0.text }.joined(separator: " ")).lowercased().contains(w) { return false }
                    }
                }
                return true
            }
            // `-NexusTestMailSlow`: Gmail asks for a wait the first time the Inbox is read, as the G14 passes it on
            if cmd == "mailList" && view == "inbox" && q.isEmpty && slowOnce {
                slowOnce = false
                return .object([("items", .array(items.prefix(2).map { row($0) })), ("next", .null), ("error", .string("Gmail asked to wait")), ("slow", .number(9000))])
            }
            return .object([("items", .array(items.map { row($0) })), ("next", .null)])
        case "mailThread":
            // (as the laptop's mail.rs answers for one this Gmail doesn't have: NOT_HERE)
            guard let i = threads.firstIndex(where: { $0.id == arg("id") }) else { throw MailError(words: GmailLink.notHere + " (it isn't in this Gmail).") }
            if a["markRead"]?.bool != false { threads[i].labels.remove("UNREAD") }
            let t = threads[i]
            let msgs: [JSONValue] = t.msgs.map { message($0, in: t) }
            var o: Fields = [("id", .string(t.id)), ("subject", .string(t.subject)), ("labels", labelList(t))]
            o.append(("starred", .bool(t.labels.contains("STARRED"))))
            o.append(("messages", .array(msgs)))
            o.append(("link", .string("https://mail.google.com/mail/u/0/#all/" + t.id)))
            return .object(o)
        // Mail's rules (nexus mailrules.rs): the Inbox's mail from that sender gets the label and leaves; Undo puts a run back
        case "mailRulesRun":
            let from = arg("from").lowercased()
            var moved: [JSONValue] = []
            for i in threads.indices where threads[i].labels.contains("INBOX") && threads[i].msgs.contains(where: { !$0.mine && (from.hasPrefix("@") ? $0.addr.lowercased().hasSuffix(from) : $0.addr.lowercased() == from) }) {
                threads[i].labels.remove("INBOX"); threads[i].labels.insert("Label_9"); ruled.append(threads[i].id)
                moved.append(.object([("id", .string(threads[i].id)), ("subject", .string(threads[i].subject))]))
            }
            return .object([("batch", .number(1)), ("n", .number(Double(moved.count))), ("items", .array(moved))])
        case "mailRulesUndo":
            for i in threads.indices where ruled.contains(threads[i].id) { threads[i].labels.insert("INBOX"); threads[i].labels.remove("Label_9") }
            let n = ruled.count; ruled = []
            return .object([("ok", .bool(true)), ("n", .number(Double(n)))])
        case "mailModify", "mailTrash", "mailUndo":
            guard let i = threads.firstIndex(where: { $0.id == arg("id") }) else { throw MailError(words: "That conversation is gone.") }
            let ids = { (k: String) in (a[k]?.array ?? []).compactMap(\.string).map { $0 == "flag" ? "Label_1" : $0 } }
            if cmd == "mailTrash" { threads[i].labels.insert("TRASH") }
            for l in ids("add") { threads[i].labels.insert(l) }
            for l in ids("remove") { threads[i].labels.remove(l) }
            return .object([("id", .string(threads[i].id))])
        case "mailDraft":
            guard let t = threads.first(where: { $0.msgs.contains { $0.draft } }), let m = t.msgs.first(where: { $0.draft }) else { throw MailError(words: "That draft is gone.") }
            let o: Fields = [("draftId", .string("r1")), ("threadId", .string(t.id)), ("to", .string(m.to)), ("cc", .string(m.cc)),
                             ("subject", .string("Re: " + t.subject)), ("body", .string(m.text)), ("inReplyTo", .string("<m1@example>")), ("references", .string(""))]
            return .object(o)
        case "mailSend":
            // Undo send waits 8 s here (the G14's Settings › Mail wait), Send later until its time
            let now = Date().timeIntervalSince1970 * 1000
            let later = a["at"]?.number
            if a["undo"]?.bool == true || later != nil {
                var fields = a.object ?? []
                fields.removeAll { $0.0 == "undo" || $0.0 == "at" }
                // (8 s: a slow CI Mac takes a few seconds between seeing Undo and tapping it)
                queuedSoFar += 1 // (an id taken back isn't given again, as on the G14)
                let out = Out(id: "out\(queuedSoFar)", at: later ?? now + 8000, later: later != nil, args: .object(fields))
                outbox.append(out)
                return .object([("ok", .bool(true)), ("queued", .string(out.id)), ("at", .number(out.at)), ("later", .bool(out.later))])
            }
            return deliver(a)
        case "mailOutbox":
            let items: [JSONValue] = outbox.map { o in
                let f: Fields = [("id", .string(o.id)), ("at", .number(o.at)), ("later", .bool(o.later)), ("error", .string("")), ("tries", .number(0)),
                                 ("to", .string(o.args["to"]?.string ?? "")), ("subject", .string(o.args["subject"]?.string ?? "")),
                                 ("snippet", .string(o.args["body"]?.string ?? "")), ("threadId", .string(o.args["threadId"]?.string ?? ""))]
                return .object(f)
            }
            return .object([("items", .array(items))])
        case "mailUnsend":
            guard let i = outbox.firstIndex(where: { $0.id == arg("id") }) else { throw MailError(words: "It was already sent.") }
            let o = outbox.remove(at: i)
            return .object([("ok", .bool(true)), ("args", o.args)])
        case "mailSendNow":
            guard let i = outbox.firstIndex(where: { $0.id == arg("id") }) else { throw MailError(words: "It was already sent.") }
            let o = outbox.remove(at: i)
            _ = deliver(o.args)
            return .object([("ok", .bool(true))])
        case "mailSnooze":
            guard let i = threads.firstIndex(where: { $0.id == arg("id") }), let until = a["until"]?.number else { throw MailError(words: "That conversation is gone.") }
            threads[i].labels.remove("INBOX")
            snoozed[threads[i].id] = until
            return .object([("ok", .bool(true)), ("until", .number(until))])
        case "mailTemplates":
            let one: JSONValue = .object([("name", .string("Absent today")), ("subject", .string("Absent today")), ("body", .string("Dear {name},\n\nI am ill today and will catch up on the notes."))])
            return .object([("items", .array([one]))])
        case "mailContacts":
            let q = arg("q").lowercased()
            var hits: [JSONValue] = []
            for p in Self.known where !q.isEmpty {
                let words: [String] = (p.name + " " + p.role).lowercased().components(separatedBy: CharacterSet.letters.inverted)
                if p.addr.hasPrefix(q) || words.contains(where: { $0.hasPrefix(q) }) { hits.append(someone(p)) }
            }
            return .object([("items", .array(hits))])
        case "mailPeople":
            let page: JSONValue = .object([("name", .string("Theo Fenwick")), ("ws", .null)])
            return .object([("items", .array(Self.known.filter { $0.addr != "ana@example.com" }.map { someone($0) })), ("pages", .array([page])), ("looking", .bool(false))])
        case "mailPerson":
            let addr = arg("addr").lowercased()
            let who = Self.known.first { $0.addr == addr } ?? Known(name: arg("name"), addr: addr, role: "", page: "")
            let theirs = threads.filter { t in t.msgs.contains { $0.addr == addr || $0.to.lowercased().contains(addr) || $0.cc.lowercased().contains(addr) } }
            let rows: [JSONValue] = theirs.sorted { latest($0) > latest($1) }.map { row($0) }
            return .object([("person", someone(who)), ("recent", .array(rows)), ("q", .string("from:" + addr)), ("offline", .bool(false))])
        case "mailNudge":
            let at = a["at"]?.number ?? 0
            nudges[arg("id")] = at > 0 ? at : nil
            return .object([("ok", .bool(true)), ("at", .number(at))])
        case "mailUnsnooze":
            if nudges[arg("id")] != nil && snoozed[arg("id")] == nil { nudges[arg("id")] = nil; return .object([("ok", .bool(true)), ("nudge", .bool(true))]) }
            guard snoozed[arg("id")] != nil, let i = threads.firstIndex(where: { $0.id == arg("id") }) else { throw MailError(words: "It isn't snoozed.") }
            snoozed[arg("id")] = nil
            threads[i].labels.insert("INBOX")
            return .object([("ok", .bool(true))])
        case "mailSnoozed":
            var items: [JSONValue] = []
            for t in threads.sorted(by: { (snoozed[$0.id] ?? 0) < (snoozed[$1.id] ?? 0) }) {
                guard let until = snoozed[t.id], var o = row(t).object else { continue }
                o.append(("until", .number(until)))
                items.append(.object(o))
            }
            for t in threads {
                guard let at = nudges[t.id], var o = row(t).object else { continue }
                o.append(("until", .number(at))); o.append(("nudge", .bool(true)))
                items.append(.object(o))
            }
            return .object([("items", .array(items)), ("view", .string("snoozed"))])
        case "mailSaveDraft": return .object([("draftId", .string("r9"))])
        case "mailSuggested":
            let asking = a["ids"]?.array != nil
            let ids = a["ids"]?.array?.compactMap(\.string) ?? threads.map(\.id)
            var items: Fields = []
            for id in ids { if let r = read(id, asking: asking) { items.append((id, r)) } }
            return .object([("items", .object(items))])
        case "mailSuggest":
            let id = arg("id")
            guard threads.contains(where: { $0.id == id }) else { throw MailError(words: "That mail isn't in Mail's lists yet: open Mail once and try again.") }
            asked[id] = 2
            return .object([("id", .string(id)), ("job", .number(1)), ("reading", .bool(true))])
        case "suggestAccept", "suggestDismiss":
            let key = arg("key")
            let ids = (a["ids"]?.array ?? []).compactMap(\.string)
            guard arg("kind") == "mail", var r = reads[key] else { throw MailError(words: "Nothing waits for that mail.") }
            let before = r.suggestions.count
            r.suggestions.removeAll { ids.contains($0["id"]?.string ?? "") }
            reads[key] = r
            if cmd == "suggestDismiss" { return .object([("items", .array([]))]) }
            accepted += ids
            let changes: [JSONValue] = ids.map { JSONValue.object([("change", .string("c-" + $0))]) }
            return .object([("added", .number(Double(before - r.suggestions.count))), ("changes", .array(changes))])
        // the sample folder's Lab report waits on Ms Sutton: her answer came by mail (the laptop's waitReplies)
        case "waitReplies":
            let open: Fields = [("place", .string("mail")), ("at", .string("t3"))]
            let o: Fields = [("id", .string("smp7")), ("title", .string("Lab report")), ("on", .string("Ms Sutton")), ("kind", .string("mail")),
                             ("from", .string("Ms Sutton")), ("line", .string("Marked: see my comments on the method")),
                             ("at", .number(Date().timeIntervalSince1970 * 1000 - 3_600_000)), ("open", .object(open))]
            return .object([("items", .array([.object(o)]))])
        case "needsReply":
            var items: [JSONValue] = threads.filter { $0.labels.contains("Label_1") }.map { (t: Thread) -> JSONValue in
                let first = t.msgs.first { !$0.draft && !$0.mine } ?? t.msgs[0]
                let open: Fields = [("place", .string("mail")), ("at", .string(t.id))]
                let o: Fields = [("kind", .string("mail")), ("id", .string(t.id)), ("from", .string(first.from)), ("line", .string(t.subject)),
                                 ("at", .number(latest(t))), ("open", .object(open))]
                return .object(o)
            }
            let wa: Fields = [("kind", .string("whatsapp")), ("id", .string("mr-rao-physics")), ("from", .string("Mr Rao Physics")),
                              ("line", .string("Can you send the lab write-up tonight?")), ("at", .number(Date().timeIntervalSince1970 * 1000 - 2 * 3_600_000)),
                              ("open", .object([("place", .string("whatsapp"))]))]
            items.append(.object(wa))
            return .object([("items", .array(items))])
        case "mailAttachment":
            if let m = threads.flatMap(\.msgs).first(where: { $0.id == arg("message") }), let i = m.files.indices.first(where: { "f\($0)" == arg("id") }) {
                return .object([("name", .string(m.files[i].name)), ("size", .number(Double(m.files[i].size))), ("program", .bool(false)), ("data", .string(m.files[i].data))])
            }
            let data = Data("%PDF-1.4 pretend".utf8).base64EncodedString()
            let o: Fields = [("name", .string("redox-set.pdf")), ("size", .number(9)), ("program", .bool(false)), ("data", .string(data))]
            return .object(o)
        // Applications' admissions mail (the G14's admitmail.rs through the hub): three schools' email, one asking for a task
        case "admissionsMail", "admissionsDay", "admissionsMailRead", "admissionsMailAdd", "admissionsMailDismiss": return admissions(cmd, a)
        // a class's Home (the G14's subjectfeed.rs and drive.rs through the hub): Chemistry's teacher mail, school mail and class
        // chat; its Drive files and folder. Other classes have nothing, and Drive is connected.
        case "subjectFeed":
            let now = Date().timeIntervalSince1970 * 1000
            guard arg("id").hasPrefix("chem") else { return .object([("items", .array([]))]) }
            let rows: [Fields] = [
                [("kind", .string("gmail")), ("id", .string("t3")), ("from", .string("Ms Rao")), ("title", .string("Redox practice set")),
                 ("text", .string("The redox set is attached. Due Thursday.")), ("at", .number(now - 50 * 60_000)), ("unread", .bool(true))],
                [("kind", .string("whatsapp")), ("id", .string("Chem class:1")), ("from", .string("Rohan Sir")), ("title", .string("Chem class")),
                 ("text", .string("Bring the titration readings tomorrow")), ("at", .number(now - 5 * 3_600_000))],
                [("kind", .string("school")), ("id", .string("s1")), ("from", .string("Chemistry HL")), ("title", .string("Unit test on R3.1")),
                 ("text", .string("The unit test is on Monday, period 3.")), ("when", .string("Dec 10")), ("unread", .bool(false))],
            ]
            return .object([("items", .array(rows.map { .object($0) }))])
        case "driveFiles":
            guard arg("id").hasPrefix("chem") else { return .object([("connected", .bool(true)), ("files", .array([])), ("folders", .array([])), ("total", .number(0))]) }
            let iso = ISO8601DateFormatter()
            let ago = { (h: Double) in JSONValue.string(iso.string(from: Date().addingTimeInterval(-h * 3600))) }
            let files: [Fields] = [
                [("id", .string("d1")), ("name", .string("R3.1 Proton transfer slides")), ("kind", .string("slides")), ("modified", ago(20)),
                 ("link", .string("https://docs.google.com/presentation/d/d1")), ("owner", .string("Ms Rao")), ("why", .string("in Chemistry HL 2026"))],
                [("id", .string("d2")), ("name", .string("Titration lab data")), ("kind", .string("sheet")), ("modified", ago(50)),
                 ("link", .string("https://docs.google.com/spreadsheets/d/d2")), ("owner", .string("you")), ("why", .string("its name"))],
                [("id", .string("d3")), ("name", .string("Redox practice set.pdf")), ("kind", .string("pdf")), ("modified", ago(80)),
                 ("link", .string("https://drive.google.com/file/d/d3")), ("owner", .string("Ms Rao")), ("why", .string("unit R3.2"))],
            ]
            let folder: Fields = [("id", .string("f1")), ("name", .string("Chemistry HL 2026")), ("link", .string("https://drive.google.com/drive/folders/f1"))]
            return .object([("connected", .bool(true)), ("files", .array(files.map { .object($0) })), ("folders", .array([.object(folder)])), ("total", .number(3))])
        // a class's unit guides (the G14's drive.rs driveGuides through the hub): the class with the coursebook in TestHooks has two
        case "driveGuides":
            guard arg("id").hasPrefix("chem") else { return .object([("connected", .bool(true)), ("guides", .array([]))]) }
            let rows: [Fields] = [
                [("unit", .number(3)), ("name", .string("Unit 3 Guide Micro 2.5-6")), ("title", .string("Micro 2.5-6")), ("link", .string("https://docs.google.com/document/d/g3"))],
                [("unit", .number(9)), ("name", .string("Unit 9 Guide- Employment and Inflation")), ("title", .string("Employment and Inflation")), ("link", .string("https://docs.google.com/document/d/g9"))],
            ]
            return .object([("connected", .bool(true)), ("guides", .array(rows.map { .object($0) }))])
        // What I pay for (the G14's paying.rs through the hub): two batches, nothing new in them
        case "payingRead":
            payingReads += 1
            return .object([("ok", .bool(true)), ("read", .number(2)), ("changed", .number(0)), ("waiting", .bool(payingReads % 2 == 1))])
        default: throw MailError(words: "Not here: \(cmd)")
        }
    }
}
