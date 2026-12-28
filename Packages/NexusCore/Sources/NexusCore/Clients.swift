import Foundation

// Clients: the apps he builds for other people, read from the files the laptop writes in the data folder (`clients/<client>/`; nexus
// docs/clients.md "In the data folder" and "Claude's loop on what they ask"). The laptop's rules are the truth: its `clientsList`,
// `clientPerson` (desktop/backend/src/clients.rs) and `clientWork` (clients/work.rs, Requests.tsx). Fixtures/shared/clients.json holds
// what both must answer.
//
// THE RULE HERE: nothing in this file, or built on it, sends anything to a client. The laptop alone holds the keys, sends, and writes
// `talk.jsonl`, `updates.jsonl`, `work.jsonl`, `status.json` and `client.json`; the iPad and iPhone never write those. They write
// small files, each given back here as a path and its text for the app to put through its own backend: `<person>/seen.json` (he has
// read up to here), `<person>/drafts/<id>.json` (a reply that waits for him to send it from the laptop) and
// `builds/<person>/<key>/read.json` (he has looked at what they built, ClientsBuilds.swift), and remove only drafts.
// Where there is a board, `news-draft.json` is one more draft of that kind (ClientsBoard.swift).
//
// A DRAFT is `{text, original?, why, by, at}`, one file each, its id the file's name (`<13-digit ms>-<6 hex>`, as talk ids are). `by` is
// `me`, `loop` or another Claude's name; `original` is the words Claude suggested, there only while his edit differs from them. The old
// `<person>/draft.json` is read as one more draft with the id `draft` and never written: a change to it goes to a new file in drafts/
// and the old one is removed after.
//
// Reading is plain FileManager work on values that are Sendable, so it can all run off the main thread. A missing folder is no
// clients; a file or a line that can't be read is passed over.

// MARK: - what the reading gives

/// Every client, by name, and the one number for the badge.
public struct ClientList: Equatable, Sendable {
    public var clients: [Client] = []
    public init(clients: [Client] = []) { self.clients = clients }
    /// Messages he hasn't read, over all clients.
    public var unread: Int { clients.reduce(0) { $0 + $1.unread } }
    /// Unread messages, new builds, fixes ready to look at and fixes that are stuck, over all clients.
    public var badge: Int { clients.reduce(0) { $0 + $1.badge } }
    public subscript(id: String) -> Client? { clients.first { $0.id == id } }
}

public struct Client: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The app's own id (`northgate-orders`) and the name people know it by.
    public var app: String
    public var appName: String
    public var look: ClientLook
    public var loop: ClientLoop
    public var people: [ClientPerson]
    /// Every update, as the file has them (oldest first), each with who has it.
    public var updates: [ClientUpdate]
    /// The newest update offered for each system, whoever it is for.
    public var newestMac: ClientNewest?
    public var newestWindows: ClientNewest?
    public var requests: ClientRequestCounts
    /// who gets which version, and the ways in
    public var access: ClientAccess
    /// what people ask for and his news, where the laptop keeps a board (the Community)
    public var board: ClientBoard?
    /// What the laptop has ready to send. Nil when it says nothing.
    public var ready: ClientReady?
    /// what each version is called, and what was built into it
    public var about = ClientVersions()
    public var unread: Int { people.reduce(0) { $0 + $1.unread } }
    /// unread words, new builds, people asking to come in, and fixes that wait on him
    public var badge: Int { unread + newBuilds + access.asks.count + requests.ready + requests.stuck }
}

/// The client's own colours, as `#RRGGBB` (nil: Nexus's accent).
public struct ClientLook: Equatable, Sendable {
    public var main: String?
    public var second: String?
}

/// What Claude does by itself for a client: reads what they send, and starts fixes (`auto`), waits for his go (`ask`) or makes none.
public struct ClientLoop: Equatable, Sendable {
    public enum Fix: String, Equatable, Sendable { case auto, ask, off }
    public var read = true
    public var fix = Fix.ask
}

public struct ClientRequestCounts: Equatable, Sendable {
    public var ready = 0
    public var stuck = 0
    /// Every one still on its way to being shipped, ready and stuck too.
    public var open = 0
}

public struct ClientPerson: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var role: String
    public var added: String
    /// Taken off the app: nothing goes to them any more.
    public var off: Bool
    public var unread: Int
    public var last: ClientLast?
    /// The latest seen first.
    public var computers: [ClientComputer]
    /// How many replies wait for him to send them, and whether any of them is Claude's.
    public var drafts: Int
    public var claudeDraft: Bool
    /// What they build Nexus with, while they are in; nil for someone who isn't a co-developer.
    public var build: ClientBuildLevel?
    public var builds: ClientBuildCounts
    /// "Draft ready", "3 drafts"; nil for none.
    public var draftWords: String? { drafts == 0 ? nil : drafts == 1 ? "Draft ready" : "\(drafts) drafts" }
}

/// The last thing said, either way, for a row in the list.
public struct ClientLast: Equatable, Sendable {
    public var from: ClientTalkItem.From
    public var at: String
    public var kind: ClientTalkItem.Kind
    /// 160 characters at most.
    public var text: String
    public var state: ClientTalkItem.Sending?
    public var tryout: ClientTalkItem.Tryout?
    public var date: Date? { Clients.date(at) }
}

public enum ClientOS: String, Equatable, Sendable {
    case macos, windows
    public var word: String { self == .macos ? "Mac" : "Windows" }
}

/// The newest update offered to a computer or a system.
public struct ClientNewest: Equatable, Sendable {
    public var version: String
    public var title: String
    public var at: String
}

