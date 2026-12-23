import Foundation
import NexusCore

/// A page of Clients: a person's talk, what a client asked for (one of them opened), its updates.
enum ClientPage: Hashable, Identifiable {
    case person(client: String, person: String)
    case requests(client: String, open: String?)
    case updates(client: String)

    var id: Self { self }

    var client: String {
        switch self {
        case .person(let c, _), .requests(let c, _), .updates(let c): return c
        }
    }
}

/// The clients in the data folder, as the laptop writes them (`clients/`, NexusCore `Clients`), read once for the sidebar's count, Go, Home
/// and the place itself, and again when a sync brings something in. The app writes two files there, `seen.json` and `draft.json`; what
/// goes to a client goes from the laptop.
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
    /// what he is typing to each person, kept on this device until it is kept as a draft: a sync or another page never loses it
    private var typing: [String: String] = [:]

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
    }

    private nonisolated static func read(_ data: URL) -> (list: ClientList, problem: String?) {
        let dir = data.appendingPathComponent(Clients.folder, isDirectory: true)
        // no clients yet
        guard FileManager.default.fileExists(atPath: dir.path) else { return (ClientList(), nil) }
        do { _ = try FileManager.default.contentsOfDirectory(atPath: dir.path) } catch { return (ClientList(), error.localizedDescription) }
        return (Clients.all(in: data), nil)
    }

    // MARK: what he is typing

    func typed(_ client: String, _ person: String) -> String? { typing[client + "/" + person] }

    func setTyped(_ text: String?, _ client: String, _ person: String) {
        typing[client + "/" + person] = text
        UserDefaults.standard.set(typing, forKey: Self.typingKey)
    }

    // MARK: the two files it writes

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

    /// Not now: the draft goes. Answers the file as it was, for Undo.
    func throwAway(_ client: String, _ person: String, _ store: NexusStore) async throws -> ClientWrite? {
        guard let path = Clients.draftPath(person, of: client) else { return nil }
        let url = store.folder.appendingPathComponent(path)
        let was = try FolderAccess.read(url)
        try FileManager.default.removeItem(at: url)
        SharedBackend.shared.changed([path])
        store.didWrite(touched: [path])
        await load(store.folder)
        return ClientWrite(path: path, text: was)
    }
}
