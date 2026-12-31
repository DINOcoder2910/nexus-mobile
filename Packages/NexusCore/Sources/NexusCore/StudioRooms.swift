// A Studio design or deck several people work on at once, or a film friends watch and comment on, as this device sees it (nexus docs/studio.md "2D. Together"; the laptop's
// half is desktop/backend/src/msg/room.rs, the relay's hub/src/rooms.rs). The relay holds a room per design and can't read any of it:
// everything is sealed with the room's key, which reaches each device wrapped for it alone (MsgCrypto, as a message's key is), or
// through the design's link. Here: a link taken apart, the key unwrapped and given on, the room's own words opened, and which
// requests the design's page may make through the app. The page itself opens and seals the changes.
import Foundation

public enum StudioRooms {
    /// the website a design's link is on, and the relay behind it for someone who isn't in Messages (nexus docs/messages.md)
    public static let site = "https://nexus.halfsoldered.com"
    public static let host = "nexus.halfsoldered.com"
    public static let relay = "https://lostconnection.tail19b2c0.ts.net:8443"

    // MARK: the link

    /// `https://nexus.halfsoldered.com/design#<room>.<secret>`. Of the secret, one half says to the relay that this device has the
    /// link, the other opens the room's key.
    public struct Link: Equatable, Hashable, Sendable {
        public var room: String
        public var secret: String
        public init(room: String, secret: String) {
            self.room = room
            self.secret = secret
        }
        /// what follows the #
        public var tail: String { room + "." + secret }
        public var url: String { StudioRooms.site + "/design#" + tail }
        /// what the relay knows the link by
        public var auth: String { MsgCrypto.sha256("nexus-link-auth|" + secret).map { String(format: "%02x", $0) }.joined() }
        var key: Data { MsgCrypto.sha256("nexus-link-key|" + secret) }
    }

    static func isRoom(_ s: String) -> Bool { s.utf8.count == 16 && s.utf8.allSatisfy(isHex) }
    static func isHex(_ b: UInt8) -> Bool { (b >= 48 && b <= 57) || (b >= 97 && b <= 102) }
    private static func isWord(_ b: UInt8) -> Bool {
        (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 45 || b == 95
    }

    /// `<room>.<secret>`
    static func parts(_ tail: String) -> Link? {
        let bits: [Substring] = tail.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard bits.count == 2 else { return nil }
        let room = String(bits[0])
        let secret = String(bits[1])
        guard isRoom(room), secret.utf8.count == 32, secret.utf8.allSatisfy(isWord) else { return nil }
        return Link(room: room, secret: secret)
    }

    /// A pressed link: a design's own address, or `nexus://design#…`. Anything else is nil, so it opens where it always did.
    public static func link(_ text: String) -> Link? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = t.firstIndex(of: "#") else { return nil }
        var head = String(t[..<at]).lowercased()
        while head.hasSuffix("/") { head.removeLast() }
        guard head == site + "/design" || head == "nexus://design" else { return nil }
        return parts(String(t[t.index(after: at)...]))
    }

