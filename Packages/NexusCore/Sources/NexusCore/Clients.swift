import Foundation

// Clients: the apps he builds for other people, read from the files the laptop writes in the data folder (`clients/<client>/`; nexus
// docs/clients.md "In the data folder" and "Claude's loop on what they ask"). The laptop's rules are the truth: its `clientsList`,
// `clientPerson` (desktop/backend/src/clients.rs) and `clientWork` (clients/work.rs, Requests.tsx). Fixtures/shared/clients.json holds
// what both must answer.
//
// THE RULE HERE: nothing in this file, or built on it, sends anything to a client. The laptop alone holds the keys, sends, and writes
// `talk.jsonl`, `updates.jsonl`, `work.jsonl`, `status.json` and `client.json`; the iPad and iPhone never write those. They write two
// small files, each given back here as a path and its text for the app to put through its own backend: `<person>/seen.json` (he has
// read up to here) and `<person>/draft.json` (a reply he wrote, `by: "me"`, for him to send from the laptop).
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
    /// Unread messages, fixes ready to look at and fixes that are stuck, over all clients.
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
    public var unread: Int { people.reduce(0) { $0 + $1.unread } }
    public var badge: Int { unread + requests.ready + requests.stuck }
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
    public var hasDraft: Bool
}

/// The last thing said, either way, for a row in the list.
public struct ClientLast: Equatable, Sendable {
    public var from: ClientTalkItem.From
    public var at: String
    public var kind: ClientTalkItem.Kind
    /// 160 characters at most.
    public var text: String
    public var state: ClientTalkItem.Sending?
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
    public var seenDate: Date? { Clients.date(seen) }
    /// Its last try at an update that is newer than what it has went wrong.
    public var installFailed: Bool { ahead && updateState?.state == .failed }
    var ahead: Bool { updateState.map { !$0.version.isEmpty && Clients.compareVersions($0.version, version) > 0 } ?? false }

    /// Where it stands with its updates, in one line, in the laptop's words (`updateWords`).
    public var updateWords: ClientUpdateWords {
        if ahead, let u = updateState {
            switch u.state {
            case .failed: return ClientUpdateWords(text: "Couldn't install \(u.version)", tone: .warn, why: u.why)
            case .downloading: return ClientUpdateWords(text: "Downloading \(u.version)", tone: .plain)
            case .downloaded: return ClientUpdateWords(text: "Has \(version), \(u.version) is ready to install", tone: .plain)
            case .installed: return ClientUpdateWords(text: "\(u.version) is ready, it opens next time", tone: .plain)
            case .offered, .other: break
            }
        }
        guard let n = newest else { return ClientUpdateWords(text: "Has \(version)", tone: .plain) }
        if behind {
            let offered = ahead && updateState?.state == .offered
            return ClientUpdateWords(text: "Has \(version), \(n.version) \(offered ? "is offered" : "is waiting for it")", tone: .plain)
        }
        return ClientUpdateWords(text: "Has \(version), the newest", tone: .good)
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
    /// Feedback is about a place in their app; anything else is read as a message.
    public enum Kind: String, Equatable, Sendable { case message, feedback }
    /// Where a message of his stands: waiting to go, sent, or on their computer.
    public enum Sending: String, Equatable, Sendable { case waiting, sent, got }
    /// A request it went into.
    public struct Request: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var state: ClientRequest.State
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
    public var date: Date? { Clients.date(at) }
    /// "Orders › Total", where in their app it is about.
    public var place: String? { let p = [screen, part].compactMap { $0 }; return p.isEmpty ? nil : p.joined(separator: " › ") }
}

/// A reply that waits for him to send it from the laptop.
public struct ClientDraft: Equatable, Sendable {
    public var text: String
    public var why: String
    /// `me` (he wrote it), `loop` (Claude's, replaced by a newer one), or another Claude's name.
    public var by: String
    public var at: String
    public var mine: Bool { by == "me" }
}

/// One person's page.
public struct ClientPersonPage: Equatable, Sendable {
    public var client: Client
    public var person: ClientPerson
    /// As the file has them, oldest first.
    public var talk: [ClientTalkItem]
    public var draft: ClientDraft?
    /// The updates for them, with their computers that have each.
    public var updates: [ClientUpdate]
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
        /// There is a change made that can be tried and shipped.
        public var made: Bool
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
    public var group: Group
    /// Where it stands, as its row says it (the laptop's `standing`).
    public var status: String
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

// MARK: - reading and the two writes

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
        return ClientPersonPage(client: c, person: p, talk: f.talkItems(person), draft: f.draft(person), updates: updates)
    }

