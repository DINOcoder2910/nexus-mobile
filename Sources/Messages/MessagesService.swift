import Foundation
import NexusCore
import UIKit

/// Nexus Messages on the iPad and iPhone (the laptop's docs/messages.md): end-to-end encrypted chats with friends on Nexus, through
/// the relay on the G14 (`https://<G14>:8443/chat/v1/…`). This device has its own X25519 key (in the Keychain with its token); every
/// message is sealed here (NexusCore MsgCrypto) for each reader device and opened here; the relay only passes sealed messages on.
/// History stays on this device (Application Support/messages), never in the data folder. `-NexusTestMessages` talks to a pretend
/// relay in the app instead (MsgRelayFake), with one friend on it, Kyra, who answers.
@MainActor
@Observable
final class MessagesService {
    static let shared = MessagesService()
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestMessages")
    static let keychain = "app.nexus.mobile.messages"

    struct Device: Equatable { var id: String; var name: String; var pub: String }
    struct Person: Identifiable, Equatable { var id: String; var name: String; var admin: Bool; var devices: [Device] }
    struct Conv: Identifiable, Equatable { var id: String; var kind: String; var members: [String]; var admins: [String]; var at: Double }
    struct Account: Codable { var server: String; var account: String; var device: String; var token: String; var secret: String; var admin: Bool }
    struct Row: Identifiable, Equatable { var id: String; var title: String; var kind: String; var last: String; var at: Double; var unread: Int; var muted = false; var status: String?; var archived = false; var marked = false; var top = false
        var mentioned = false
    }
    struct Failure: Error {
        var words: String
        /// what the relay answered with; 0: it wasn't reached
        var status: Int = 0
        /// all it said (a shared design's page reads more than the words)
        var body: Data?
        init(words: String, status: Int = 0, body: Data? = nil) {
            self.words = words
            self.status = status
            self.body = body
        }
    }

    private(set) var account: Account?
    private(set) var people: [Person] = []
    private(set) var convs: [Conv] = []
    /// bumped on every change, so the screens look again
    private(set) var version = 0
    private(set) var problem: String?
    /// (conversation, person) -> when they last typed
    private(set) var typing: [String: [String: Date]] = [:]
    private var history: [String: [JSONValue]] = [:]
    /// friends studying now (their eph `studying`, by person; StudyFold, Sources/Messages/StudyFriends.swift)
    private(set) var studying: [String: StudyFold.Live] = [:]
    private var reads: [String: Double] = [:]
    /// chats muted on this device (muted.json, as the laptop's msg.rs): not in the count
    private(set) var muted: Set<String> = []
    /// this device's own marks (flags.json, as the laptop's msg.rs `msgFlag`): archived chats leave the list and the count;
    /// a chat marked unread counts as 1 until it's opened
    private(set) var archived: Set<String> = []
    private(set) var marked: Set<String> = []
    private(set) var top: Set<String> = []
    /// messages sent with no connection (outbox.json, as the laptop's queued later.json): they go, in order, at the next pull that
    /// reaches the server
    struct Queued: Identifiable, Equatable { var id: String; var conv: String; var text: String; var body: JSONValue }
    private(set) var outbox: [Queued] = []
    /// what friends share (person -> words, until when in ms; 0: no end), e.g. "Focusing until 21:30" from their Nexus timer
    private var status: [String: (String, Double)] = [:]
    private var pins: [String: String] = [:]
    private var cursor = 0
    private var pulling = false
    private var loop: Task<Void, Never>?
    /// call signals that came in (offer, answer, ring …), numbered by `sig`; the calls page reads them (MessagesCalls.swift)
    var signals: [JSONValue] = []
    var sig = 0
    /// a call ringing here: {call, conv, from, name, video, at, group, title}
    var ring: JSONValue?
    /// group calls going on: conversation -> who's in
    var live: [String: LiveCall] = [:]
    let fake: MsgRelayFake? = MessagesService.test ? MsgRelayFake() : nil

    var setUp: Bool { account != nil }

    init() {
        if let t = Keychain.get("account", service: Self.keychain), let a = try? JSONDecoder().decode(Account.self, from: Data(t.utf8)), !Self.test { account = a }
        load()
        start()
    }