/// A person's computer, as its app said last. Whether its key is trusted is known only on the laptop.
public struct ClientComputer: Equatable, Sendable, Identifiable {
    public var id: String
    public var os: ClientOS?
    public var osVersion: String
    public var version: String
    /// When it was last seen ("" for not yet).
    public var seen: String
    /// How long the app took to open.
    public var startMs: Int?
    public var errors: Int?
    public var updateState: ClientUpdateState?
    /// The newest update for this system and this person.
    public var newest: ClientNewest?
    /// There is a newer version for it than the one it has.
    public var behind: Bool
    /// what each version is called
    var about = ClientVersions()
    public var seenDate: Date? { Clients.date(seen) }
    /// Its last try at an update that is newer than what it has went wrong.
    public var installFailed: Bool { ahead && updateState?.state == .failed }
    var ahead: Bool { updateState.map { !$0.version.isEmpty && Clients.compareVersions($0.version, version) > 0 } ?? false }

    /// The versions that line names: the one it has, then the newer one it waits for or couldn't install.
    public var versionsNamed: [String] {
        let newer: String? = ahead ? updateState?.version : behind ? newest?.version : nil
        return [version, newer ?? ""].filter { !$0.isEmpty }
    }

    /// Where it stands with its updates, in one line, in the laptop's words (`updateWords`).
    public var updateWords: ClientUpdateWords {
        let has = about.name(version)
        if ahead, let u = updateState {
            switch u.state {
            case .failed: return ClientUpdateWords(text: "Couldn't install version \(about.name(u.version))", tone: .warn, why: u.why)
            case .downloading: return ClientUpdateWords(text: "Downloading version \(about.name(u.version))", tone: .plain)
            case .downloaded: return ClientUpdateWords(text: "Has version \(has), \(about.name(u.version)) is ready to install", tone: .plain)
            case .installed: return ClientUpdateWords(text: "Version \(about.name(u.version)) is ready, it opens next time", tone: .plain)
            case .offered, .other: break
            }
        }
        guard let n = newest else { return ClientUpdateWords(text: "Has version \(has)", tone: .plain) }
        if behind {
            let offered = ahead && updateState?.state == .offered
            return ClientUpdateWords(text: "Has version \(has), \(about.name(n.version)) \(offered ? "is offered" : "is waiting for it")", tone: .plain)
        }
        return ClientUpdateWords(text: "Has version \(has), the newest", tone: .good)
    }
}

public struct ClientUpdateState: Equatable, Sendable {
    public enum State: String, Equatable, Sendable { case offered, downloading, downloaded, installed, failed, other }
    public var state: State
    public var version: String
    public var why: String?
}

/// How a chip or a line is coloured.
public enum ClientTone: Equatable, Sendable { case plain, good, warn, claude }

public struct ClientUpdateWords: Equatable, Sendable {
    public var text: String
    public var tone: ClientTone
    public var why: String?
}

/// One version for one system (a line of updates.jsonl).
public struct ClientUpdate: Equatable, Sendable, Identifiable {
    public enum State: String, Equatable, Sendable { case waiting, sent, saved, other }
    /// One computer that has it, or a newer one.
    public struct Has: Equatable, Sendable {
        public var person: String
        public var personName: String
        public var computer: String
        public var os: ClientOS
    }
    public var id: String { "\(version)-\(system)" }
    public var version: String
    /// The system as the file has it, and as one of the two known ones.
    public var system: String
    public var os: ClientOS?
    public var title: String
    public var note: String
    /// The people it is for (`*`: everyone).
    public var people: [String]
    public var at: String
    public var sentAt: String?
    public var size: Int?
    /// of its installer, which a press to offer it names
    public var sha256: String?
    /// Saved as a file he gives by hand: no app is offered it.
    public var byHand: Bool
    public var withdrawn: Bool
    public var state: State?
    /// Why it couldn't go yet.
    public var why: String?
    public var has: [Has]
    public var date: Date? { Clients.date(at) }
    public func isFor(_ person: String) -> Bool { people.contains { $0 == "*" || $0 == person } }
    /// The names of who has it, each once.
    public var hasNames: [String] { has.reduce(into: []) { if !$0.contains($1.personName) { $0.append($1.personName) } } }
}

/// A file someone sent, as its path in the data folder (always inside the client's own folder).
public struct ClientFile: Equatable, Sendable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var isPicture: Bool { ["png", "jpg", "jpeg", "webp", "gif"].contains((path as NSString).pathExtension.lowercased()) }
}

/// One item of a person's talk.
public struct ClientTalkItem: Equatable, Sendable, Identifiable {
    public enum From: String, Equatable, Sendable { case me, them }
    /// Feedback is about a place in their app, `tryout` is a change that went out to try (or what they said of one), a build is something
    /// a co-developer made (or his answer to it); anything else is read as a message.
    public enum Kind: String, Equatable, Sendable { case message, feedback, tryout, build }
    /// The build a line of that kind is about, to open it by.
    public struct Build: Equatable, Sendable {
        public var key: String
        public var round: Int
        /// How many changes: those they sent, or those his answer is about.
        public var changes: Int
        /// What he decided, by the change's id; empty on theirs.
        public var answers: [String: ClientBuildChange.State]
        public var starting: Bool
        /// From someone who isn't a co-developer.
        public var unasked: Bool
    }
    /// Where a message of his stands: waiting to go, sent, or on their computer.
    public enum Sending: String, Equatable, Sendable { case waiting, sent, got }
    /// A request it went into.
    public struct Request: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var state: ClientRequest.State
    }
    /// The try-out a `tryout` item is about.
    public struct Tryout: Equatable, Sendable {
        public var id: String
        public var title: String
        /// The request it is for.
        public var work: String?
        /// What they said of it (theirs only).
        public var say: ClientTryout.Say?
    }
    public var id: String
    public var from: From
    public var at: String
    public var kind: Kind
    public var text: String
    public var screen: String?
    public var part: String?
    public var version: String?
    public var files: [ClientFile]
    public var state: Sending?
    /// Why a message of his couldn't go yet.
    public var why: String?
    public var unread: Bool
    public var requests: [Request]
    /// Always there on a `tryout` item.
    public var tryout: Tryout?
    public var build: Build?
    public var date: Date? { Clients.date(at) }
    /// "Orders › Total", where in their app it is about.
    public var place: String? { let p = [screen, part].compactMap { $0 }; return p.isEmpty ? nil : p.joined(separator: " › ") }
}

