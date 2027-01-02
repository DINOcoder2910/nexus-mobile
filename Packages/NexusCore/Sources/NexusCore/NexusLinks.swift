import Foundation

// Round 5 of "Join up Nexus's places" (Dec 4 2026): what a `nexus://` link names, the subject a calendar event is about, and the
// Home Screen widget's glance. Read here once so a task's "From", the app's link handler, the event sheet and the widget agree
// with the laptop (desktop TaskPanel.tsx `inNexus`, backend timeline.rs `ev_ws`, exams.rs's `exam` tag).

/// What a `nexus://` link opens. The laptop writes `nexus://board/<path>?at=x,y` (a task made on a board), `nexus://recording/
/// <path>?at=<seconds>` (said in a recording), `nexus://idea/<id>`, `nexus://school/<id>/essays?name=<name>` and
/// `nexus://whatsapp/<chat>`, `nexus://calendar/<day>?event=<id>` (Prepare for it) and `nexus://file/<path>` (Drop's Make a task);
/// the iPad's own Live Activity and alerts use `nexus://task/<id>`, `nexus://today` and the like.
public enum NexusLinkTarget: Equatable, Sendable {
    case task(String)
    /// a board folder ("notebooks/Chem/R3/Lesson 1.board"), and the spot it was written at (board units) when the link says
    case board(path: String, x: Double?, y: Double?)
    case recording(path: String, at: Double?)
    case idea(String)
    /// a school's page (its essays when the link says so)
    case school(id: String, name: String)
    /// a class, project or person's page (`nexus://subject/<id>`: an event's subject)
    case subject(String)
    /// someone's page, by their People page's id or their name (`nexus://person/<who>`: a date of theirs in the Calendar, its reminder)
    case person(String)
    /// a side project's page (`nexus://project/<id>`: someone wrote to its mailbox, nexus enquiries.rs)
    case project(String)
    case whatsapp(chat: String)
    /// the school mail a task was made from (`nexus://schoolmail/<Outlook's id>`, the laptop's schoolmail.rs): Outlook on the
    /// laptop opens it
    case schoolMail(id: String)
    /// the Calendar on a day (`nexus://calendar/<day>?event=<id>`: the event a task was made to prepare for)
    case calendar(day: String)
    /// a card of the Brain, by its id or its file's path (`nexus://card/<id>`, percent-encoded)
    case card(String)
    /// a day's page (`nexus://day/<day>`)
    case dayPage(String)
    /// a file in the data folder (`nexus://file/<path>`), only a path inside it (`inDataFolder`)
    case file(path: String)
    /// a shared design or deck (`nexus://design#<room>.<secret>`): what follows the #, which only the app and its page ever see
    case design(link: String)
    /// a place by name (`nexus://today`, `nexus://mail`, `nexus://recordings`, …): the app's own handler knows them
    case place(String)

    /// The target of a link, nil when it isn't a `nexus://` one or names nothing.
    public static func read(_ text: String) -> NexusLinkTarget? {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), c.scheme == "nexus",
              let host = c.host, !host.isEmpty else { return nil }
        let raw = String(c.percentEncodedPath.drop { $0 == "/" })
        let path: String = raw.removingPercentEncoding ?? raw
        let items: [URLQueryItem] = c.queryItems ?? []
        func query(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch host {
        case "design":
            guard let l = StudioRooms.link(text) else { return nil }
            return .design(link: l.tail)
        case "task":
            return path.isEmpty ? nil : .task(path)
        case "board":
            if path.isEmpty { return nil }
            let xy: [Double] = (query("at") ?? "").split(separator: ",").compactMap { Double(String($0)) }
            if xy.count == 2 { return .board(path: path, x: xy[0], y: xy[1]) }
            return .board(path: path, x: nil, y: nil)
        case "recording":
            if path.isEmpty { return nil }
            return .recording(path: path, at: query("at").flatMap { Double($0) })
        case "idea":
            return path.isEmpty ? nil : .idea(path)
        case "school":
            let id = path.split(separator: "/").first.map(String.init) ?? ""
            if id.isEmpty { return nil }
            return .school(id: id, name: query("name") ?? "")
        case "subject":
            return path.isEmpty ? nil : .subject(path)
        case "person":
            return path.isEmpty ? nil : .person(path)
        case "project":
            return path.isEmpty || path.contains("/") ? nil : .project(path)
        case "whatsapp":
            return .whatsapp(chat: path)
        case "schoolmail":
            // one id, as the laptop's source.ts reads it (no "/" in it)
            if path.isEmpty || path.contains("/") { return nil }
            return .schoolMail(id: path)
        case "calendar":
            // a day opens the Calendar on it; `nexus://calendar` alone (the Planner's switch) is the place, as before
            let day = path.split(separator: "/").first.map(String.init) ?? ""
            return Days.isIso(day) ? .calendar(day: day) : .place(host)
        case "card":
            return path.isEmpty ? nil : .card(path)
        case "day":
            return Days.isIso(path) ? .dayPage(path) : nil
        case "file":
            // only the first "/" is the path's start: "nexus://file//etc" is a leading slash, refused
            let enc = String(c.percentEncodedPath.dropFirst())
            let p: String = enc.removingPercentEncoding ?? ""
            return inDataFolder(p) ? .file(path: p) : nil
        default:
            return .place(host)
        }
    }

