import Foundation
import NexusCore

/// A page of Clients: a client's overview, a person's talk, what a client asked for (one of them opened), who can come in and what each gets,
/// its updates, its board, the map of its app, what its co-developers built (`person`: only theirs; `open`: a feature's id or a build's key).
enum ClientPage: Hashable, Identifiable {
    case overview(client: String)
    case person(client: String, person: String)
    case requests(client: String, open: String?)
    case access(client: String)
    case updates(client: String)
    /// what people ask for and vote on, or his news to them
    case board(client: String, news: Bool)
    /// what each screen of its app is for
    case map(client: String)
    case builds(client: String, person: String?, open: String?)
    /// how it is going for everyone on it (the Community)
    case going(client: String)

    var id: Self { self }

    var client: String {
        switch self {
        case .overview(let c), .person(let c, _), .requests(let c, _), .access(let c), .updates(let c), .board(let c, _), .map(let c), .builds(let c, _, _), .going(let c): return c
        }
    }
}

/// A message in someone's chat, by its id in the talk's file (ClientTalkItem).
struct ClientChatJump: Equatable, Sendable {
    var client: String
    var person: String
    var message: String
}

/// What an app's page and its side say besides what the list knows.
struct ClientAppFacts: Equatable, Sendable {
    var asks: [ClientRequest] = []
    /// "6 screens, 2 shared parts", when the laptop has made a map
    var map: String?
    /// what its project is for (ClientProject)
    var goal: String?
}

/// The clients in the data folder, as the laptop writes them (`clients/`, NexusCore `Clients`), read once for the sidebar's count, Go, Home
/// and the place itself, and again when a sync brings something in. The app writes `seen.json`, a build's `read.json`, the files
/// under `drafts/` and the news that waits (`news-draft.json`) there, and what a paired device asks the laptop for (ClientPresses); what goes to a client goes from the laptop.
@MainActor
@Observable
final class ClientsLibrary {
    static let shared = ClientsLibrary()

    /// nil: not read yet
    private(set) var list: ClientList?
    private(set) var problem: String?
    /// goes up with every read, so an open page reads its own files again
    private(set) var version = 0
    /// a page asked for from outside the place (a notice, Home)
    var ask: ClientPage?
    /// a message to open a chat at (find): the chat's page goes there once, marks it and takes this away
    var jump: ClientChatJump?
    /// what he is typing, in each draft and in a new reply, kept on this device until it is saved: a sync or another page never loses it
    private var typing: [String: String] = [:]

    /// what an open app's page says besides the list, by client: kept, so coming back to it shows at once
    private(set) var apps: [String: ClientAppFacts] = [:]

    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var round = 0
    private static let typingKey = "clients-typing"

    private init() {
        typing = UserDefaults.standard.dictionary(forKey: Self.typingKey) as? [String: String] ?? [:]
        for name in [NexusStore.readAgain, NexusStore.wrote] {
            // the store's own read tells nothing here: it reads the planner's files, not these
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { n in
                let touched = n.userInfo?["touched"] as? [String] ?? []
                guard touched.contains(where: { $0.hasPrefix(Clients.folder + "/") }) else { return }
                Task { @MainActor in await ClientsLibrary.shared.load() }
            }
        }
    }

    var clients: [Client] { list?.clients ?? [] }
    var badge: Int? { list.flatMap { $0.badge > 0 ? $0.badge : nil } }

    func load(_ at: URL? = nil) async {
        if let at { folder = at }
        guard let data = folder else { return }
        round += 1
        let mine = round
        let got = await Task.detached(priority: .userInitiated) { Self.read(data) }.value
        // a later read has begun: that one's answer counts
        guard mine == round else { return }
        problem = got.problem
        if got.problem == nil { list = got.list }
        version += 1
        await ClientPresses.shared.look(data)
    }

    private nonisolated static func read(_ data: URL) -> (list: ClientList, problem: String?) {
        let dir = data.appendingPathComponent(Clients.folder, isDirectory: true)
        // no clients yet
        guard FileManager.default.fileExists(atPath: dir.path) else { return (ClientList(), nil) }
        do { _ = try FileManager.default.contentsOfDirectory(atPath: dir.path) } catch { return (ClientList(), error.localizedDescription) }
        return (Clients.all(in: data), nil)
    }

    /// Reads what an app's page needs: its open requests, its map and its project's goal.
    func loadApp(_ id: String, _ store: NexusStore) async {
        guard let c = list?[id] else { return }
        let data = store.folder, project = ClientProject.of(c, in: store.snapshot)?.folder
        let got = await Task.detached(priority: .userInitiated) {
            ClientAppFacts(asks: Clients.requests(of: id, in: data)?.openFirst ?? [],
                           map: Clients.map(of: id, in: data)?.words, goal: project.flatMap { DataFolder.text(data, $0 + "/workstream.yaml") }.flatMap { Projects.standing($0).goal })
        }.value
        if !Task.isCancelled, apps[id] != got { apps[id] = got }
    }

