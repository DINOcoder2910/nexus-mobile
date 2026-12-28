import Foundation

// The board of a client that has one (the Community): what people ask for and vote on, and his news to everyone (nexus docs/clients.md
// "The board, votes, news and beta updates", desktop/src/clients/asks.ts and Board.tsx for the order and the words).
//
// The laptop writes `clients/<client>/board.json` (a copy to read) and `votes.json`; whether someone wants beta updates is `beta` on
// their computers in `status.json`. This side writes ONE file, `news-draft.json` (`{title, text, why, by, at}`), and removes it. It
// goes to nobody from here: the laptop signs and sends it, by his press. A draft that is not the one he opened any more (Claude's
// newer one, one sent or put away on the laptop) is never written over: `saveNewsDraft` says so and the page asks him.

/// An ask on the board.
public struct ClientAsk: Equatable, Sendable, Identifiable {
    public enum State: String, Equatable, Sendable, CaseIterable {
        case asked, building, beta, live
        /// The laptop's `STATE_WORD`.
        public var word: String {
            switch self {
            case .asked: return "Asked for"
            case .building: return "Being built"
            case .beta: return "In beta"
            case .live: return "Done"
            }
        }
        public var tone: ClientTone {
            switch self {
            case .asked: return .plain
            case .building: return .claude
            case .beta, .live: return .good
            }
        }
    }
    public var id: String
    /// The request it belongs to ("" for none).
    public var work: String
    public var title: String
    public var text: String
    /// His line under it.
    public var note: String?
    public var at: String
    public var state: State
    /// The first version that has it, for `beta` and `live`.
    public var version: String?
    /// that version as he reads it
    public var versionName: String?
    public var votes: Int
    /// Usernames of those who show theirs, 3 at most.
    public var by: [String]
    /// The ids of the people who vote for it, for him alone.
    public var voters: [String]
    /// Put up or changed, and not at the G14 yet.
    public var waiting: Bool
    /// Why the G14 said no.
    public var why: String?
    public var date: Date? { Clients.date(at) }

    /// "12 votes"
    public var votesWords: String { ClientBoard.votes(votes) }
    /// "@mila, @tomas"
    public var names: String { by.map { "@" + $0 }.joined(separator: ", ") }
    /// On its request: "On the board, 12 votes".
    public var onBoard: String { "On the board, \(votesWords)" }

    /// The line under an open ask, `put` the day in words: "In the beta since version 1.4, @ines shows their name, put up Sat."
    public func about(put: String?) -> String {
        var parts: [String] = []
        if waiting { parts.append(state.word) }
        if let version { parts.append("\(state == .beta ? "In the beta" : "Out") since version \(versionName ?? ClientVersions.short(version))") }
        parts.append(by.isEmpty ? "Nobody shows their name on it" : "\(names) \(by.count == 1 ? "shows" : "show") their name")
        if let put { parts.append("put up \(put)") }
        return parts.joined(separator: ", ") + "."
    }
}

/// News of his that everyone reads.
public struct ClientNews: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var text: String
    public var at: String
    public var waiting: Bool
    public var why: String?
    public var date: Date? { Clients.date(at) }
}

/// The news that waits for him to send it from the laptop, one at a time.
public struct ClientNewsDraft: Equatable, Sendable {
    public static let titleMax = 120, textMax = 4000
    public var title: String
    public var text: String
    /// Why Claude wrote it ("" for none).
    public var why: String
    /// `me`, or a Claude's name.
    public var by: String
    public var at: String
    /// The file as it is, to tell later whether it is still this one.
    public var raw: String
    public var mine: Bool { by == "me" }

    init?(_ raw: String?) {
        guard let raw, let v = try? JSONValue.parse(raw), v.object != nil else { return nil }
        title = Clients.str(v, "title")
        text = Clients.str(v, "text")
        if (title + text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        why = Clients.str(v, "why")
        by = Clients.some(v, "by") ?? "Claude"
        at = Clients.str(v, "at")
        self.raw = raw
    }

    /// Words cut to the length the laptop takes, as he types.
    public static func cut(_ s: String, _ most: Int) -> String {
        s.unicodeScalars.count <= most ? s : String(String.UnicodeScalarView(s.unicodeScalars.prefix(most)))
    }
}

/// What came of keeping or removing the draft.
public enum ClientNewsChange: Equatable, Sendable {
    case change(ClientDraftChange)
    /// The file isn't the one he opened any more: nothing to write.
    case moved
    /// No words, or no such client.
    case nothing
}

public struct ClientBoard: Equatable, Sendable {
    /// The most wanted first, what is done last.
    public var asks: [ClientAsk]
    /// As the laptop has them, the newest first.
    public var news: [ClientNews]
    public var draft: ClientNewsDraft?
    /// The ids of the people who get beta updates.
    public var beta: [String]

    public static func votes(_ n: Int) -> String { "\(n) \(n == 1 ? "vote" : "votes")" }