    /// What a button for it says when the task gives no label of its own.
    public var words: String {
        switch self {
        case .task: return "Open the task"
        case .board: return "Open the board where it was written"
        case .recording: return "Open the recording where it was said"
        case .idea: return "Open the idea it came from"
        case .school(_, let name): return name.isEmpty ? "Open the school" : "Open \(name)'s essays"
        case .subject, .project, .person: return "Open its page"
        case .whatsapp(let chat): return chat.isEmpty ? "A WhatsApp chat" : "WhatsApp: \(chat)"
        case .schoolMail: return "School mail"
        case .calendar: return "Open the Calendar on that day"
        case .card: return "Open the card"
        case .dayPage: return "Open that day's page"
        case .file: return "Open the file it came from"
        case .design: return "Open the shared design or film"
        case .place(let p): return "Open \(p)"
        }
    }

    /// A path a link may open: relative to the data folder, never out of it, as the laptop checks (nexus desktop/src/nav/source.ts
    /// `inDataFolder`): no drive letter ("C:/…"), leading slash, backslash, ".." part or control character.
    public static func inDataFolder(_ p: String) -> Bool {
        if p.isEmpty || p.hasPrefix("/") || p.contains("\\") { return false }
        let b = Array(p.utf8)
        // a Windows drive ("C:/Users/…")
        if b.count >= 2, b[1] == UInt8(ascii: ":") {
            let lower = b[0] | 0x20
            if lower >= UInt8(ascii: "a"), lower <= UInt8(ascii: "z") { return false }
        }
        if b.contains(where: { $0 < 0x20 }) { return false }
        for part in p.split(separator: "/", omittingEmptySubsequences: false) where part == ".." { return false }
        return true
    }

    /// A link to a class, project or person's page.
    public static func subjectLink(_ id: String) -> String {
        "nexus://subject/" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)
    }
}

extension CaptureParse {
    /// The class, project or person an event's title is about: the capture's own word match on it, never a parked one (the laptop's
    /// `eventWs`). "Chemistry" → Chemistry HL; "Meeting with Mr Lopez" → Mr Lopez's page.
    public static func eventWorkstream(_ title: String, in s: Snapshot) -> Workstream? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        guard let w = matchCapture(t, in: s).workstream, !w.parked else { return nil }
        return w
    }
}

/// The Home Screen widget's glance (Widgets/NexusHomeWidget.swift, NexusGlance): the next class today, what is due today and the
/// next exam (a task tagged `exam`, as the laptop's exams.rs), worked out on the iPad or iPhone and sent with the widget's card.
public enum DayGlance {
    public struct Event: Equatable {
        public var title: String
        public var start: Date
        public var end: Date
        public init(title: String, start: Date, end: Date) { self.title = title; self.start = start; self.end = end }
    }

    public struct Result: Equatable {
        public var nextClass: String?
        public var classAt: Date?
        public var due: [String] = []
        public var exam: String?
        public var examDay: String?
        public init() {}
    }

