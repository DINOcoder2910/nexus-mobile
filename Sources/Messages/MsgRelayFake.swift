import Foundation
import NexusCore

/// The pretend relay for `-NexusTestMessages` (the UI tests): the relay's routes in memory, with one friend on it, Kyra, whose side
/// seals and opens with her own key (NexusCore MsgCrypto), so a test sees real encryption both ways. She reads what she's sent,
/// types, puts a 👍 on it and answers as a reply; a file she opens and says she got.
@MainActor
final class MsgRelayFake {
    private struct Who { var account: String; var device: String }
    private var people: [JSONValue] = []
    private var tokens: [String: Who] = [:]
    private var convs: [JSONValue] = []
    private var log: [JSONValue] = []
    private var seq = 0
    private var blobs: [String: Data] = [:]
    private let kyra = Data(repeating: 3, count: 32)
    /// what Kyra opened (the tests' proof she could)
    private(set) var kyraGot: [String] = []
    /// the deck she shares (MsgRoomsFake.swift)
    let rooms = MsgRoomsFake(kyra: Data(repeating: 3, count: 32))

    init() {
        let pub = (try? MsgCrypto.publicOf(kyra)) ?? ""
        people = [.object([("id", .string("kyra")), ("name", .string("Kyra")), ("admin", .bool(false)),
                           ("devices", .array([.object([("id", .string("kdev")), ("name", .string("Laptop")), ("pub", .string(pub))])]))])]
        for f in MsgStudyFake.friends where f.id != "kyra" {
            people.append(.object([("id", .string(f.id)), ("name", .string(f.name)), ("admin", .bool(false)),
                                   ("devices", .array([.object([("id", .string(f.id + "-dev")), ("name", .string("Laptop")), ("pub", .string(pub))])]))]))
        }
    }

    /// The study groups the pictures ask for (MsgStudyFake), made as the friends' own Nexus would have: sealed messages from each.
    private func studyGroups(for me: String) {
        for g in MsgStudyFake.groups {
            let conv = "c\(convs.count + 1)"
            let members: [String] = [me] + g.friends.map(\.id)
            convs.append(.object([("id", .string(conv)), ("kind", .string("group")), ("members", msgStrings(members)), ("admins", .array([.string("kyra")])),
                                  ("at", .number(Date().timeIntervalSince1970 * 1000))]))
            add([("kind", .string("conv")), ("conv", .string(conv))])
            for m in g.messages { kyraSend(conv, m.body, eph: m.eph, as: m.from) }
        }
    }

    private func add(_ fields: [(String, JSONValue)]) {
        seq += 1
        var all: [(String, JSONValue)] = [("seq", .number(Double(seq))), ("at", .number(Date().timeIntervalSince1970 * 1000))]
        all += fields
        log.append(.object(all))
    }
    private func json(_ v: JSONValue) -> Data { Data(v.text.utf8) }
    private func no(_ words: String) -> MessagesService.Failure { MessagesService.Failure(words: words) }
    private func memberIds(_ conv: JSONValue) -> [String] {
        var out: [String] = []
        for m in conv["members"]?.array ?? [] { if let s = m.string { out.append(s) } }
        return out
    }
    private func devices(of conv: JSONValue) -> [(String, String)] {
        let members = memberIds(conv)
        var out: [(String, String)] = []
        for p in people where members.contains(p["id"]?.string ?? "") {
            for d in p["devices"]?.array ?? [] { out.append((d["id"]?.string ?? "", d["pub"]?.string ?? "")) }
        }
        return out
    }