    // MARK: what he is typing

    /// His unsaved words in a draft, or in a new reply (no draft).
    func typed(_ client: String, _ person: String, _ draft: String? = nil) -> String? { typing[Self.key(client, person, draft)] }

    func setTyped(_ text: String?, _ client: String, _ person: String, _ draft: String? = nil) {
        let key = Self.key(client, person, draft)
        guard typing[key] != text else { return }
        typing[key] = text
        UserDefaults.standard.set(typing, forKey: Self.typingKey)
    }

    private static func key(_ client: String, _ person: String, _ draft: String?) -> String {
        client + "/" + person + (draft.map { "/" + $0 } ?? "")
    }

    /// His words from a draft that is gone, put in the reply box under what is there already.
    func moveToReply(_ text: String, _ client: String, _ person: String) {
        let there = typed(client, person) ?? ""
        setTyped(there.isEmpty ? text : there + "\n\n" + text, client, person)
    }

    /// Unsaved words in a draft that is gone (sent or put away on the laptop) move to the reply box where he had changed them; one that
    /// only can't be read just now keeps them. `had`: this page's drafts
    /// before, `now`: after.
    func forgetGone(_ client: String, _ person: String, _ data: URL, had: [ClientDraft], now: [ClientDraft]) {
        let start = client + "/" + person + "/"
        for key in typing.keys where key.hasPrefix(start) {
            let id = String(key.dropFirst(start.count))
            if let path = Clients.draftPath(id, for: person, of: client), FileManager.default.fileExists(atPath: data.appendingPathComponent(path).path) { continue }
            // (one just saved under a new id holds the same words)
            if let text = typing[key], !text.isEmpty, let d = had.first(where: { $0.id == id }), text != d.text, !now.contains(where: { $0.text == text }) {
                moveToReply(text, client, person)
            }
            setTyped(nil, client, person, id)
        }
    }

    /// News he is writing for a client's board, and the draft it began from as its file was (nil: there was none).
    struct NewsTyped: Equatable {
        var title: String
        var text: String
        var was: String?
    }
    /// (no person's id has a colon)
    private static let news = ":news"

    func newsTyped(_ client: String) -> NewsTyped? {
        guard let title = typed(client, Self.news, "title"), let text = typed(client, Self.news, "text") else { return nil }
        return NewsTyped(title: title, text: text, was: typed(client, Self.news, "was"))
    }

    func setNewsTyped(_ n: NewsTyped?, _ client: String) {
        setTyped(n?.title, client, Self.news, "title")
        setTyped(n?.text, client, Self.news, "text")
        setTyped(n?.was, client, Self.news, "was")
    }

    // MARK: the files it writes

    func write(_ w: ClientWrite, _ store: NexusStore) async throws {
        let data = store.folder
        _ = try await Task.detached(priority: .userInitiated) {
            try SharedBackend.shared.call("writeText", [("path", .string(w.path)), ("text", .string(w.text))], folder: data)
        }.value
        store.didWrite(touched: [w.path])
        await load(data)
    }

    func markRead(_ client: String, _ person: String, _ store: NexusStore) async {
        guard store.snapshot.readOnlyReason == nil else { return }
        let data = store.folder
        let w = await Task.detached(priority: .userInitiated) { Clients.markRead(person, of: client, in: data) }.value
        // not told: it only means the count stays until the next time
        if let w { try? await write(w, store) }
    }

    /// He has looked at these builds: a `read.json` beside each that isn't marked yet, then one read of the whole.
    func markBuildsRead(_ builds: [ClientBuild], _ store: NexusStore) async throws {
        guard store.snapshot.readOnlyReason == nil, !builds.isEmpty else { return }
        let data = store.folder
        let (paths, failed) = await Task.detached(priority: .userInitiated) { () -> ([String], Error?) in
            var out: [String] = []
            for b in builds {
                guard let w = Clients.markBuildRead(b, in: data) else { continue }
                do {
                    _ = try SharedBackend.shared.call("writeText", [("path", .string(w.path)), ("text", .string(w.text))], folder: data)
                    out.append(w.path)
                } catch { return (out, error) }
            }
            return (out, nil)
        }.value
        if !paths.isEmpty {
            store.didWrite(touched: paths)
            await load(data)
        }
        if let failed { throw failed }
    }

    /// A change to a draft: its new file first, then the old one goes.
    func change(_ c: ClientDraftChange, _ store: NexusStore) async throws {
        if let w = c.write { try await write(w, store) }
        guard let path = c.remove else { return }
        try FileManager.default.removeItem(at: store.folder.appendingPathComponent(path))
        SharedBackend.shared.changed([path])
        store.didWrite(touched: [path])
        await load(store.folder)
    }
}