    /// `events`: today's timed events. The next class is the first one not over yet whose title names a class (a group of kind
    /// `class`), else the first one not over yet.
    public static func make(_ s: Snapshot, today: String, now: Date, events: [Event]) -> Result {
        var r = Result()
        let coming: [Event] = events.filter { $0.end > now }.sorted { $0.start < $1.start }
        var pick: Event? = nil
        for e in coming {
            guard let w = CaptureParse.eventWorkstream(e.title, in: s) else { continue }
            let kind: String? = s.groups.first { $0.id == w.group }?.kind
            if kind == "class" { pick = e; break }
        }
        if pick == nil { pick = coming.first }
        if let p = pick { r.nextClass = p.title; r.classAt = p.start }
        let open: [NexusTask] = s.tasks.values.filter { !$0.done && !$0.someday }.sorted { $0.order < $1.order }
        r.due = open.filter { $0.due == today }.map(\.text)
        var best: NexusTask? = nil
        for t in open {
            guard let d = t.due, Days.isIso(d), d >= today else { continue }
            guard t.tags.contains(where: { $0.lowercased() == "exam" }) else { continue }
            if let b = best, let bd = b.due, bd <= d { continue }
            best = t
        }
        if let b = best { r.exam = b.text; r.examDay = b.due }
        return r
    }
}

/// A Gmail conversation's web link, as the laptop reads it (nexus desktop/src/nav/source.ts `gmailThreadOf`): every email opens in
/// Mail (Dec 21 2026: some opened Gmail on the web, others Mail), Gmail on the web only when Mail can't have it.
public enum GmailLink {
    private static let shape = try! NSRegularExpression(pattern: "^https://mail\\.google\\.com/mail/[^#]*#(?:[^/#]+/)+([A-Za-z0-9]+)$")

    /// the conversation's id in a Gmail link ("…/mail/u/0/#all/<id>", "#inbox/<id>", "#label/School/<id>"); nil for any other link
    public static func thread(_ url: String) -> String? {
        let s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let ns = s as NSString
        guard let m = shape.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// how the laptop's mailThread starts its answer for a conversation this Gmail doesn't have (mail.rs NOT_HERE)
    public static let notHere = "Nexus Mail doesn\u{2019}t have this email"
    public static func isNotHere(_ words: String) -> Bool { words.hasPrefix(notHere) }

    /// Gmail on the web at a conversation: the link it was opened from, else Gmail's own link to it
    public static func web(_ id: String, from link: String? = nil) -> URL? {
        if let l = link, let u = URL(string: l) { return u }
        return URL(string: "https://mail.google.com/mail/#all/" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id))
    }
}

/// An email link (mailto:): what it fills into a new email, as the laptop reads it (nexus desktop/src/nav/mailto.ts `readMailto`;
/// Dec 22 2026, his "mail doesn't open in Nexus Mail"). Several people, to/cc/bcc/subject/body; any other field, such as a file to
/// attach, is ignored. A link only fills the email: he sends it.
public enum EmailLink {
    public static func isOne(_ url: String) -> Bool {
        url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("mailto:")
    }

    /// the new email a link asks for; nil for any other link
    public static func draft(_ url: String) -> MailBox.Draft? {
        guard isOne(url) else { return nil }
        let whole = url.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst(7)
        let link: Substring = whole.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let halves = link.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var d = MailBox.Draft(kind: .new)
        d.to = line(plain(String(halves.first ?? "")))
        guard halves.count > 1 else { return d }
        // (some apps write the & between fields as HTML does)
        let fields = String(halves[1]).replacingOccurrences(of: "&amp;", with: "&")
        for part in fields.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard kv.count == 2 else { continue }
            let key = plain(String(kv[0])).lowercased()
            let value = plain(String(kv[1]))
            switch key {
            case "to": d.to = joined(d.to, line(value))
            case "cc": d.cc = joined(d.cc, line(value))
            case "bcc": d.bcc = joined(d.bcc, line(value))
            case "subject": d.subject = line(value)
            case "body":
                let words = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                d.body = d.body.isEmpty ? words : "\(d.body)\n\(words)"
            default: break
            }
        }
        return d
    }

    /// %XX back to the letter; a stray % stays as it is, and a + is a plus
    private static func plain(_ s: String) -> String {
        let bytes = Array(s.utf8)
        var out: [UInt8] = []
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x25, i + 2 < bytes.count {
                let hex = String(decoding: bytes[(i + 1)...(i + 2)], as: UTF8.self)
                if let b = UInt8(hex, radix: 16) {
                    out.append(b)
                    i += 3
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }
    private static func line(_ s: String) -> String {
        s.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
    private static func joined(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        return b.isEmpty ? a : "\(a), \(b)"
    }
}