    func handle(_ method: String, _ path: String, token: String?, body: Data?) async throws -> Data {
        let route = path.split(separator: "?").first.map(String.init) ?? path
        let b = body.flatMap { try? JSONValue.parse(String(decoding: $0, as: UTF8.self)) }
        if route == "join" {
            let code = b?["invite"]?.string ?? b?["link"]?.string ?? ""
            if code.isEmpty || code == "nx-wrong" { throw no("That invite is wrong, used up or out of date. Ask for a new one.") }
            let id = "me\(people.count)"
            let dev = "d\(people.count)"
            people.append(.object([("id", .string(id)), ("name", .string(b?["name"]?.string ?? "")), ("admin", .bool(true)),
                                   ("devices", .array([.object([("id", .string(dev)), ("name", b?["device"]?["name"] ?? .null), ("pub", b?["device"]?["pub"] ?? .null)])]))]))
            let token = MsgCrypto.randomB64(12)
            tokens[token] = Who(account: id, device: dev)
            add([("kind", .string("people"))])
            studyGroups(for: id)
            return json(.object([("account", .string(id)), ("device", .string(dev)), ("token", .string(token)), ("admin", .bool(true))]))
        }
        if route == "room_open" && token == nil { throw MessagesService.Failure(words: "Sign in first.", status: 401, body: Data(#"{"error":"Sign in first.","need":"account"}"#.utf8)) }
        guard let token, let who = tokens[token] else { throw no("This device isn't signed in to Nexus Messages.") }
        if route.hasPrefix("room") {
            let pub: String = people.last?["devices"]?.array?.first?["pub"]?.string ?? ""
            return try await rooms.handle(method, path, me: who.account, device: who.device, pub: pub, body: body)
        }
        switch route {
        case "ice":
            return json(.object([("iceServers", .array([.object([("urls", .array([.string("stun:stun.cloudflare.com:3478")]))])]))]))
        case "people":
            return json(.object([("people", .array(people))]))
        case "convs":
            return json(.array(convs.filter { memberIds($0).contains(who.account) }))
        case "conv":
            var members = Set((b?["members"]?.array ?? []).compactMap { $0.string })
            members.insert(who.account)
            let sorted = members.sorted()
            let kind = b?["kind"]?.string == "dm" ? "dm" : "group"
            for c in convs where kind == "dm" && c["kind"]?.string == "dm" && memberIds(c) == sorted { return json(c) }
            let c = JSONValue.object([("id", .string("c\(convs.count + 1)")), ("kind", .string(kind)), ("members", msgStrings(sorted)),
                                      ("admins", .array([.string(who.account)])), ("at", .number(Date().timeIntervalSince1970 * 1000))])
            convs.append(c)
            add([("kind", .string("conv")), ("conv", c["id"] ?? .null)])
            return json(c)
        case "invite":
            return json(.object([("code", .string("nx-\(MsgCrypto.randomB64(6))"))]))
        case "blob":
            let id = String(format: "%032lx", blobs.count + 1)
            blobs[id] = body ?? Data()
            return json(.object([("id", .string(id))]))
        case "send":
            let conv = b?["conv"]?.string ?? ""
            add([("kind", .string(b?["eph"]?.bool == true ? "eph" : "msg")), ("conv", .string(conv)), ("from", .string(who.account)), ("dev", .string(who.device)),
                 ("id", b?["id"] ?? .null), ("body", b?["body"] ?? .null), ("keys", b?["keys"] ?? .null)])
            let sent = log[log.count - 1]
            if let k = b?["keys"]?["kdev"]?.string { Task { @MainActor in await self.kyraHears(sent, wrapped: k) } }
            return json(.object([("seq", .number(Double(seq))), ("at", sent["at"] ?? .null)]))
        case "sync":
            let after = Int(path.components(separatedBy: "after=").last?.split(separator: "&").first ?? "0") ?? 0
            if !log.contains(where: { Int($0["seq"]?.number ?? 0) > after }) { try? await Task.sleep(for: .milliseconds(300)) }
            var events: [JSONValue] = []
            for e in log where Int(e["seq"]?.number ?? 0) > after {
                let kind = e["kind"]?.string ?? ""
                if kind == "msg" || kind == "eph" {
                    guard e["dev"]?.string != who.device, let k = e["keys"]?[who.device] else { continue }
                    events.append(e.setting("keys", nil).setting("key", k))
                } else { events.append(e) }
            }
            return json(.object([("seq", .number(Double(seq))), ("events", .array(events))]))
        default:
            if route.hasPrefix("blob/"), let d = blobs[String(route.dropFirst(5))] { return d }
            throw no("not found")
        }
    }

    /// a message from her, or from another of the study groups' friends (they all seal with her key)
    private func kyraSend(_ conv: String, _ body: JSONValue, eph: Bool = false, as who: String = "kyra") {
        let own: String = who == "kyra" ? "kdev" : who + "-dev"
        guard let c = convs.first(where: { $0["id"]?.string == conv }) else { return }
        let id = "k\(seq + 1)"
        let readers = devices(of: c).filter { $0.0 != own }
        guard let s = try? MsgCrypto.seal(secret: kyra, fromDev: own, conv: conv, msgId: id, readers: readers, plain: Data(body.text.utf8)) else { return }
        add([("kind", .string(eph ? "eph" : "msg")), ("conv", .string(conv)), ("from", .string(who)), ("dev", .string(own)), ("id", .string(id)),
             ("body", .string(s.body)), ("keys", msgObject(s.keys))])
    }

    private func kyraHears(_ e: JSONValue, wrapped: String) async {
        let conv = e["conv"]?.string ?? ""
        let dev = e["dev"]?.string ?? ""
        let c = convs.first(where: { $0["id"]?.string == conv }) ?? .null
        let pub = devices(of: c).first(where: { $0.0 == dev })?.1 ?? ""
        guard let plain = try? MsgCrypto.open(secret: kyra, myDev: "kdev", fromDev: dev, fromPub: pub, conv: conv, msgId: e["id"]?.string ?? "",
                                              body: e["body"]?.string ?? "", wrapped: wrapped),
              let m = try? JSONValue.parse(String(decoding: plain, as: UTF8.self)) else { return }
        let t = m["t"]?.string ?? ""
        let id = e["id"] ?? .null
        if t == "file" {
            // she opens the file with the key the message carries
            guard let blob = blobs[m["blob"]?.string ?? ""], (try? MsgCrypto.openBlob(keyB64: m["key"]?.string ?? "", sealed: blob)) != nil else { return }
            kyraGot.append("file:\(m["name"]?.string ?? "")")
            try? await Task.sleep(for: .milliseconds(400))
            kyraSend(conv, .object([("t", .string("text")), ("text", .string("Got \(m["voice"]?.bool == true ? "your voice note" : (m["name"]?.string ?? "it"))")), ("reply", id)]))
            return
        }
        if t == "call" {
            // she rang and you said not now: she answers in words
            if m["kind"]?.string == "decline" { kyraGot.append("declined"); kyraSend(conv, .object([("t", .string("text")), ("text", .string("Okay, call me later"))])) }
            return
        }
        if t == "studycfg" {
            // a study group with her: her time today and what she's on now
            try? await Task.sleep(for: .milliseconds(300))
            let now = Date().timeIntervalSince1970 * 1000
            let today = Days.today()
            kyraSend(conv, .object([("t", .string("tally")), ("day", .string(today)), ("ms", .number(5_700_000)), ("week", .string(StudyFold.monday(today))),
                                    ("wms", .number(14_400_000)), ("month", .string(String(today.prefix(7)))), ("mms", .number(40_000_000)), ("quiet", .bool(true))]))
            kyraSend(conv, StudyFold.liveBody(StudyFold.Live(what: "Chemistry · Redox", since: now - 22 * 60_000, at: now)), eph: true)
            return
        }
        if t == "session" {
            kyraGot.append("session:\(m["title"]?.string ?? "")")
            try? await Task.sleep(for: .milliseconds(400))
            kyraSend(conv, .object([("t", .string("rsvp")), ("to", id), ("on", .bool(true))]))
            return
        }
        guard t == "text", e["kind"]?.string == "msg" else { return }
        let text = m["text"]?.string ?? ""
        if text.lowercased().contains("study session") {
            // she starts a 50-minute session in the chat (a study group's countdown anyone can join)
            kyraGot.append(text)
            try? await Task.sleep(for: .milliseconds(300))
            let until: Double = Date().timeIntervalSince1970 * 1000 + 50 * 60_000
            kyraSend(conv, .object([("t", .string("session")), ("title", .string("Chemistry unit 8")), ("mins", .number(50)), ("until", .number(until))]))
            return
        }
        if text.lowercased().contains("call me") {
            // she rings (a voice call; the call page shows it over the app)
            kyraGot.append(text)
            try? await Task.sleep(for: .milliseconds(400))
            kyraSend(conv, .object([("t", .string("call")), ("call", .string("kcall1")), ("kind", .string("ring")), ("video", .bool(false))]), eph: true)
            return
        }
        kyraGot.append(text)
        try? await Task.sleep(for: .milliseconds(300))
        kyraSend(conv, .object([("t", .string("typing"))]), eph: true)
        try? await Task.sleep(for: .milliseconds(600))
        kyraSend(conv, .object([("t", .string("react")), ("to", id), ("emoji", .string("👍"))]))
        let answer = text.lowercased().contains("unit 8") ? "Perfect, see you then" : "Yes! Unit 8 tonight?"
        kyraSend(conv, .object([("t", .string("text")), ("text", .string(answer)), ("reply", id)]))
    }
}