/// A reply that waits for him to send it from the laptop.
public struct ClientDraft: Equatable, Sendable, Identifiable {
    /// The file's name without its ending; `draft` for the old draft.json.
    public var id: String
    public var text: String
    /// What Claude suggested, when he has changed it since.
    public var original: String?
    public var why: String
    /// `me` (he wrote it), `loop` (Claude's), or another Claude's name.
    public var by: String
    public var at: String
    public var mine: Bool { by == "me" }
    public var edited: Bool { original != nil }
    /// Its words on one line, for a draft that isn't open.
    public static func line(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

/// One person's page.
public struct ClientPersonPage: Equatable, Sendable {
    public var client: Client
    public var person: ClientPerson
    /// As the file has them, oldest first.
    public var talk: [ClientTalkItem]
    /// The replies that wait, the oldest first.
    public var drafts: [ClientDraft]
    /// The updates for them, with their computers that have each.
    public var updates: [ClientUpdate]
    /// How they get on with the courses he gave them.
    public var courses: [ClientCourse]
    public var computers: [ClientComputer] { person.computers }
}

/// One thing people at a client asked for (a line of work.jsonl).
public struct ClientRequest: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable { case problem, change, question }
    public enum State: String, Equatable, Sendable, CaseIterable {
        case asked, queued, working, ready, shipping, shipped, sent, stuck, closed
        /// As a chip says it (the laptop's `WORK_WORD`).
        public var word: String {
            switch self {
            case .asked: return "Noted"
            case .queued: return "In line"
            case .working: return "Claude is on it"
            case .ready: return "Fix to look at"
            case .shipping: return "Shipping"
            case .shipped: return "In the next update"
            case .sent: return "Went out"
            case .stuck: return "Stuck"
            case .closed: return "Closed"
            }
        }
        public var tone: ClientTone {
            switch self {
            case .queued, .working: return .claude
            case .ready: return .good
            case .stuck: return .warn
            default: return .plain
            }
        }
    }
    public enum Group: String, Equatable, Sendable, CaseIterable {
        case look, on, done
        public var title: String { switch self { case .look: return "Look at these"; case .on: return "Claude is on it"; case .done: return "Done" } }
    }
    public struct Asker: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
    }
    /// What someone said that it came from, out of their talk.
    public struct Words: Equatable, Sendable, Identifiable {
        public var id: String { "\(person)/\(item)" }
        public var person: String
        public var name: String
        /// The talk item's id.
        public var item: String
        public var at: String
        public var text: String
        public var screen: String?
        public var part: String?
        public var version: String?
        public var files: [ClientFile]
        public var date: Date? { Clients.date(at) }
        public var place: String? { let p = [screen, part].compactMap { $0 }; return p.isEmpty ? nil : p.joined(separator: " › ") }
    }
    /// What Claude changed for it.
    public struct Fix: Equatable, Sendable {
        public var title: String
        public var summary: String
        /// The words Claude wrote for them, for when it is out.
        public var reply: String
        /// The code files it changed.
        public var files: [String]
        /// The app's own checks after it, in one line ("" when they haven't run).
        public var checks: String
        /// What Claude is doing now (the laptop keeps this to itself most of the time).
        public var step: String?
        /// The change that was made, which a press to ship it names.
        public var commit: String?
        /// There is a change made that can be tried and shipped.
        public var made: Bool { commit != nil }
        /// What he asked to change after looking, the latest last.
        public var asked: [String]
    }
    public var id: String
    public var at: String
    public var changedAt: String
    public var kind: Kind
    public var title: String
    public var what: String
    public var needsFix: Bool
    public var people: [Asker]
    public var words: [Words]
    public var state: State
    /// Why it is stuck.
    public var why: String?
    /// A question that was answered, which closed it.
    public var answered: Bool
    public var version: String?
    public var fix: Fix?
    /// The change sent out to try, the newest one.
    public var tryout: ClientTryout?
    /// The laptop can send its fix out to try: only an app that had a try-out before is known to take one, for which apps do is in the code beside the laptop.
    public var canTry = false
    public var group: Group
    /// Where it stands, as its row says it (the laptop's `standing`).
    public var status: String
    /// the version it went out in as he reads it, "1.3"
    public var versionName: String?
    public var tone: ClientTone { state.tone }
    public var changedDate: Date? { Clients.date(changedAt) ?? Clients.date(at) }
}

/// A client's requests: what needs him, what Claude is on, what is done, each in the laptop's order.
public struct ClientRequests: Equatable, Sendable {
    public var look: [ClientRequest] = []
    public var on: [ClientRequest] = []
    public var done: [ClientRequest] = []
    public init(look: [ClientRequest] = [], on: [ClientRequest] = [], done: [ClientRequest] = []) {
        self.look = look
        self.on = on
        self.done = done
    }
    public var all: [ClientRequest] { look + on + done }
    public var isEmpty: Bool { look.isEmpty && on.isEmpty && done.isEmpty }
    public subscript(group: ClientRequest.Group) -> [ClientRequest] { switch group { case .look: return look; case .on: return on; case .done: return done } }
    public subscript(id: String) -> ClientRequest? { all.first { $0.id == id } }
}

/// A file for the app to write: its path in the data folder and its whole text.
public struct ClientWrite: Equatable, Sendable {
    public var path: String
    public var text: String
    public init(path: String, text: String) {
        self.path = path
        self.text = text
    }
}

/// A change to one draft, for the app to make: `write` first, then `remove`.
public struct ClientDraftChange: Equatable, Sendable {
    /// The draft's id once this is done (and once `back` is written).
    public var id: String
    public var write: ClientWrite?
    /// A path in the data folder.
    public var remove: String?
    /// What Undo writes: the file as it was (an old draft.json comes back in drafts/). Nil for a new draft.
    public var back: ClientWrite?
}

// MARK: - reading and the writes

public enum Clients {
    /// The folder in the data folder, to watch for changes.
    public static let folder = "clients"
    /// A draft's longest text, as the laptop cuts it.
    public static let draftMax = 20_000