    /// What someone pasted: the whole link, the words around it too, or only what follows the #.
    public static func pasted(_ text: String) -> Link? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return link(t) ?? found(in: t) ?? parts(t)
    }

    /// The first design's link in some words (a message, an email), so they can offer to open it.
    public static func found(in text: String) -> Link? {
        var rest = Substring(text)
        while let r = rest.range(of: "/design#", options: .caseInsensitive) {
            let before = rest[..<r.lowerBound].lowercased()
            let tail = String(rest[r.upperBound...].prefix(49))
            if before.hasSuffix(site), let l = parts(tail) { return l }
            rest = rest[r.upperBound...]
        }
        return nil
    }

    // MARK: sealing

    static func bound(_ room: String, _ rest: String) -> String { "nexus-room|\(room)|\(rest)" }
    public static func shut(_ key: Data, _ room: String, _ rest: String, _ v: JSONValue) -> String? {
        try? MsgCrypto.sealIn(key: key, aad: bound(room, rest), plain: Data(v.text.utf8))
    }
    public static func opened(_ key: Data, _ room: String, _ rest: String, _ sealed: String) -> JSONValue? {
        guard let d = try? MsgCrypto.openIn(key: key, aad: bound(room, rest), sealed: sealed) else { return nil }
        // (a bare string is JSON too, the key and the link's secret come so; JSONValue reads one inside a list)
        let l = try? JSONValue.parse("[" + String(decoding: d, as: UTF8.self) + "]")
        return l?.array?.first
    }

    // MARK: the room's key

    /// The room's key as another member gave it to this device (`grant`: {dev, id, body, key}). `pub` is the public key this device
    /// knows that other device by; one it doesn't know isn't believed.
    public static func key(room: String, grant: JSONValue?, secret: Data, device: String, pub: (String) -> String?) -> Data? {
        guard let g = grant, let from = g["dev"]?.string, let pk = pub(from) else { return nil }
        let k = try? MsgCrypto.open(secret: secret, myDev: device, fromDev: from, fromPub: pk, conv: "room:" + room, msgId: g["id"]?.string ?? "",
                                    body: g["body"]?.string ?? "", wrapped: g["key"]?.string ?? "")
        guard let k, k.count == 32 else { return nil }
        return k
    }

    /// The key inside what the relay hands over for a link (`wrap`).
    public static func key(link: Link, wrap: String) -> Data? {
        guard let b = opened(link.key, link.room, "link", wrap)?.string, let k = Data(base64Encoded: b), k.count == 32 else { return nil }
        return k
    }

    /// The key sealed for a link, as whoever shares the design leaves it with the relay.
    public static func wrap(link: Link, key: Data) -> String? { shut(link.key, link.room, "link", .string(key.base64EncodedString())) }

    /// The key wrapped for these devices (device, public key), for `room_grant`.
    public static func grant(room: String, key: Data, secret: Data, device: String, to: [(String, String)]) -> JSONValue? {
        guard !to.isEmpty else { return nil }
        let id = MsgCrypto.randomB64(12)
        guard let s = try? MsgCrypto.seal(secret: secret, fromDev: device, conv: "room:" + room, msgId: id, readers: to, plain: key) else { return nil }
        var keys: [(String, JSONValue)] = []
        for (dev, k) in s.keys { keys.append((dev, .string(k))) }
        return .object([("id", .string(id)), ("body", .string(s.body)), ("keys", .object(keys))])
    }

    // MARK: the room, in words

    /// What a room is of, as its sealed head says. A kind this app doesn't know is taken as a design.
    public enum Kind: Equatable, Sendable {
        case design, deck, film
        init(_ said: String?) {
            switch said ?? "" {
            case "slides": self = .deck
            case "film": self = .film
            default: self = .design
            }
        }
        /// "this film", in the app's own sentences
        public var word: String { self == .film ? "film" : "design" }
    }

    /// What a room is of, from the relay's words about it; nil when the key doesn't open them.
    public static func kind(room: String, head: String, key: Data) -> Kind? {
        guard let h = opened(key, room, "head", head) else { return nil }
        return Kind(h["kind"]?.string)
    }

    public struct Room: Identifiable, Equatable, Sendable {
        public var id: String
        /// nil while this device has no key to it
        public var title: String?
        /// a design while this device has no key to it
        public var kind: Kind
        public var byName: String
        public var mine: Bool
        /// edit, suggest or view; of a film, whoever may do more than view may comment
        public var role: String
        /// "you can comment"
        public var may: String {
            if kind == .film { return role == "edit" || role == "suggest" ? "you can comment" : "you can watch" }
            return role == "edit" ? "you can edit" : role == "suggest" ? "you can suggest" : "you can view"
        }
        public var used: Double
        /// who has it open now, without him
        public var here: [String]
        public var hasKey: Bool
        /// the design's link, for whoever shared it
        public var link: String?
        public var members: [String]
        /// members' devices that have no key yet
        public var missing: [String]
    }

    /// One room of the relay's answer (`rooms`, or `room` in `room_sync` and `room_open`). `name`: what Messages calls someone.
    public static func room(_ v: JSONValue, key: Data?, me: String, name: (String) -> String?) -> Room {
        let id = v["id"]?.string ?? ""
        var head: JSONValue?
        var link: String?
        if let key {
            head = opened(key, id, "head", v["head"]?.string ?? "")
            if let kept = v["link"]?["kept"]?.string, let s = opened(key, id, "kept", kept)?.string {
                link = Link(room: id, secret: s).url
            }
        }
        let by = v["by"]?.string ?? ""
        let said: String = head?["by"]?.string ?? ""
        let owner: String = name(by) ?? (said.isEmpty ? "its owner" : said)
        var here: [String] = []
        for h in v["here"]?.array ?? [] {
            if let a = h.string, a != me { here.append(name(a) ?? "Someone") }
        }
        var members: [String] = []
        for (m, _) in v["members"]?.object ?? [] { members.append(m) }
        return Room(id: id, title: head?["title"]?.string, kind: Kind(head?["kind"]?.string), byName: owner, mine: by == me, role: v["role"]?.string ?? "view",
                    used: v["used"]?.number ?? 0, here: here, hasKey: key != nil, link: link, members: members, missing: strings(v["missing"]))
    }

    /// Every room of the relay's `rooms`, the last used first (its order).
    public static func rooms(_ v: JSONValue, keys: [String: Data], me: String, name: (String) -> String?) -> [Room] {
        var out: [Room] = []
        for r in v["rooms"]?.array ?? [] {
            let id = r["id"]?.string ?? ""
            if isRoom(id) { out.append(room(r, key: keys[id], me: me, name: name)) }
        }
        return out
    }

    static func strings(_ v: JSONValue?) -> [String] {
        var out: [String] = []
        for x in v?.array ?? [] { if let s = x.string { out.append(s) } }
        return out
    }

    // MARK: what the page may ask

    /// Whether the page of `room` may make this request through the app: the relay's routes for that one room, nothing else of
    /// Messages (chats, people, invites). `bodyRoom` is the `room` in what it sends; `signed`: with this device's own token.
    public static func mayAsk(_ method: String, _ path: String, room: String, bodyRoom: String?, signed: Bool) -> Bool {
        guard isRoom(room), path.utf8.count < 400 else { return false }
        let plain: Bool = path.utf8.allSatisfy { isWord($0) || $0 == 47 || $0 == 63 || $0 == 61 || $0 == 38 }
        guard plain else { return false }
        let halves: [Substring] = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let route = String(halves[0])
        let query: String? = halves.count == 2 ? String(halves[1]) : nil
        if route.hasPrefix("room_file/") {
            let bits: [Substring] = route.split(separator: "/", omittingEmptySubsequences: false)
            guard bits.count == 3, query == nil, method == "GET" || method == "POST" else { return false }
            return String(bits[1]) == room && bits[2].utf8.count == 64 && bits[2].utf8.allSatisfy(isHex)
        }
        if route == "room_sync" {
            guard method == "GET", let query else { return false }
            var named = 0
            for pair in query.split(separator: "&", omittingEmptySubsequences: false) {
                let kv: [Substring] = pair.split(separator: "=", omittingEmptySubsequences: false)
                guard kv.count == 2 else { return false }
                if kv[0] == "room" {
                    named += 1
                    if String(kv[1]) != room { return false }
                } else if !["after", "gen", "p", "wait"].contains(String(kv[0])) || !kv[1].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) { return false }
            }
            return named == 1
        }
        // (who is in Messages here, by name: whom he may add from Share)
        if route == "people" { return method == "GET" && query == nil && signed }
        guard method == "POST", query == nil else { return false }
        switch route {
        // (Stop sharing, which the relay takes only from whoever shared it)
        case "room_end": return signed && bodyRoom == room
        case "room_open", "room_send", "room_here", "room_snap", "room_set": return bodyRoom == room
        // (a visitor's own session put out: never this device's sign-in to Messages)
        case "room_leave": return !signed
        default: return false
        }
    }

    /// The seconds a request may take: what the page asks for, between one second and a quarter of an hour (a 100 MB film).
    public static func patience(ms: Double?) -> Double { min(900, max(1, (ms ?? 20_000) / 1000)) }

    /// A file's name as it goes to the share sheet: no folders, nothing hidden, never empty.
    public static func fileName(_ name: String) -> String {
        let last: String = name.split(whereSeparator: { $0 == "/" || $0 == "\\" || $0 == ":" }).last.map(String.init) ?? ""
        let clean = String(last.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }.map(Character.init)).drop { $0 == "." || $0 == " " }
        return clean.isEmpty ? "Design" : String(clean.prefix(120))
    }
}