    // MARK: files on this device

    private var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent(Self.test ? "messages-test" : "messages", isDirectory: true)
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("chats"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("files"), withIntermediateDirectories: true)
        return d
    }
    private func read(_ name: String) -> JSONValue? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONValue.parse(String(decoding: d, as: UTF8.self))
    }
    private func write(_ name: String, _ v: JSONValue) { try? Data(v.text.utf8).write(to: dir.appendingPathComponent(name), options: .atomic) }
    private func load() {
        if Self.test { try? FileManager.default.removeItem(at: dir) }
        cursor = Int(read("state.json")?["cursor"]?.number ?? 0)
        for (k, v) in read("reads.json")?.object ?? [] { reads[k] = v.number ?? 0 }
        for (k, _) in read("muted.json")?.object ?? [] { muted.insert(k) }
        for q in read("outbox.json")?.array ?? [] {
            if let body = q["body"] { outbox.append(Queued(id: q["id"]?.string ?? UUID().uuidString, conv: q["conv"]?.string ?? "", text: q["text"]?.string ?? "", body: body)) }
        }
        for (k, v) in read("flags.json")?.object ?? [] {
            if v["archived"]?.bool == true { archived.insert(k) }
            if v["unread"]?.bool == true { marked.insert(k) }
            if v["top"]?.bool == true { top.insert(k) }
        }
        for (k, v) in read("pins.json")?.object ?? [] { pins[k] = v.string ?? "" }
        if let p = read("people.json") { people = Self.people(p) }
        if let c = read("convs.json") { convs = Self.convs(c) }
        for c in convs { history[c.id] = lines(c.id) }
    }
    private func lines(_ conv: String) -> [JSONValue] {
        guard let d = try? String(contentsOf: dir.appendingPathComponent("chats/\(conv).jsonl"), encoding: .utf8) else { return [] }
        var out: [JSONValue] = []
        for l in d.split(separator: "\n") { if let v = try? JSONValue.parse(String(l)) { out.append(v) } }
        return out
    }
    private func append(_ conv: String, _ line: JSONValue) {
        let id = line["id"]?.string ?? ""
        if history[conv, default: []].contains(where: { $0["id"]?.string == id }) { return }
        history[conv, default: []].append(line)
        let url = dir.appendingPathComponent("chats/\(conv).jsonl")
        let data = Data((line.text + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: url) }
    }
    private func saveState() { write("state.json", .object([("cursor", .number(Double(cursor)))])) }

    static func people(_ v: JSONValue) -> [Person] {
        var out: [Person] = []
        for p in v["people"]?.array ?? v.array ?? [] {
            var devices: [Device] = []
            for d in p["devices"]?.array ?? [] {
                devices.append(Device(id: d["id"]?.string ?? "", name: d["name"]?.string ?? "", pub: d["pub"]?.string ?? ""))
            }
            out.append(Person(id: p["id"]?.string ?? "", name: p["name"]?.string ?? "", admin: p["admin"]?.bool == true, devices: devices))
        }
        return out
    }
    static func convs(_ v: JSONValue) -> [Conv] {
        var out: [Conv] = []
        for c in v.array ?? [] {
            var members: [String] = []
            for m in c["members"]?.array ?? [] { if let s = m.string { members.append(s) } }
            var admins: [String] = []
            for m in c["admins"]?.array ?? [] { if let s = m.string { admins.append(s) } }
            out.append(Conv(id: c["id"]?.string ?? "", kind: c["kind"]?.string ?? "dm", members: members, admins: admins, at: c["at"]?.number ?? 0))
        }
        return out
    }

    // MARK: the relay

    /// One request to the relay: JSON in and out (or raw bytes for files); its error words when it says no. `type`: what the raw bytes
    /// are, when they aren't a file's; `given`: a visitor's session in a shared design, in place of this device's sign-in.
    func http(_ method: String, _ path: String, json: JSONValue? = nil, raw: Data? = nil, server: String? = nil, auth: Bool = true, timeout: Double = 20,
              type: String? = nil, given: String? = nil) async throws -> Data {
        let token: String? = auth ? account?.token : given
        let body = raw ?? json.map { Data($0.text.utf8) }
        if let fake { return try await fake.handle(method, path, token: token, body: body) }
        guard let base = server ?? account?.server, let url = URL(string: "\(base)/chat/v1/\(path)") else { throw Failure(words: "Paste the whole invite (it starts with https://).") }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            let plain: String = raw != nil ? "application/octet-stream" : "application/json"
            req.httpBody = body
            req.setValue(type ?? plain, forHTTPHeaderField: "Content-Type")
        }
        let pair: (Data, URLResponse)
        do { pair = try await URLSession.shared.data(for: req) } catch { throw Failure(words: "The Messages server can't be reached (is the G14 on?).") }
        let (data, resp) = pair
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 {
            let words = (try? JSONValue.parse(String(decoding: data, as: UTF8.self)))?["error"]?.string
            throw Failure(words: words ?? "The Messages server said no (\(code)).", status: code, body: data)
        }
        return data
    }
    func ask(_ method: String, _ path: String, _ json: JSONValue? = nil, timeout: Double = 20) async throws -> JSONValue {
        let d = try await http(method, path, json: json, timeout: timeout)
        return (try? JSONValue.parse(String(decoding: d, as: UTF8.self))) ?? .null
    }

    // MARK: joining

    /// Join with an invite a friend's (or your own) laptop made ("https://…#nx-…"), or add this device to your account with the
    /// code from your laptop's Messages › People › Add a device (`link`, with the server's address).
    func setup(name: String, invite: String, link: String = "", server: String = "") async throws {
        let (sv, code) = MsgModel.splitInvite(invite)
        var base = (sv.isEmpty ? server : sv).trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if fake == nil && !(base.hasPrefix("https://") || base.hasPrefix("http://")) { throw Failure(words: "Paste the whole invite (it starts with https://).") }
        let secret = MsgCrypto.newSecret()
        let device = UIDevice.current.userInterfaceIdiom == .phone ? "iPhone" : "iPad"
        let pub = try MsgCrypto.publicOf(secret)
        let who: String = name.trimmingCharacters(in: .whitespaces)
        var body: [(String, JSONValue)] = [("name", .string(who)), ("device", .object([("name", .string(device)), ("pub", .string(pub))]))]
        if !link.trimmingCharacters(in: .whitespaces).isEmpty { body.append(("link", .string(link.trimmingCharacters(in: .whitespaces).uppercased()))) }
        else { body.append(("invite", .string(code))) }
        let d = try await http("POST", "join", json: .object(body), server: base, auth: false)
        let r = try JSONValue.parse(String(decoding: d, as: UTF8.self))
        let a = Account(server: base, account: r["account"]?.string ?? "", device: r["device"]?.string ?? "", token: r["token"]?.string ?? "",
                        secret: secret.base64EncodedString(), admin: r["admin"]?.bool == true)
        account = a
        cursor = 0
        if !Self.test, let t = try? JSONEncoder().encode(a) { _ = Keychain.set(String(decoding: t, as: UTF8.self), for: "account", service: Self.keychain) }
        try? await refresh()
        start()
    }

    func signOut() {
        loop?.cancel()
        loop = nil
        account = nil
        _ = Keychain.set("", for: "account", service: Self.keychain)
        StudioRoomsService.shared.forget()
        people = []
        convs = []
        history = [:]
        try? FileManager.default.removeItem(at: dir)
        version += 1
    }

    func refresh() async throws {
        let p = try await ask("GET", "people")
        people = Self.people(p)
        write("people.json", p)
        for person in people { for d in person.devices where pins[d.id] == nil { pins[d.id] = d.pub } }
        write("pins.json", msgObject(pins.map { ($0.key, $0.value) }))
        let c = try await ask("GET", "convs")
        convs = Self.convs(c)
        write("convs.json", c)
        version += 1
    }

    /// Keep asking the relay while the app is open (each ask waits up to 25 s for something new).
    func start() {
        guard account != nil, loop == nil else { return }
        loop = Task { @MainActor in
            while !Task.isCancelled && self.account != nil {
                do { try await self.pull(wait: Self.test ? 300 : 25_000); self.problem = nil; await StudyShare.shared.send() }
                catch { self.problem = (error as? Failure)?.words ?? "The Messages server can't be reached."; try? await Task.sleep(for: .seconds(Self.test ? 1 : 20)) }
            }
        }
    }

    func pull(wait: Int) async throws {
        guard !pulling, let a = account, let secret = Data(base64Encoded: a.secret) else { return }
        pulling = true
        defer { pulling = false }
        if !outbox.isEmpty { await flushOutbox() }
        let r = try await ask("GET", "sync?after=\(cursor)&wait=\(wait)", timeout: Double(wait) / 1000 + 15)
        let events = r["events"]?.array ?? []
        var needPeople = people.isEmpty
        var needConvs = convs.isEmpty
        for e in events {
            let k = e["kind"]?.string ?? ""
            if k == "people" { needPeople = true }
            if k == "conv" { needConvs = true }
            if k == "msg" || k == "eph" {
                if pins[e["dev"]?.string ?? ""] == nil { needPeople = true }
                if !convs.contains(where: { $0.id == e["conv"]?.string }) { needConvs = true }
            }
        }
        if needPeople || needConvs { try? await refresh() }
        for e in events {
            let seq = Int(e["seq"]?.number ?? 0)
            let kind = e["kind"]?.string ?? ""
            guard seq > cursor, kind == "msg" || kind == "eph" else { continue }
            let conv = e["conv"]?.string ?? ""
            let dev = e["dev"]?.string ?? ""
            let id = e["id"]?.string ?? ""
            let from = e["from"]?.string ?? ""
            guard let pk = pins[dev] else { continue }
            let opened = try? MsgCrypto.open(secret: secret, myDev: a.device, fromDev: dev, fromPub: pk, conv: conv, msgId: id,
                                             body: e["body"]?.string ?? "", wrapped: e["key"]?.string ?? "")
            let at = e["at"] ?? .null
            guard let plain = opened else {
                append(conv, .object([("seq", .number(Double(seq))), ("at", at), ("id", .string(id)), ("from", .string(from)), ("dev", .string(dev)), ("m", .object([("t", .string("broken"))]))]))
                continue
            }
            guard let body = try? JSONValue.parse(String(decoding: plain, as: UTF8.self)) else { continue }
            if kind == "eph" {
                if body["t"]?.string == "typing" { typing[conv, default: [:]][from] = Date() }
                if body["t"]?.string == "status" && from != me {
                    let words = body["text"]?.string ?? ""
                    if words.isEmpty { status[from] = nil } else { status[from] = (words, body["until"]?.number ?? 0) }
                }
                if body["t"]?.string == "studying" && from != me { studying[from] = StudyFold.live(body, at: Date().timeIntervalSince1970 * 1000) }
                if body["t"]?.string == "call" { signal(conv: conv, from: from, dev: dev, body: body) }
                continue
            }
            if MsgModel.shown(body) { typing[conv]?[from] = nil }
            append(conv, .object([("seq", .number(Double(seq))), ("at", at), ("id", .string(id)), ("from", .string(from)), ("dev", .string(dev)), ("m", body)]))
        }
        cursor = max(cursor, Int(r["seq"]?.number ?? 0))
        saveState()
        if !events.isEmpty { version += 1 }
    }

    /// Seal one event for every other device in the conversation and send it; a kept one goes into this device's history too.
    @discardableResult
    func post(_ conv: String, _ body: JSONValue, eph: Bool = false) async throws -> String {
        guard let a = account, let secret = Data(base64Encoded: a.secret), let c = convs.first(where: { $0.id == conv }) else { throw Failure(words: "No such conversation.") }
        var readers: [(String, String)] = []
        for p in people where c.members.contains(p.id) {
            for d in p.devices where d.id != a.device { readers.append((d.id, pins[d.id] ?? d.pub)) }
        }
        let id = String(Int(Date().timeIntervalSince1970 * 1000), radix: 16) + MsgCrypto.randomB64(6).replacingOccurrences(of: "/", with: "x").replacingOccurrences(of: "+", with: "x").replacingOccurrences(of: "=", with: "x")
        let sealed = try MsgCrypto.seal(secret: secret, fromDev: a.device, conv: conv, msgId: id, readers: readers, plain: Data(body.text.utf8))
        let keys = msgObject(sealed.keys)
        let r = try await ask("POST", "send", .object([("conv", .string(conv)), ("id", .string(id)), ("body", .string(sealed.body)), ("keys", keys), ("eph", .bool(eph))]))
        if !eph {
            append(conv, .object([("seq", r["seq"] ?? .null), ("at", r["at"] ?? .null), ("id", .string(id)), ("from", .string(a.account)), ("dev", .string(a.device)), ("m", body)]))
            version += 1
        }
        return id
    }

    // MARK: shared designs (Sources/Studio/StudioDesigns.swift)

    /// the public key this device knows another by: the one seen first, so a changed one isn't believed
    func devicePub(_ id: String) -> String? {
        if let p = pins[id] { return p }
        for p in people { for d in p.devices where d.id == id { return d.pub } }
        return nil
    }
    /// these people's devices, with the keys this device knows them by
    func devices(of members: [String]) -> [(String, String)] {
        var out: [(String, String)] = []
        for p in people where members.contains(p.id) {
            for d in p.devices { out.append((d.id, pins[d.id] ?? d.pub)) }
        }
        return out
    }

    // MARK: what the screens ask

    func bump() { version += 1 }
    /// a chat's kept lines (Study with friends reads its groups from them)
    func lines(of conv: String) -> [JSONValue] { history[conv] ?? [] }
    func name(_ id: String) -> String { people.first { $0.id == id }?.name ?? "Someone" }
    var me: String { account?.account ?? "" }
    var others: [Person] { people.filter { $0.id != me } }
    var isAdmin: Bool { account?.admin == true }

    func title(_ c: Conv) -> String {
        if let meta = history[c.id]?.last(where: { $0["m"]?["t"]?.string == "meta" }), let t = meta["m"]?["title"]?.string, !t.isEmpty { return t }
        let names = c.members.filter { $0 != me }.map(name)
        return names.isEmpty ? "Just you" : names.joined(separator: ", ")
    }
    var rows: [Row] {
        var out: [Row] = []
        for c in convs {
            let ls = history[c.id] ?? []
            let last = ls.last { MsgModel.shown($0["m"]) }
            let readAt = reads[c.id] ?? 0
            var unread = 0
            var mentioned = false
            let myName = name(me)
            for l in ls where MsgModel.shown(l["m"]) && l["from"]?.string != me && (l["at"]?.number ?? 0) > readAt {
                unread += 1
                // an unread message that @mentions me: the list's @ (the laptop's round 49)
                if l["m"]?["t"]?.string == "text" && MsgModel.mentions(l["m"]?["text"]?.string ?? "", myName) { mentioned = true }
            }
            var text = "No messages yet"
            if let l = last { text = (l["from"]?.string == me ? "You: " : "") + MsgModel.gist(l["m"]) }
            if marked.contains(c.id) { unread = max(unread, 1) }
            out.append(Row(id: c.id, title: title(c), kind: c.kind, last: text, at: last?["at"]?.number ?? c.at, unread: unread, muted: muted.contains(c.id), status: statusOf(c),
                           archived: archived.contains(c.id), marked: marked.contains(c.id), top: top.contains(c.id), mentioned: mentioned))
        }
        // chats kept on top first, then the newest
        return out.sorted { $0.top != $1.top ? $0.top : $0.at > $1.at }
    }
    var unread: Int {
        var n = 0
        for r in rows where !r.muted && !r.archived { n += r.unread }
        return n
    }

    /// disappearing messages: drop the ones whose time is up from this device's history and its file copies (msg.rs `prune`)
    func prune(_ conv: String) {
        let all = history[conv] ?? []
        guard all.contains(where: { $0["m"]?["t"]?.string == "timer" }) else { return }
        let gone = MsgModel.expired(all, now: Date().timeIntervalSince1970 * 1000)
        if gone.isEmpty { return }
        let keep = all.filter { !gone.contains($0["id"]?.string ?? "") }
        history[conv] = keep
        try? Data(keep.map { $0.text + "\n" }.joined().utf8).write(to: dir.appendingPathComponent("chats/\(conv).jsonl"))
        for id in gone { try? FileManager.default.removeItem(at: dir.appendingPathComponent("files/\(id)")) }
    }
    func timer(_ conv: String) -> Double { MsgModel.timer(history[conv] ?? []) }
    func setTimer(_ conv: String, _ secs: Double) async throws { try await post(conv, .object([("t", .string("timer")), ("secs", .number(secs))])) }

    func messages(_ conv: String) -> [MsgItem] {
        guard let c = convs.first(where: { $0.id == conv }) else { return [] }
        var names: [String: String] = [:]
        for p in people { names[p.id] = p.name }
        return MsgModel.fold(lines: history[conv] ?? [], me: me, members: c.members, nameOf: { names[$0] ?? "Someone" })
    }
    func typingNames(_ conv: String) -> [String] {
        let now = Date()
        var out: [String] = []
        for (who, at) in typing[conv] ?? [:] where who != me && now.timeIntervalSince(at) < 6 { out.append(name(who)) }
        return out
    }

    func send(_ conv: String, _ text: String, reply: String?) async throws {
        var b: [(String, JSONValue)] = [("t", .string("text")), ("text", .string(text))]
        if let reply { b.append(("reply", .string(reply))) }
        do { try await post(conv, .object(b)) }
        catch let f as Failure where f.words.hasPrefix("The Messages server can't be reached") {
            outbox.append(Queued(id: UUID().uuidString, conv: conv, text: text, body: .object(b)))
            saveOutbox()
            return
        }
        await markRead(conv)
    }
    func cancelQueued(_ id: String) { outbox.removeAll { $0.id == id }; saveOutbox() }
    private func saveOutbox() {
        write("outbox.json", .array(outbox.map { .object([("id", .string($0.id)), ("conv", .string($0.conv)), ("text", .string($0.text)), ("body", $0.body)]) }))
        version += 1
    }
    /// send what waited for a connection, in order; stop at the first that still can't get through
    private func flushOutbox() async {
        while let q = outbox.first {
            do { _ = try await post(q.conv, q.body) } catch let f as Failure where f.words.hasPrefix("The Messages server can't be reached") { return } catch {}
            outbox.removeAll { $0.id == q.id }
            saveOutbox()
        }
    }
    func react(_ conv: String, _ to: String, _ emoji: String) async throws { try await post(conv, .object([("t", .string("react")), ("to", .string(to)), ("emoji", .string(emoji))])) }
    func edit(_ conv: String, _ to: String, _ text: String) async throws { try await post(conv, .object([("t", .string("edit")), ("to", .string(to)), ("text", .string(text))])) }
    /// a friend's shared status on a one-to-one chat, while it holds
    func statusOf(_ c: Conv) -> String? {
        guard c.kind == "dm", let other = c.members.first(where: { $0 != me }), let s = status[other] else { return nil }
        let now: Double = Date().timeIntervalSince1970 * 1000
        if s.1 > 0 && s.1 < now { return nil }
        return s.0
    }
    func statusOf(conv: String) -> String? {
        guard let c = convs.first(where: { $0.id == conv }) else { return nil }
        return statusOf(c)
    }
    func poll(_ conv: String, _ q: String, _ opts: [String], multi: Bool) async throws {
        var list: [JSONValue] = []
        for o in opts where !o.trimmingCharacters(in: .whitespaces).isEmpty { list.append(.string(o.trimmingCharacters(in: .whitespaces))) }
        if q.trimmingCharacters(in: .whitespaces).isEmpty || list.count < 2 { throw Failure(words: "A question and at least two answers.") }
        try await post(conv, .object([("t", .string("poll")), ("q", .string(q.trimmingCharacters(in: .whitespaces))), ("opts", .array(list)), ("multi", .bool(multi))]))
    }
    /// I'm in / Can't make it on a planned study call
    /// tick one item of a shared to-do list, or add one
    func tick(_ conv: String, _ to: String, _ i: Int, _ done: Bool) async throws {
        try await post(conv, .object([("t", .string("tick")), ("to", .string(to)), ("i", .number(Double(i))), ("done", .bool(done))]))
    }
    func listAdd(_ conv: String, _ to: String, _ text: String) async throws {
        try await post(conv, .object([("t", .string("tick")), ("to", .string(to)), ("add", .string(text))]))
    }

    func rsvp(_ conv: String, _ to: String, _ on: Bool) async throws {
        try await post(conv, .object([("t", .string("rsvp")), ("to", .string(to)), ("on", .bool(on))]))
    }

    func vote(_ conv: String, _ to: String, _ picks: [Int]) async throws {
        var list: [JSONValue] = []
        for p in picks { list.append(.number(Double(p))) }
        try await post(conv, .object([("t", .string("vote")), ("to", .string(to)), ("picks", .array(list))]))
    }
    /// a message (words or a file, its sealed blob and key as they were) into another chat, marked forwarded
    func forward(_ conv: String, _ id: String, to: String) async throws {
        guard let line = (history[conv] ?? []).first(where: { $0["id"]?.string == id }), case .object(let fields)? = line["m"] else { return }
        var out: [(String, JSONValue)] = []
        for (k, v) in fields where k != "reply" && k != "fwd" { out.append((k, v)) }
        out.append(("fwd", .bool(true)))
        try await post(to, .object(out))
    }
    struct Hit { var id: String; var conv: String; var title: String; var line: String; var at: Double }
    /// words in any chat, newest first (the chats as shown: edited words, no deleted ones), as the laptop's msgSearch
    func search(_ q: String) -> [Hit] {
        let needle = q.trimmingCharacters(in: .whitespaces).lowercased()
        if needle.count < 2 { return [] }
        var out: [Hit] = []
        for c in convs {
            let t = title(c)
            for m in messages(c.id) where !m.system && !m.deleted {
                let words = m.text + " " + (m.file?.name ?? "") + " " + (m.poll?.q ?? "")
                if words.lowercased().contains(needle) {
                    let who = m.mine ? "You" : m.name
                    out.append(Hit(id: m.id, conv: c.id, title: t, line: who + ": " + (m.text.isEmpty ? m.gist : m.text), at: m.at))
                }
            }
        }
        out.sort { $0.at > $1.at }
        return Array(out.prefix(30))
    }
    func pin(_ conv: String, _ to: String, on: Bool) async throws { try await post(conv, .object([("t", .string("pin")), ("to", .string(to)), ("on", .bool(on))])) }
    func pinned(_ conv: String) -> [MsgItem] { MsgModel.pinned(lines: history[conv] ?? [], items: messages(conv)) }
    func setFlag(_ conv: String, archived on: Bool? = nil, unread: Bool? = nil, top keep: Bool? = nil) {
        if let on { if on { archived.insert(conv); top.remove(conv) } else { archived.remove(conv) } }
        if let keep { if keep && top.count < 3 { top.insert(conv) } else if !keep { top.remove(conv) } }
        if let unread { if unread { marked.insert(conv) } else { marked.remove(conv) } }
        var list: [(String, JSONValue)] = []
        for c in archived.union(marked).union(top).sorted() {
            var f: [(String, JSONValue)] = []
            if top.contains(c) { f.append(("top", .bool(true))) }
            if archived.contains(c) { f.append(("archived", .bool(true))) }
            if marked.contains(c) { f.append(("unread", .bool(true))) }
            list.append((c, .object(f)))
        }
        write("flags.json", .object(list))
        version += 1
    }
    func setMuted(_ conv: String, _ on: Bool) {
        if on { muted.insert(conv) } else { muted.remove(conv) }
        let now: Double = Date().timeIntervalSince1970 * 1000
        var list: [(String, JSONValue)] = []
        for c in muted.sorted() { list.append((c, .number(now))) }
        write("muted.json", .object(list))
        version += 1
    }
    func delete(_ conv: String, _ to: String) async throws { try await post(conv, .object([("t", .string("del")), ("to", .string(to))])) }
    func typed(_ conv: String) { Task { _ = try? await post(conv, .object([("t", .string("typing"))]), eph: true) } }

    /// Read up to the newest message; tells the others (their ticks go green) when it was theirs.
    func markRead(_ conv: String) async {
        if marked.contains(conv) { setFlag(conv, unread: false) }
        guard let last = (history[conv] ?? []).last(where: { MsgModel.shown($0["m"]) }) else { return }
        let at = last["at"]?.number ?? 0
        if at <= (reads[conv] ?? 0) { return }
        reads[conv] = at
        var r: [(String, JSONValue)] = []
        for (k, v) in reads { r.append((k, .number(v))) }
        write("reads.json", .object(r))
        version += 1
        if last["from"]?.string != me { _ = try? await post(conv, .object([("t", .string("read")), ("at", .number(at))])) }
    }

    func newChat(_ members: [String], title: String) async throws -> String {
        let kind = members.count == 1 && title.isEmpty ? "dm" : "group"
        let c = try await ask("POST", "conv", .object([("kind", .string(kind)), ("members", msgStrings(members))]))
        try await refresh()
        let id = c["id"]?.string ?? ""
        if kind == "group" && !title.isEmpty { try await post(id, .object([("t", .string("meta")), ("title", .string(title))])) }
        return id
    }
    func invite() async throws -> String {
        let r = try await ask("POST", "invite", .object([("uses", .number(1)), ("days", .number(7))]))
        return "\(account?.server ?? "")#\(r["code"]?.string ?? "")"
    }

    /// A file: sealed here with its own key, sent to the relay as a blob, named in a message that carries the key.
    func sendFile(_ conv: String, data: Data, name: String, mime: String, voice: Bool = false, dur: Double = 0) async throws {
        if data.count > 25 * 1024 * 1024 { throw Failure(words: "Files can be up to 25 MB for now.") }
        let key = MsgCrypto.randomB64(32)
        let sealed = try MsgCrypto.sealBlob(keyB64: key, plain: data)
        let r = try JSONValue.parse(String(decoding: try await http("POST", "blob", raw: sealed, timeout: 300), as: UTF8.self))
        var b: [(String, JSONValue)] = [("t", .string("file")), ("blob", r["id"] ?? .null), ("key", .string(key)), ("name", .string(name)), ("mime", .string(mime)),
                                        ("size", .number(Double(data.count))), ("kind", .string(MsgModel.kind(ofMime: mime))), ("text", .string(""))]
        if voice { b.append(("voice", .bool(true))); b.append(("dur", .number(dur))) }
        let id = try await post(conv, .object(b))
        try? data.write(to: dir.appendingPathComponent("files/\(id)"))
    }
    /// A file message's bytes: this device's copy, else fetched, opened and kept.
    func file(_ conv: String, _ id: String) async throws -> Data {
        let local = dir.appendingPathComponent("files/\(id)")
        if let d = try? Data(contentsOf: local) { return d }
        guard let line = history[conv]?.first(where: { $0["id"]?.string == id }), let m = line["m"], let blob = m["blob"]?.string,
              blob.allSatisfy(\.isHexDigit) else { throw Failure(words: "No such file.") }
        let sealed = try await http("GET", "blob/\(blob)", timeout: 300)
        let d = try MsgCrypto.openBlob(keyB64: m["key"]?.string ?? "", sealed: sealed)
        try? d.write(to: local)
        return d
    }

    func safety(_ p: Person) -> String {
        let mine = people.first { $0.id == me }?.devices.map(\.pub) ?? []
        return MsgCrypto.safetyNumber(mine, p.devices.map(\.pub))
    }
}

func msgStrings(_ a: [String]) -> JSONValue {
    var out: [JSONValue] = []
    for s in a { out.append(.string(s)) }
    return .array(out)
}
func msgObject(_ d: [(String, String)]) -> JSONValue {
    var out: [(String, JSONValue)] = []
    for (k, v) in d { out.append((k, .string(v))) }
    return .object(out)
}