    /// Every client with its people, updates and counts.
    public static func all(in data: URL) -> ClientList {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: data.appendingPathComponent(folder).path)) ?? []
        let found = names.filter(isName).sorted().compactMap { Folder(data: data, client: $0)?.client() }
        return ClientList(clients: found.enumerated().sorted { a, b in
            let (x, y) = (a.element.name.lowercased(), b.element.name.lowercased())
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element))
    }

    /// One person's page (nil: no such client or person).
    public static func person(_ person: String, of client: String, in data: URL) -> ClientPersonPage? {
        guard let f = Folder(data: data, client: client), f.people.contains(where: { $0.id == person }) else { return nil }
        let c = f.client()
        guard let p = c.people.first(where: { $0.id == person }) else { return nil }
        let updates = c.updates.filter { $0.isFor(person) }.map { u in var u = u; u.has = u.has.filter { $0.person == person }; return u }
        return ClientPersonPage(client: c, person: p, talk: f.talkItems(person), drafts: f.drafts(person), updates: updates, courses: courses(of: person, client, in: data))
    }

    /// What a client's people asked for (nil: no such client).
    public static func requests(of client: String, in data: URL, now: Date = Date()) -> ClientRequests? {
        guard let f = Folder(data: data, client: client) else { return nil }
        // the newest change first, then by where each stands
        let rows = f.requests(now).sorted { a, b in
            let (x, y) = (max(ms(a.changedAt), ms(a.at)), max(ms(b.changedAt), ms(b.at)))
            return x == y ? after(a.id, b.id) : x > y
        }
        func part(_ g: ClientRequest.Group, _ order: [[ClientRequest.State]]) -> [ClientRequest] {
            order.flatMap { states in rows.filter { $0.group == g && states.contains($0.state) } }
        }
        return ClientRequests(look: part(.look, [[.ready], [.stuck], [.asked]]), on: part(.on, [[.working], [.shipping], [.queued], [.asked]]),
                              done: part(.done, [[.shipped], [.sent, .closed]]))
    }

    /// He has read a person's talk to its end: the `seen.json` to write, or nil when it says so already. An item that came in late (with
    /// an older id than the last one read) stays unread until the laptop clears it: that mark is in talk.jsonl, which is the laptop's.
    public static func markRead(_ person: String, of client: String, in data: URL, now: Date = Date(), timeZone: TimeZone = .current) -> ClientWrite? {
        guard let f = Folder(data: data, client: client), f.people.contains(where: { $0.id == person }) else { return nil }
        let last = f.talk(person).filter { str($0, "from") == "them" }.map { str($0, "id") }.reduce("") { after($1, $0) ? $1 : $0 }
        guard after(last, f.seen(person)) else { return nil }
        return ClientWrite(path: "\(folder)/\(client)/\(person)/seen.json", text: JSONValue.object([("last", .string(last)), ("at", .string(stamp(now, timeZone)))]).text)
    }

    // MARK: drafts

    /// The id of the old one-draft file, `<person>/draft.json`.
    public static let oldDraft = "draft"

    /// A reply he wrote, as a draft of its own. Nil when there are no words in it or an id is not one.
    public static func newDraft(_ text: String, for person: String, of client: String, now: Date = Date(), timeZone: TimeZone = .current) -> ClientDraftChange? {
        let text = clip(text, draftMax), id = newDraftId(now)
        guard !text.isEmpty, let path = draftPath(id, for: person, of: client) else { return nil }
        let d = JSONValue.object([("text", .string(text)), ("why", .string("")), ("by", .string("me")), ("at", .string(stamp(now, timeZone)))])
        return ClientDraftChange(id: id, write: ClientWrite(path: path, text: d.text + "\n"))
    }

    /// His words in a draft that is there: the file as it is now with its `text` changed, everything else in it kept. The first edit of one
    /// of Claude's keeps the suggested words as `original`. Nil for no words, or a draft that is gone.
    public static func editDraft(_ id: String, to text: String, for person: String, of client: String, in data: URL, now: Date = Date()) -> ClientDraftChange? {
        let text = clip(text, draftMax)
        guard !text.isEmpty, let (raw, d) = draftFile(id, for: person, of: client, in: data) else { return nil }
        let suggested: String? = str(d, "by") == "me" ? nil : some(d, "original") ?? str(d, "text")
        let original: String? = suggested.flatMap { clip($0, draftMax) == text ? nil : $0 }
        let next = d.setting("text", .string(text)).setting("original", original.map { .string($0) })
        return change(id, raw, next, for: person, of: client, now)
    }

    /// Claude's own words again. Nil when the draft is gone or was never changed.
    public static func revertDraft(_ id: String, for person: String, of client: String, in data: URL, now: Date = Date()) -> ClientDraftChange? {
        guard let (raw, d) = draftFile(id, for: person, of: client, in: data), let original = some(d, "original") else { return nil }
        return change(id, raw, d.setting("text", .string(original)).setting("original", nil), for: person, of: client, now)
    }

    /// Not now: that one file goes. Nil when it is gone already.
    public static func removeDraft(_ id: String, for person: String, of client: String, in data: URL, now: Date = Date()) -> ClientDraftChange? {
        guard let path = draftPath(id, for: person, of: client), let (raw, d) = draftFile(id, for: person, of: client, in: data) else { return nil }
        let to = id == oldDraft ? movedId(d, now) : id
        return ClientDraftChange(id: to, remove: path, back: draftPath(to, for: person, of: client).map { ClientWrite(path: $0, text: raw) })
    }

    /// Where a draft is. Nil when an id is not one.
    public static func draftPath(_ id: String, for person: String, of client: String) -> String? {
        guard isName(client), isName(person), id == oldDraft || isDraftId(id) else { return nil }
        return "\(folder)/\(client)/\(person)/" + (id == oldDraft ? "draft.json" : "drafts/\(id).json")
    }

    /// As a message's: 13 digits (ms), a dash, 6 hex.
    static func isDraftId(_ id: String) -> Bool {
        let b = Array(id.utf8)
        func digit(_ c: UInt8) -> Bool { (48...57).contains(c) }
        guard b.count == 20, b[13] == 45 else { return false }
        return b[..<13].allSatisfy(digit) && b[14...].allSatisfy { digit($0) || (97...102).contains($0) }
    }

    private static func newDraftId(_ now: Date) -> String {
        let ms = String(Int64((now.timeIntervalSince1970 * 1000).rounded()))
        let end = String(Int.random(in: 0..<0x1000000), radix: 16)
        return String(repeating: "0", count: max(0, 13 - ms.count)) + ms + "-" + String(repeating: "0", count: 6 - end.count) + end
    }

    /// The id draft.json gets in drafts/: from its own `at`, so the laptop and the iPad give it the same one.
    private static func movedId(_ d: JSONValue, _ now: Date) -> String {
        let at = date(str(d, "at")) ?? now
        return String(newDraftId(at).prefix(14)) + "000000"
    }

    /// a draft's file as it is now: its text and what it says
    private static func draftFile(_ id: String, for person: String, of client: String, in data: URL) -> (String, JSONValue)? {
        guard let path = draftPath(id, for: person, of: client), let raw = try? String(contentsOf: data.appendingPathComponent(path), encoding: .utf8),
              let d = try? JSONValue.parse(raw), some(d, "text") != nil else { return nil }
        return (raw, d)
    }

    private static func change(_ id: String, _ raw: String, _ next: JSONValue, for person: String, of client: String, _ now: Date) -> ClientDraftChange? {
        let to = id == oldDraft ? movedId(next, now) : id
        guard let path = draftPath(to, for: person, of: client) else { return nil }
        return ClientDraftChange(id: to, write: ClientWrite(path: path, text: next.text + "\n"), remove: id == oldDraft ? draftPath(id, for: person, of: client) : nil,
                                 back: ClientWrite(path: path, text: raw))
    }

    // MARK: names, versions, times

    /// A client's or a person's id: `a-z 0-9 -`, 40 at most, not a name Windows keeps for itself.
    public static func isName(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard !b.isEmpty, b.count <= 40, b[0] != 45, b.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) else { return false }
        return !(["con", "prn", "aux", "nul"].contains(s) || (b.count == 4 && (s.hasPrefix("com") || s.hasPrefix("lpt"))))
    }

    /// Semver's order (below 0: `a` is older): 1.10.0 after 1.9.0, 1.2.0 after 1.2.0-beta.1; what isn't a version is before all that are.
    public static func compareVersions(_ a: String, _ b: String) -> Int {
        guard let x = version(a), let y = version(b) else { return (version(a) == nil ? 0 : 1) - (version(b) == nil ? 0 : 1) }
        for (p, q) in zip(x.n, y.n) where p != q { return p < q ? -1 : 1 }
        if x.pre.isEmpty || y.pre.isEmpty { return (x.pre.isEmpty ? 1 : 0) - (y.pre.isEmpty ? 1 : 0) }
        func digits(_ s: String) -> Bool { s.utf8.allSatisfy { (48...57).contains($0) } }
        for (p, q) in zip(x.pre, y.pre) {
            switch (digits(p), digits(q)) {
            case (true, false): return -1
            case (false, true): return 1
            case (true, true):
                let (m, n) = (String(p.drop { $0 == "0" }), String(q.drop { $0 == "0" }))
                if m != n { return m.utf8.count != n.utf8.count ? (m.utf8.count < n.utf8.count ? -1 : 1) : (after(n, m) ? -1 : 1) }
            default: if p != q { return after(q, p) ? -1 : 1 }
            }
        }
        return x.pre.count == y.pre.count ? 0 : x.pre.count < y.pre.count ? -1 : 1
    }

    static func version(_ s: String) -> (n: [Int], pre: [String])? {
        let cut = s.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard s.utf8.count <= 40, let core = cut.first else { return nil }
        let n = core.split(separator: ".", omittingEmptySubsequences: false).map { x -> Int? in
            guard !x.isEmpty, x.utf8.count <= 9, x.utf8.allSatisfy({ (48...57).contains($0) }), x == "0" || !x.hasPrefix("0") else { return nil }
            return Int(x)
        }
        let pre = cut.count < 2 ? [] : cut[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard n.count == 3, !n.contains(nil), pre.allSatisfy({ p in !p.isEmpty && p.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 } }) else { return nil }
        return (n.compactMap { $0 }, pre)
    }

    private static let iso = ISO8601DateFormatter()
    /// A time as the files have it, with or without a fraction of a second.
    public static func date(_ s: String) -> Date? {
        guard let dot = s.firstIndex(of: ".") else { return iso.date(from: s) }
        let digits = s[s.index(after: dot)...].prefix { ("0"..."9").contains($0) }
        guard let d = iso.date(from: String(s[..<dot]) + s[digits.endIndex...]) else { return nil }
        return d.addingTimeInterval((Double(digits.prefix(3)) ?? 0) / pow(10, Double(min(3, digits.count))))
    }
    static func ms(_ s: String) -> Double { date(s).map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? 0 }

    /// Now as the laptop writes it: `2026-12-22T09:14:00+05:30`.
    static func stamp(_ d: Date, _ zone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxx"
        return f.string(from: d)
    }

    // MARK: reading one client's files

    static func str(_ v: JSONValue?, _ key: String) -> String { v?[key]?.string ?? "" }
    static func some(_ v: JSONValue?, _ key: String) -> String? { let s = str(v, key); return s.isEmpty ? nil : s }
    static func whole(_ v: JSONValue?, _ key: String) -> Int? { v?[key]?.number.flatMap { $0.isFinite && abs($0) < 1e15 ? Int($0.rounded()) : nil } }
    static func clip(_ s: String, _ n: Int) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
        return t.count <= n ? String(t) : String(String.UnicodeScalarView(t.prefix(n)))
    }
    /// Ids in order of their bytes, as the laptop compares them.
    static func after(_ a: String, _ b: String) -> Bool { b.utf8.lexicographicallyPrecedes(a.utf8) }

    static func osOf(_ s: String) -> ClientOS? {
        let t = s.lowercased()
        return t.contains("mac") || t.contains("darwin") ? .macos : t.contains("win") ? .windows : nil
    }

    /// The newest update still offered for a system (one saved as a file is given by hand: no app waits for it), for one person when named.
    static func newest(_ updates: [ClientUpdate], _ os: ClientOS?, for person: String? = nil) -> ClientNewest? {
        var best: ClientUpdate?
        for u in updates where os != nil && u.system == os?.rawValue && !u.withdrawn && !u.byHand && person.map(u.isFor) ?? true {
            if best.map({ compareVersions(u.version, $0.version) >= 0 }) ?? true { best = u }
        }
        return best.map { ClientNewest(version: $0.version, title: $0.title, at: $0.at) }
    }

    /// The app's own checks in one line, from words, `{ok}` or a list of them.
    static func checkWords(_ c: JSONValue?) -> String {
        guard let c else { return "" }
        if let s = c.string { return s }
        if let ok = c["ok"] { return ok.bool == true ? "The app's checks passed" : "The app's checks didn't pass" }
        let all = c.array ?? []
        if all.isEmpty { return "" }
        let bad = all.filter { $0["ok"]?.bool == false }.map { some($0, "name") ?? "a check" }
        if !bad.isEmpty { return "Didn't pass: \(bad.joined(separator: ", "))" }
        return all.count == 1 ? "The app's check passed" : "The app's \(all.count) checks passed"
    }

    /// One client's folder, for one reading.
    struct Folder {
        let id: String
        let dir: URL
        let head: JSONValue
        let people: [(id: String, head: JSONValue)]

        init?(data: URL, client: String) {
            guard Clients.isName(client) else { return nil }
            id = client
            dir = data.appendingPathComponent(Clients.folder).appendingPathComponent(client)
            guard let c = Self.object(dir.appendingPathComponent("client.json")), str(c, "id") == client else { return nil }
            head = c
            var had: Set<String> = []
            people = (c["people"]?.array ?? []).compactMap { p in
                let id = str(p, "id")
                return Clients.isName(id) && had.insert(id).inserted ? (id, p) : nil
            }
        }

        static func object(_ url: URL) -> JSONValue? {
            guard let d = try? Data(contentsOf: url), let t = String(data: d, encoding: .utf8), let v = try? JSONValue.parse(t), v.object != nil else { return nil }
            return v
        }
        /// (each line on its own, so one that is cut short or not text loses only itself)
        static func lines(_ url: URL) -> [JSONValue] {
            guard let d = try? Data(contentsOf: url) else { return [] }
            return d.split(separator: 10).compactMap { l in
                guard let t = String(data: Data(l), encoding: .utf8), let v = try? JSONValue.parse(t), v.object != nil else { return nil }
                return v
            }
        }
        func file(_ person: String, _ name: String) -> URL { dir.appendingPathComponent(person).appendingPathComponent(name) }
        func talk(_ person: String) -> [JSONValue] { Self.lines(file(person, "talk.jsonl")).filter { !str($0, "id").isEmpty } }
        func seen(_ person: String) -> String { str(Self.object(file(person, "seen.json")), "last") }
        func work() -> [JSONValue] { Self.lines(dir.appendingPathComponent("work.jsonl")).filter { !str($0, "id").isEmpty && ClientRequest.State(rawValue: str($0, "state")) != nil } }
        /// (a build counts in Builds, once, and not here too; one that isn't new there, as nobody asked for it, is a message like any other)
        func isUnread(_ x: JSONValue, _ seen: String) -> Bool {
            guard str(x, "from") == "them", after(str(x, "id"), seen) || x["late"]?.bool == true else { return false }
            return str(x, "kind") != "build" || x["build"]?["unasked"]?.bool == true
        }
        func buildOf(_ x: JSONValue) -> ClientTalkItem.Build? {
            guard str(x, "kind") == "build", let b = x["build"], b.object != nil else { return nil }
            var answers: [String: ClientBuildChange.State] = [:]
            for (id, v) in b["changes"]?.object ?? [] { answers[id] = v.string.flatMap { ClientBuildChange.State(rawValue: $0) } }
            return ClientTalkItem.Build(key: str(b, "key"), round: whole(b, "round") ?? 0, changes: whole(b, "changes") ?? answers.count, answers: answers,
                                        starting: b["starting"]?.bool == true, unasked: b["unasked"]?.bool == true)
        }
        func name(_ person: String) -> String { people.first { $0.id == person }.map { some($0.head, "name") ?? person } ?? person }

        /// the files that are inside this client's folder; a path that would lead out of it is left out
        func files(_ x: JSONValue) -> [ClientFile] {
            (x["files"]?.array ?? []).compactMap { f in
                let path = str(f, "path"), parts = path.components(separatedBy: "/")
                guard parts.count > 2, parts[0] == Clients.folder, parts[1] == id, !path.contains("\\"), !path.contains("\0"),
                      parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
                return ClientFile(name: some(f, "name") ?? parts[parts.count - 1], path: path)
            }
        }

        /// what each app said last, the latest seen first
        func devices(_ person: String) -> [(id: String, said: JSONValue)] {
            // (step by step: as one chain the Mac's compiler gives up on its types)
            let said: [(String, JSONValue)] = Self.object(file(person, "status.json"))?["devices"]?.object ?? []
            var all: [(id: String, said: JSONValue, at: Double)] = []
            for (id, v) in said where Clients.isName(id) && v.object != nil {
                let at: Double = max(ms(str(v, "seen")), ms(str(v, "statusAt")))
                all.append((id: id, said: v, at: at))
            }
            all.sort { a, b in a.at == b.at ? a.id < b.id : a.at > b.at }
            return all.map { d in (id: d.id, said: d.said) }
        }

        func client() -> Client {
            let devices = people.map { (person: $0.id, all: self.devices($0.id)) }
            let updates = self.updates(devices), about = self.about(updates.map(\.version))
            let look = head["look"], loop = head["loop"]
            let access = self.access()
            let work = self.work().compactMap { ClientRequest.State(rawValue: str($0, "state")) }
            let counts = ClientRequestCounts(ready: work.filter { $0 == .ready }.count, stuck: work.filter { $0 == .stuck }.count,
                                             open: work.filter { ![.shipped, .sent, .closed].contains($0) }.count)
            return Client(id: id, name: some(head, "name") ?? id, app: str(head, "app"), appName: str(head, "appName"),
                          look: ClientLook(main: some(look, "main"), second: some(look, "second")),
                          loop: ClientLoop(read: loop?["read"]?.bool != false, fix: ClientLoop.Fix(rawValue: str(loop, "fix")) ?? .ask),
                          people: zip(people, devices).map { p, d in person(p.id, p.head, d.all, updates, about, level(access[p.id])) }, updates: updates,
                          newestMac: newest(updates, .macos), newestWindows: newest(updates, .windows), requests: counts,
                          access: ClientAccess(client: id, head: head, access: Self.object(dir.appendingPathComponent("access.json")), came: Self.object(dir.appendingPathComponent("came.json")),
                                               features: Self.object(dir.appendingPathComponent("features.json"))),
                          board: board(devices, about), ready: ClientReady(Self.object(dir.appendingPathComponent("ready.json"))), about: about)
        }

        /// what each version is called: the ones sent, ready on the laptop, or in versions.json
        func about(_ sent: [String]) -> ClientVersions {
            let ready = Self.object(dir.appendingPathComponent("ready.json"))?["builds"]?.array ?? []
            return ClientVersions(file: Self.object(dir.appendingPathComponent("versions.json")), versions: sent + ready.map { str($0, "version") })
        }

        func board(_ devices: [(person: String, all: [(id: String, said: JSONValue)])], _ about: ClientVersions) -> ClientBoard? {
            guard let b = Self.object(dir.appendingPathComponent("board.json")) else { return nil }
            let beta = devices.filter { d in d.all.contains { $0.said["beta"]?.bool == true } }.map { $0.person }
            return ClientBoard(board: b, votes: Self.object(dir.appendingPathComponent("votes.json")), draft: try? String(contentsOf: dir.appendingPathComponent("news-draft.json"), encoding: .utf8),
                               work: self.work(), people: people.map { $0.id }, beta: beta, about: about)
        }

        func person(_ pid: String, _ p: JSONValue, _ devices: [(id: String, said: JSONValue)], _ updates: [ClientUpdate], _ about: ClientVersions,
                    _ level: ClientBuildLevel?) -> ClientPerson {
            let drafts = self.drafts(pid)
            let talk = self.talk(pid), seen = self.seen(pid)
            let last = talk.last { ClientTalkItem.From(rawValue: str($0, "from")) != nil }.map { x -> ClientLast in
                // (an answer about a build is a line for each thing said: on the one line of a row they need a stop between them)
                let words: String = str(x, "kind") == "build" ? str(x, "text").replacingOccurrences(of: "\n", with: ". ") : str(x, "text")
                return ClientLast(from: str(x, "from") == "me" ? .me : .them, at: str(x, "at"), kind: .init(rawValue: str(x, "kind")) ?? .message,
                           text: clip(words, 160), state: .init(rawValue: str(x, "state")), tryout: tryoutOf(x))
            }
            let computers = devices.map { d -> ClientComputer in
                let st = d.said, os = osOf(str(st, "os")), version = str(st, "version"), new = newest(updates, os, for: pid)
                let u = st["updateState"]
                return ClientComputer(id: d.id, os: os, osVersion: str(st, "osVersion"), version: version, seen: ms(str(st, "seen")) > 0 ? str(st, "seen") : str(st, "statusAt"),
                                      startMs: whole(st, "startMs"), errors: whole(st, "errors"),
                                      updateState: u?.object == nil ? nil : ClientUpdateState(state: .init(rawValue: str(u, "state")) ?? .other, version: str(u, "version"), why: some(u, "why")),
                                      newest: new, behind: new.map { !atLeast(version, $0.version) } ?? false, about: about)
            }
            return ClientPerson(id: pid, name: some(p, "name") ?? pid, role: str(p, "role"), added: str(p, "added"), off: p["off"]?.bool == true,
                                unread: talk.filter { isUnread($0, seen) }.count, last: last, computers: computers,
                                drafts: drafts.count, claudeDraft: drafts.contains { !$0.mine }, build: level, builds: buildCounts(pid, talk))
        }

        func atLeast(_ have: String, _ v: String) -> Bool { Clients.version(have) != nil && compareVersions(have, v) >= 0 }

        /// each update with who has it: that version or a newer one, on its system
        func updates(_ devices: [(person: String, all: [(id: String, said: JSONValue)])]) -> [ClientUpdate] {
            Self.lines(dir.appendingPathComponent("updates.jsonl")).filter { !str($0, "version").isEmpty }.map { u in
                let version = str(u, "version"), system = str(u, "os")
                let has = devices.flatMap { p in
                    p.all.compactMap { d -> ClientUpdate.Has? in
                        guard let os = osOf(str(d.said, "os")), os.rawValue == system, atLeast(str(d.said, "version"), version) else { return nil }
                        return ClientUpdate.Has(person: p.person, personName: name(p.person), computer: d.id, os: os)
                    }
                }
                return ClientUpdate(version: version, system: system, os: ClientOS(rawValue: system), title: str(u, "title"), note: str(u, "note"),
                                    people: (u["for"]?.array ?? []).compactMap(\.string), at: str(u, "at"), sentAt: some(u, "sentAt"), size: whole(u, "size"), sha256: some(u, "sha256"),
                                    byHand: str(u, "how") == "file", withdrawn: u["withdrawn"]?.bool == true,
                                    state: some(u, "state").map { ClientUpdate.State(rawValue: $0) ?? .other }, why: some(u, "why"), has: has)
            }
        }

        func talkItems(_ person: String) -> [ClientTalkItem] {
            let seen = self.seen(person)
            var into: [String: [ClientTalkItem.Request]] = [:]
            for w in work() {
                let ids = Set((w["items"]?.array ?? []).filter { str($0, "person") == person }.map { str($0, "id") })
                for i in ids { into[i, default: []].append(.init(id: str(w, "id"), title: str(w, "title"), state: .init(rawValue: str(w, "state")) ?? .asked)) }
            }
            return talk(person).compactMap { x in
                guard let from = ClientTalkItem.From(rawValue: str(x, "from")) else { return nil }
                let id = str(x, "id")
                return ClientTalkItem(id: id, from: from, at: str(x, "at"), kind: .init(rawValue: str(x, "kind")) ?? .message, text: str(x, "text"),
                                      screen: some(x, "screen"), part: some(x, "part"), version: some(x, "version"), files: files(x),
                                      state: .init(rawValue: str(x, "state")), why: some(x, "why"), unread: isUnread(x, seen), requests: from == .them ? into[id] ?? [] : [], tryout: tryoutOf(x), build: buildOf(x))
            }
        }

        /// what a talk's `tryout` line is about
        func tryoutOf(_ x: JSONValue) -> ClientTalkItem.Tryout? {
            guard str(x, "kind") == ClientTalkItem.Kind.tryout.rawValue else { return nil }
            let t = x["tryout"]
            return .init(id: str(t, "id"), title: str(t, "title"), work: some(t, "work"), say: .init(rawValue: str(t, "say")))
        }

        /// every draft that can be read, by its time, then its id, the oldest first
        func drafts(_ person: String) -> [ClientDraft] {
            let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: file(person, "drafts").path)) ?? []
            var ids: [String] = names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
            // `draft` is the old file beside the folder
            ids = ids.filter { Clients.isDraftId($0) } + [Clients.oldDraft]
            var out: [ClientDraft] = []
            for id in ids {
                let url = id == Clients.oldDraft ? file(person, "draft.json") : file(person, "drafts/\(id).json")
                guard let d = Self.object(url), let text = some(d, "text"), !text.allSatisfy(\.isWhitespace) else { continue }
                var draft = ClientDraft(id: id, text: text, why: str(d, "why"), by: str(d, "by"), at: str(d, "at"))
                if !draft.mine, let o = some(d, "original"), o != text { draft.original = o }
                out.append(draft)
            }
            out.sort { a, b in
                let (x, y) = (ms(a.at), ms(b.at))
                return x == y ? after(b.id, a.id) : x < y
            }
            return out
        }

        func requests(_ now: Date) -> [ClientRequest] {
            // Whether Claude can change this app is known only on the laptop, so the client's own setting decides what `asked` waits for.
            let alone = ClientLoop.Fix(rawValue: str(head["loop"], "fix")) == .auto
            var talks: [String: [JSONValue]] = [:]
            let work = self.work()
            let about = self.about(Self.lines(dir.appendingPathComponent("updates.jsonl")).map { str($0, "version") })
            let tries = work.contains { some($0["tryout"], "id") != nil }
            return work.map { w in
                let tryout = ClientTryout(w["tryout"], name: name, now: now)
                let state = ClientRequest.State(rawValue: str(w, "state")) ?? .asked
                let needsFix = w["needsFix"]?.bool == true, answered = w["answered"]?.bool == true, version = some(w, "version")
                let items = w["items"]?.array ?? []
                var askers: [ClientRequest.Asker] = [], words: [ClientRequest.Words] = []
                for i in items {
                    let p = str(i, "person")
                    if !p.isEmpty, !askers.contains(where: { $0.id == p }) { askers.append(.init(id: p, name: name(p))) }
                    guard Clients.isName(p) else { continue }
                    let talk = talks[p] ?? self.talk(p)
                    talks[p] = talk
                    guard let m = talk.first(where: { str($0, "id") == str(i, "id") }), !words.contains(where: { $0.person == p && $0.item == str(i, "id") }) else { continue }
                    // what they said of the try-out that is out stands with it, not a second time here
                    if let t = tryoutOf(m), t.id == tryout?.id { continue }
                    words.append(.init(person: p, name: name(p), item: str(m, "id"), at: str(m, "at"), text: str(m, "text"), screen: some(m, "screen"), part: some(m, "part"),
                                       version: some(m, "version"), files: files(m)))
                }
                let f = w["fix"]
                let fix = f?.object == nil ? nil : ClientRequest.Fix(title: str(f, "title"), summary: str(f, "summary"), reply: str(f, "reply"),
                                                                     files: (f?["files"]?.array ?? []).compactMap(\.string), checks: checkWords(f?["checks"]), step: some(f, "step"),
                                                                     commit: some(f, "commit"), asked: (f?["more"]?.array ?? []).compactMap { some($0, "text") })
                let group: ClientRequest.Group, status: String
                switch state {
                case .asked:
                    group = needsFix && alone ? .on : .look
                    status = !needsFix ? "Answer in the chat" : alone ? "In line" : "Waits for your go"
                case .ready, .stuck: group = .look; status = state.word
                case .working: group = .on; status = fix?.step ?? state.word
                case .queued, .shipping: group = .on; status = state.word
                case .sent: group = .done; status = version.map { "Went out in \(about.name($0))" } ?? state.word
                case .closed: group = .done; status = answered ? "Answered" : state.word
                case .shipped: group = .done; status = state.word
                }
                return ClientRequest(id: str(w, "id"), at: str(w, "at"), changedAt: some(w, "changedAt") ?? str(w, "at"), kind: .init(rawValue: str(w, "kind")) ?? .change, title: str(w, "title"),
                                     what: str(w, "what"), needsFix: needsFix, people: askers, words: words, state: state, why: some(w, "why"), answered: answered,
                                     version: version, fix: fix, tryout: tryout, canTry: tries && fix?.made == true, group: group, status: status, versionName: version.map(about.name))
            }
        }
    }
}