    /// What a client's people asked for (nil: no such client).
    public static func requests(of client: String, in data: URL) -> ClientRequests? {
        guard let f = Folder(data: data, client: client) else { return nil }
        // the newest change first, then by where each stands
        let rows = f.requests().sorted { a, b in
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

    /// A reply he wrote, kept for him to send from the laptop: the `draft.json` to write. Nil when there are no words in it (throw the
    /// draft away instead, `draftPath`) or an id is not one.
    public static func keepDraft(_ text: String, for person: String, of client: String, now: Date = Date(), timeZone: TimeZone = .current) -> ClientWrite? {
        let text = clip(text, draftMax)
        guard !text.isEmpty, let path = draftPath(person, of: client) else { return nil }
        let d = JSONValue.object([("text", .string(text)), ("why", .string("")), ("by", .string("me")), ("at", .string(stamp(now, timeZone)))])
        return ClientWrite(path: path, text: d.text + "\n")
    }

    /// Where a person's draft is: removing that file throws it away.
    public static func draftPath(_ person: String, of client: String) -> String? {
        isName(client) && isName(person) ? "\(folder)/\(client)/\(person)/draft.json" : nil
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
    private struct Folder {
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
        func isUnread(_ x: JSONValue, _ seen: String) -> Bool { str(x, "from") == "them" && (after(str(x, "id"), seen) || x["late"]?.bool == true) }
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
            let updates = self.updates(devices)
            let look = head["look"], loop = head["loop"]
            let work = self.work().compactMap { ClientRequest.State(rawValue: str($0, "state")) }
            let counts = ClientRequestCounts(ready: work.filter { $0 == .ready }.count, stuck: work.filter { $0 == .stuck }.count,
                                             open: work.filter { ![.shipped, .sent, .closed].contains($0) }.count)
            return Client(id: id, name: some(head, "name") ?? id, app: str(head, "app"), appName: str(head, "appName"),
                          look: ClientLook(main: some(look, "main"), second: some(look, "second")),
                          loop: ClientLoop(read: loop?["read"]?.bool != false, fix: ClientLoop.Fix(rawValue: str(loop, "fix")) ?? .ask),
                          people: zip(people, devices).map { p, d in person(p.id, p.head, d.all, updates) }, updates: updates,
                          newestMac: newest(updates, .macos), newestWindows: newest(updates, .windows), requests: counts)
        }

        func person(_ pid: String, _ p: JSONValue, _ devices: [(id: String, said: JSONValue)], _ updates: [ClientUpdate]) -> ClientPerson {
            let talk = self.talk(pid), seen = self.seen(pid)
            let last = talk.last { ClientTalkItem.From(rawValue: str($0, "from")) != nil }.map { x in
                ClientLast(from: str(x, "from") == "me" ? .me : .them, at: str(x, "at"), kind: .init(rawValue: str(x, "kind")) ?? .message,
                           text: clip(str(x, "text"), 160), state: .init(rawValue: str(x, "state")))
            }
            let computers = devices.map { d -> ClientComputer in
                let st = d.said, os = osOf(str(st, "os")), version = str(st, "version"), new = newest(updates, os, for: pid)
                let u = st["updateState"]
                return ClientComputer(id: d.id, os: os, osVersion: str(st, "osVersion"), version: version, seen: ms(str(st, "seen")) > 0 ? str(st, "seen") : str(st, "statusAt"),
                                      startMs: whole(st, "startMs"), errors: whole(st, "errors"),
                                      updateState: u?.object == nil ? nil : ClientUpdateState(state: .init(rawValue: str(u, "state")) ?? .other, version: str(u, "version"), why: some(u, "why")),
                                      newest: new, behind: new.map { !atLeast(version, $0.version) } ?? false)
            }
            return ClientPerson(id: pid, name: some(p, "name") ?? pid, role: str(p, "role"), added: str(p, "added"), off: p["off"]?.bool == true,
                                unread: talk.filter { isUnread($0, seen) }.count, last: last, computers: computers,
                                hasDraft: FileManager.default.fileExists(atPath: file(pid, "draft.json").path))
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
                                    people: (u["for"]?.array ?? []).compactMap(\.string), at: str(u, "at"), sentAt: some(u, "sentAt"), size: whole(u, "size"),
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
                                      state: .init(rawValue: str(x, "state")), why: some(x, "why"), unread: isUnread(x, seen), requests: from == .them ? into[id] ?? [] : [])
            }
        }

        func draft(_ person: String) -> ClientDraft? {
            guard let d = Self.object(file(person, "draft.json")), let text = some(d, "text") else { return nil }
            return ClientDraft(text: text, why: str(d, "why"), by: str(d, "by"), at: str(d, "at"))
        }

        func requests() -> [ClientRequest] {
            // Whether Claude can change this app is known only on the laptop, so the client's own setting decides what `asked` waits for.
            let alone = ClientLoop.Fix(rawValue: str(head["loop"], "fix")) == .auto
            var talks: [String: [JSONValue]] = [:]
            return work().map { w in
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
                    words.append(.init(person: p, name: name(p), item: str(m, "id"), at: str(m, "at"), text: str(m, "text"), screen: some(m, "screen"), part: some(m, "part"),
                                       version: some(m, "version"), files: files(m)))
                }
                let f = w["fix"]
                let fix = f?.object == nil ? nil : ClientRequest.Fix(title: str(f, "title"), summary: str(f, "summary"), reply: str(f, "reply"),
                                                                     files: (f?["files"]?.array ?? []).compactMap(\.string), checks: checkWords(f?["checks"]), step: some(f, "step"),
                                                                     made: some(f, "commit") != nil, asked: (f?["more"]?.array ?? []).compactMap { some($0, "text") })
                let group: ClientRequest.Group, status: String
                switch state {
                case .asked:
                    group = needsFix && alone ? .on : .look
                    status = !needsFix ? "Answer in the chat" : alone ? "In line" : "Waits for your go"
                case .ready, .stuck: group = .look; status = state.word
                case .working: group = .on; status = fix?.step ?? state.word
                case .queued, .shipping: group = .on; status = state.word
                case .sent: group = .done; status = version.map { "Went out in \($0)" } ?? state.word
                case .closed: group = .done; status = answered ? "Answered" : state.word
                case .shipped: group = .done; status = state.word
                }
                return ClientRequest(id: str(w, "id"), at: str(w, "at"), changedAt: some(w, "changedAt") ?? str(w, "at"), kind: .init(rawValue: str(w, "kind")) ?? .change, title: str(w, "title"),
                                     what: str(w, "what"), needsFix: needsFix, people: askers, words: words, state: state, why: some(w, "why"), answered: answered,
                                     version: version, fix: fix, group: group, status: status)
            }
        }
    }
}
