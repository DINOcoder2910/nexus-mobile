import Foundation
import NexusCore

/// His presses from this device on a client's codes and people, on what goes to them and on what Claude made for them (nexus docs/access.md, "A press on the iPad"): the pairing with the laptop,
/// what he asked it for and what it said. The laptop does each one; here it is signed, sealed and written into `clients/_press/`.
@MainActor
@Observable
final class ClientPresses {
    static let shared = ClientPresses()

    struct Pairing: Codable, Equatable {
        enum State: String, Codable { case asked, paired, removed }
        var laptop: ClientPress.Laptop
        var device: String
        /// what the Secure Enclave opens again (PressKey)
        var key: Data
        var at: Date
        var state = State.asked
    }
    /// What a link or a code made here is, to copy. The laptop has its own; no other place does.
    struct Made: Codable, Equatable {
        var token: String
        var code: String
    }

    private(set) var pairing: Pairing?
    private(set) var all: [ClientPressed] = []
    /// he is being asked for his face
    private(set) var busy = false
    private var codes: [String: Made] = [:]
    /// the keychain was read; until then nothing is known, and nothing may be written over it
    @ObservationIgnored private var known = false
    private static let key = "client-presses"

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let had = try? JSONDecoder().decode([ClientPressed].self, from: d) { all = had }
        open()
    }

    private func open() {
        guard !known else { return }
        do {
            pairing = try PressVault.get(.pairing, Pairing.self)
            codes = try PressVault.get(.codes, [String: Made].self) ?? [:]
            known = true
        } catch {}
    }

    var paired: Bool { pairing?.state == .paired }

    func made(_ invite: String) -> Made? { codes[invite] }

    /// The press that something has to wait for, if there is one: an invitation's or a person's.
    func holding(_ about: String, _ client: String, _ a: ClientAccess) -> ClientPressed? {
        all.first { $0.client == client && $0.about == about && $0.holds(a) }
    }
    /// New links and codes that aren't in the laptop's file yet, the newest first.
    func new(_ client: String, _ a: ClientAccess, for person: String? = nil) -> [ClientPressed] {
        all.filter { $0.client == client && $0.kind == .invite && (person == nil || $0.person == person) && $0.holds(a) }
    }
    /// What the laptop said no to, or never answered, until he has read it: on invitations and access.
    func failed(_ client: String) -> [ClientPressed] { all.filter { $0.client == client && $0.kind.isAccess && Self.no($0) && !$0.read } }
    /// The same for the others, each on its own page.
    func failed(_ client: String, _ kinds: Set<ClientPressed.Kind>) -> [ClientPressed] { all.filter { $0.client == client && kinds.contains($0.kind) && Self.no($0) && !$0.read } }
    /// The press a request, a version or a post has to wait for.
    func holding(_ kinds: Set<ClientPressed.Kind>, _ about: String, _ c: Client, request: ClientRequest? = nil) -> ClientPressed? {
        all.first { $0.client == c.id && kinds.contains($0.kind) && $0.about == about && $0.holds(c, request: request) }
    }
    /// His last words for a thing when the laptop said no to them: what its sheet opens with the next time.
    func refused(_ kind: ClientPressed.Kind, _ about: String, _ client: String) -> ClientPressed? {
        all.first { $0.client == client && $0.kind == kind && $0.about == about && $0.text != nil }.flatMap { Self.no($0) ? $0 : nil }
    }
    private static func no(_ p: ClientPressed) -> Bool { p.state == .refused || p.state == .late }

    // MARK: pairing

    func pair(_ text: String, _ store: NexusStore) async throws {
        open()
        guard known else { throw ClientPress.Failure("Unlock this \(Device.name), then try again.") }
        let scan = try ClientPress.scan(text)
        let key = try PressKey.make()
        let now = Date()
        let p = Pairing(laptop: scan.laptop, device: ClientPress.device(key.pub), key: key.kept, at: now)
        try PressVault.set(.pairing, p)
        pairing = p
        let name = UserDefaults.standard.string(forKey: "sync.deviceName") ?? Device.name
        do {
            try await ClientsLibrary.shared.write(ClientPress.pair(scan, key: key.pub, name: name, phone: Device.isPhone, now: now), store)
        } catch {
            forget()
            throw error
        }
        #if targetEnvironment(simulator)
        PressStandIn.paired(p.device, store)
        #endif
    }

    /// This device can ask for nothing any more. (The laptop still lists it until he removes it there.)
    func forget() {
        PressVault.remove(.pairing)
        pairing = nil
    }

    // MARK: a press

    /// Asks the laptop for `act`, once he has shown it is him. false: he put the question away. `words`: what it is, as the question and
    /// the list say it; `gets`: what a new invitation gives, for its row; `seen`: what was there when he pressed (`ClientPressed.seen`).
    @discardableResult
    func press(_ act: ClientPress.Act, _ words: String, gets: String? = nil, seen: [String]? = nil, client: String, _ store: NexusStore) async throws -> Bool {
        guard !busy else { return false }
        guard let p = pairing, p.state == .paired else { throw ClientPress.Failure("Pair this \(Device.name) with your laptop first.") }
        if let why = store.snapshot.readOnlyReason { throw ClientPress.Failure(why) }
        busy = true
        defer { busy = false }
        let now = Date()
        let ask = ClientPress.Ask(act, client: client, laptop: p.laptop, device: p.device, now: now)
        let file: ClientWrite
        do { file = try ask.sealed(await PressKey.sign(ask.toSign, with: p.key, reason: words)) } catch is PressKey.Cancelled { return false }
        // the code first: one he can't read again is no use to anyone
        if case .invite(let i) = act { try keep { $0[i.id] = Made(token: i.token, code: i.code) } }
        all.insert(ClientPressed(ask, act, client: client, words: words, gets: gets, seen: seen, now: now), at: 0)
        save()
        do {
            try await ClientsLibrary.shared.write(file, store)
        } catch {
            all.removeAll { $0.id == ask.id }
            save()
            if case .invite(let i) = act { try? keep { $0[i.id] = nil } }
            throw error
        }
        #if targetEnvironment(simulator)
        PressStandIn.asked(ask.id, act, client, store)
        #endif
        return true
    }

    /// `press` from a button on a page: what went wrong is said at the foot.
    func ask(_ act: ClientPress.Act, _ words: String, seen: [String], client: String, _ store: NexusStore) async -> Bool {
        do {
            return try await press(act, words, seen: seen, client: client, store)
        } catch {
            store.toast = .init(message: error.localizedDescription)
            return false
        }
    }

    func markRead(_ id: String) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].read = true
        // a code that never came to be is no code
        if all[i].kind == .invite { try? keep { $0[all[i].about] = nil } }
        save()
    }

    // MARK: what the laptop said

    /// Reads the laptop's answers in the folder: after every read of the clients' files.
    func look(_ data: URL) async {
        open()
        guard let p = pairing else { return }
        let wait = all.filter { $0.state == .waiting || $0.state == .late }.map(\.id)
        let got = await Task.detached(priority: .userInitiated) {
            var out: [String: ClientPress.Answer] = [:]
            for id in wait + [p.device] { out[id] = ClientPress.answer(in: data, from: p.laptop, to: id) }
            return out
        }.value
        let now = Date()
        // (paired anew in the meantime: that was another laptop's or another key's)
        guard pairing?.device == p.device else { return }
        if let a = got[p.device], pairing?.state != .removed {
            let state: Pairing.State = a.state == .removed ? .removed : .paired
            if state != pairing?.state {
                pairing?.state = state
                if let new = pairing { try? PressVault.set(.pairing, new) }
            }
        }
        let next = all.map { x in x.taking(got[x.id], now: now) }.filter { x in
            x.state == .waiting || !x.read && x.state != .done || now.timeIntervalSince(x.answered ?? x.at) < 30 * 86_400
        }
        guard next != all else { return }
        for x in next where x.state == .refused && x.kind == .invite && codes[x.about] != nil { try? keep { $0[x.about] = nil } }
        all = next
        save()
    }

    private func keep(_ change: (inout [String: Made]) -> Void) throws {
        guard known else { throw ClientPress.Failure("Unlock this \(Device.name), then try again.") }
        var next = codes
        change(&next)
        try PressVault.set(.codes, next)
        codes = next
    }

    private func save() {
        if let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    #if targetEnvironment(simulator)
    /// A test starts with nothing paired, asked or made.
    func reset() {
        PressVault.remove(.pairing)
        PressVault.remove(.codes)
        (pairing, all, codes, known) = (nil, [], [:], true)
        save()
    }
    #endif
}