    /// The overview's line: "4 asks, 33 votes, news ready to send".
    public var words: String {
        let all = asks.reduce(0) { $0 + $1.votes }
        let first = asks.isEmpty ? "Nothing on it yet" : "\(asks.count) \(asks.count == 1 ? "ask" : "asks"), \(Self.votes(all))"
        return draft == nil ? first : first + ", news ready to send"
    }

    /// The ask a request is on the board as.
    public func ask(of work: String) -> ClientAsk? { asks.first { !$0.work.isEmpty && $0.work == work } }
    /// What a person votes for, in the board's order.
    public func voted(by person: String) -> [ClientAsk] { asks.filter { $0.voters.contains(person) } }

    /// Nil where there is no board.json. `work`: the client's requests; `people`: its people's ids.
    init?(board: JSONValue?, votes: JSONValue?, draft: String?, work: [JSONValue], people: [String], beta: [String], about: ClientVersions = ClientVersions()) {
        guard let board else { return nil }
        self.draft = ClientNewsDraft(draft)
        self.beta = beta
        var asked: [String: [String]] = [:]
        for w in work { asked[Clients.str(w, "id")] = (w["items"]?.array ?? []).map { Clients.str($0, "person") } }
        var asks: [ClientAsk] = []
        for a in board["asks"]?.array ?? [] {
            let id = Clients.str(a, "id"), of = Clients.str(a, "work")
            guard !id.isEmpty else { continue }
            // whoever asked votes for it unless they took that back
            let said = votes?[id]
            let voters = people.filter { p in said?[p]?.bool ?? (asked[of] ?? []).contains(p) }
            asks.append(ClientAsk(id: id, work: of, title: Clients.str(a, "title"), text: Clients.str(a, "text"), note: Clients.some(a, "note"), at: Clients.str(a, "at"),
                                  state: ClientAsk.State(rawValue: Clients.str(a, "state")) ?? .asked, version: Clients.some(a, "version"), versionName: Clients.some(a, "version").map(about.name), votes: Clients.whole(a, "votes") ?? 0,
                                  by: (a["by"]?.array ?? []).compactMap(\.string), voters: voters, waiting: Clients.str(a, "how") == "waiting", why: Clients.some(a, "why")))
        }
        self.asks = asks.sorted { a, b in
            if (a.state == .live) != (b.state == .live) { return b.state == .live }
            if a.votes != b.votes { return a.votes > b.votes }
            return Clients.ms(a.at) > Clients.ms(b.at)
        }
        var news: [ClientNews] = []
        for n in board["news"]?.array ?? [] {
            let id = Clients.str(n, "id")
            guard !id.isEmpty else { continue }
            news.append(ClientNews(id: id, title: Clients.str(n, "title"), text: Clients.str(n, "text"), at: Clients.str(n, "at"), waiting: Clients.str(n, "how") == "waiting", why: Clients.some(n, "why")))
        }
        self.news = news
    }
}

extension Clients {
    /// The path of the waiting news in the data folder (nil: not a client's name).
    public static func newsDraftPath(of client: String) -> String? { isName(client) ? "\(folder)/\(client)/news-draft.json" : nil }

    /// His words as the waiting news. `was`: the draft he opened, as its file was (nil: there was none); any other there now is `moved`.
    /// Why Claude wrote it stays with it.
    public static func saveNewsDraft(title: String, text: String, was: String?, of client: String, in data: URL, now: Date = Date(), timeZone: TimeZone = .current) -> ClientNewsChange {
        let title = clip(title, ClientNewsDraft.titleMax), text = clip(text, ClientNewsDraft.textMax)
        guard !(title.isEmpty && text.isEmpty), let path = newsDraftPath(of: client) else { return .nothing }
        let there = newsDraft(path, data)
        guard there?.raw == was else { return .moved }
        let d = JSONValue.object([("title", .string(title)), ("text", .string(text)), ("why", .string(there?.why ?? "")), ("by", .string("me")), ("at", .string(stamp(now, timeZone)))])
        return .change(ClientDraftChange(id: path, write: ClientWrite(path: path, text: d.text + "\n"), back: there.map { ClientWrite(path: path, text: $0.raw) }))
    }

    /// The draft put away, when it is still the one he sees; `back` is what Undo writes.
    public static func dropNewsDraft(was: String, of client: String, in data: URL) -> ClientNewsChange {
        guard let path = newsDraftPath(of: client) else { return .nothing }
        guard newsDraft(path, data)?.raw == was else { return .moved }
        return .change(ClientDraftChange(id: path, remove: path, back: ClientWrite(path: path, text: was)))
    }

    /// Whether Undo may put a draft back: none has come in its place.
    public static func hasNewsDraft(of client: String, in data: URL) -> Bool { newsDraftPath(of: client).flatMap { newsDraft($0, data) } != nil }

    private static func newsDraft(_ path: String, _ data: URL) -> ClientNewsDraft? {
        ClientNewsDraft(try? String(contentsOf: data.appendingPathComponent(path), encoding: .utf8))
    }
}
