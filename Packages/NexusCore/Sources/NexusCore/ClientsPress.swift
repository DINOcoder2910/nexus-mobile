// A press on a paired iPad or iPhone: making a code, turning one off, letting someone in, changing what they get, ending their access. The
// laptop has the client's key and carries each one out. The contract is nexus docs/access.md, "A press on the iPad";
// Fixtures/shared/press.json holds what both sides must make and read, byte for byte.
//
// A file in the data folder proves nothing, so an ask is signed by a key that never leaves this device's Secure Enclave (the app gives
// `sign` here: Sources/Clients/PressKey.swift) and sealed so that only the paired laptop reads it: a code is short enough to guess from
// anything less. An answer counts only with the signature of the laptop whose QR was scanned.
import CryptoKit
import Foundation

public enum ClientPress {
    /// no client's id starts with `_`
    public static let folder = Clients.folder + "/_press"
    /// The laptop leaves an older ask alone.
    public static let lasts: TimeInterval = 7 * 86_400
    /// How long the laptop's QR lets a device in.
    public static let qrLasts: TimeInterval = 600

    public struct Failure: LocalizedError, Equatable {
        public var errorDescription: String?
        public init(_ words: String) { errorDescription = words }
    }

    // MARK: the laptop, and pairing with it

    /// The laptop's two public keys, as its QR said them: what goes to it is sealed for the one, what it says is checked with the other.
    public struct Laptop: Codable, Equatable, Sendable {
        public var boxPub: Data
        public var signPub: Data
        public var id: String { ClientPress.name("l-", boxPub + signPub) }
        public init(boxPub: Data, signPub: Data) {
            self.boxPub = boxPub
            self.signPub = signPub
        }
    }

    /// What the laptop's QR says: its keys, and a secret that is on its screen and nowhere else.
    public struct Scan: Equatable, Sendable {
        public var laptop: Laptop
        var secret: Data
    }

    static let qrStart = "nexus-press:1:"

    public static func scan(_ text: String) throws -> Scan {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("nexus-press:") else { throw Failure("That isn't the code from Clients on your laptop.") }
        guard t.hasPrefix(qrStart) else { throw Failure("That code is from a newer Nexus. Update Nexus here, then scan it again.") }
        guard let d = unweb(String(t.dropFirst(qrStart.count))), d.count == 80 else { throw Failure("That code didn't scan whole. Try again.") }
        let b = [UInt8](d)
        let laptop = Laptop(boxPub: Data(b[0..<32]), signPub: Data(b[32..<64]))
        guard (try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: laptop.boxPub)) != nil,
              (try? Curve25519.Signing.PublicKey(rawRepresentation: laptop.signPub)) != nil else { throw Failure("That code didn't scan whole. Try again.") }
        return Scan(laptop: laptop, secret: Data(b[64..<80]))
    }

    /// A device's id, from its public key (X9.63, uncompressed).
    public static func device(_ key: Data) -> String { name("d-", key) }

    /// What tells the laptop of this device. Its mac shows that this device saw the QR.
    public static func pair(_ s: Scan, key: Data, name: String, phone: Bool, now: Date, zone: TimeZone = .current) -> ClientWrite {
        let id = device(key)
        let payload = JSONValue.object([
            ("format", .number(1)), ("device", .string(id)), ("name", .string(Clients.clip(name, 60))), ("kind", .string(phone ? "iphone" : "ipad")),
            ("key", .string(key.base64EncodedString())), ("at", .string(Clients.stamp(now, zone))),
        ]).text
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data(("nexus-press/pair\n" + payload).utf8), using: SymmetricKey(data: s.secret)))
        let file = JSONValue.object([("format", .number(1)), ("laptop", .string(s.laptop.id)), ("payload", .string(payload)), ("mac", .string(mac.base64EncodedString()))])
        return ClientWrite(path: "\(folder)/pair/\(id).json", text: file.text + "\n")
    }

    // MARK: an ask

    /// A new link or code. The device makes its id, token and code itself, so it can show them at once; they are never in a file unsealed.
    public struct NewInvite: Equatable, Sendable {
        public var id: String
        public var token: String
        public var code: String
        public var name: String
        public var version: String
        public var changes: [String: ClientMode]
        public var needs: [String: String]
        public var uses: Int?
        public var until: String?
        public var person: String?

        public init(name: String, version: String, changes: [String: ClientMode], needs: [String: String], uses: Int?, until: String?, person: String?) {
            self.name = Clients.clip(name, 60)
            self.version = version
            self.changes = changes
            self.needs = needs
            self.uses = uses
            self.until = until
            self.person = person
            id = "i-" + ClientPress.hex(ClientPress.random(5))
            token = ClientPress.web(ClientPress.random(16))
            let c: [Character] = ClientPress.random(8).map { ClientPress.letters[Int($0 & 31)] }
            code = String(c[0..<4]) + "-" + String(c[4..<8])
        }
    }

    /// A step on a request. Trying a fix isn't one: that opens the app on the laptop.
    public enum Step: String, Codable, Equatable, Sendable { case fix, more, stop, ship, close, done, open }

    /// What can be asked for, as the laptop's own commands take it: five about invitations and access, ten about what goes to a client and
    /// what Claude made for one. He signs the thing itself: the words, a fix's commit, an installer's sha256.
    public enum Act: Equatable, Sendable {
        case invite(NewInvite)
        case turn(invite: String, off: Bool, rev: Int)
        case set(person: String, version: String, changes: [String: ClientMode], needs: [String: String], rev: Int)
        case end(person: String, rev: Int)
        case no(person: String)
        /// `draft`: the one it was
        case send(person: String, text: String, draft: String?)
        /// `text` for `more` only; `state` and `commit` are the request's as he saw them (no commit, no `ship`)
        case work(id: String, Step, text: String?, state: ClientRequest.State, commit: String?)
        case tryout(id: String, commit: String, who: [String], title: String, note: String)
        case tryoutEnd(id: String)
        /// `files`: the sha256 for each system it goes to
        case update(version: String, files: [ClientOS: String], who: [String], title: String, note: String)
        case offer(version: String, ClientOS, sha256: String, who: [String])
        case stop(version: String, ClientOS)
        /// `post`: the one on the board that changes, nil for a new one
        case post(work: String, post: String?, title: String, text: String, note: String)
        case drop(post: String)
        /// `draft`: it was the news draft
        case news(title: String, text: String, draft: Bool)

        var word: String {
            switch self { case .invite: return "invite"; case .turn: return "inviteSet"; case .set: return "set"; case .end: return "end"; case .no: return "no"
            case .send: return "send"; case .work: return "work"; case .tryout: return "tryout"; case .tryoutEnd: return "tryoutEnd"; case .update: return "update"
            case .offer: return "offer"; case .stop: return "stop"; case .post: return "post"; case .drop: return "drop"; case .news: return "news" }
        }
        var args: JSONValue {
            func modes(_ m: [String: ClientMode]) -> JSONValue { .object(m.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value.rawValue)) }) }
            // (only for what is changed: the laptop takes no more than that either)
            func needed(_ n: [String: String], _ m: [String: ClientMode]) -> JSONValue { .object(n.filter { m[$0.key] != nil }.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }) }
            func rev(_ n: Int) -> JSONValue { .number(Double(n)) }
            func or(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
            func all(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }
            switch self {
            case .invite(let i):
                return .object([
                    ("id", .string(i.id)), ("name", .string(i.name)), ("version", .string(i.version)), ("changes", modes(i.changes)), ("needs", needed(i.needs, i.changes)),
                    ("uses", i.uses.map { .number(Double($0)) } ?? .null), ("until", i.until.map { .string($0) } ?? .null), ("person", i.person.map { .string($0) } ?? .null),
                    ("token", .string(i.token)), ("code", .string(i.code)),
                ])
            case .turn(let id, let off, let n): return .object([("id", .string(id)), ("off", .bool(off)), ("rev", rev(n))])
            case .set(let p, let v, let c, let n, let r): return .object([("person", .string(p)), ("version", .string(v)), ("changes", modes(c)), ("needs", needed(n, c)), ("rev", rev(r))])
            case .end(let p, let n): return .object([("person", .string(p)), ("rev", rev(n))])
            case .no(let p): return .object([("person", .string(p))])
            case .send(let p, let t, let d): return .object([("person", .string(p)), ("text", .string(t)), ("draft", or(d))])
            case .work(let id, let step, let t, let st, let c):
                return .object([("id", .string(id)), ("text", step == .more ? or(t) : .null), ("state", .string(st.rawValue)), ("commit", or(c)), ("act", .string(step.rawValue))])
            case .tryout(let id, let c, let w, let t, let n):
                return .object([("id", .string(id)), ("commit", .string(c)), ("for", all(w)), ("title", .string(t)), ("note", .string(n))])
            case .tryoutEnd(let id): return .object([("id", .string(id))])
            case .update(let v, let f, let w, let t, let n):
                let files: [(String, JSONValue)] = f.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key.rawValue, .string($0.value)) }
                return .object([("version", .string(v)), ("files", .object(files)), ("for", all(w)), ("title", .string(t)), ("note", .string(n))])
            case .offer(let v, let os, let sha, let w): return .object([("version", .string(v)), ("os", .string(os.rawValue)), ("sha256", .string(sha)), ("for", all(w))])
            case .stop(let v, let os): return .object([("version", .string(v)), ("os", .string(os.rawValue))])
            case .post(let w, let id, let t, let x, let n):
                return .object([("work", .string(w)), ("id", or(id)), ("title", .string(t)), ("text", .string(x)), ("note", .string(n))])
            case .drop(let id): return .object([("id", .string(id))])
            case .news(let t, let x, let d): return .object([("title", .string(t)), ("text", .string(x)), ("draft", .bool(d))])
            }
        }
        /// what it is about: the invitation, the person, the request, the version ("1.4.0-macos" for one system's), the post ("" for news)
        public var about: String {
            switch self {
            case .invite(let i): return i.id
            case .turn(let id, _, _): return id
            case .set(let p, _, _, _, _): return p
            case .end(let p, _): return p
            case .no(let p): return p
            case .send(let p, _, _): return p
            case .work(let id, _, _, _, _), .tryout(let id, _, _, _, _), .tryoutEnd(let id): return id
            case .update(let v, _, _, _, _): return v
            case .offer(let v, let os, _, _), .stop(let v, let os): return "\(v)-\(os.rawValue)"
            case .post(let w, let id, _, _, _): return id ?? w
            case .drop(let id): return id
            case .news: return ""
            }
        }
        var rev: Int {
            switch self { case .turn(_, _, let n): return n; case .set(_, _, _, _, let n): return n; case .end(_, let n): return n; default: return 0 }
        }
    }

    /// One ask, ready to be signed: `toSign` is the exact text's bytes.
    public struct Ask: Equatable, Sendable {
        public var id: String
        var laptop: Laptop
        var device: String
        var payload: String
        public var toSign: Data { Data(("nexus-press/ask\n" + payload).utf8) }

        public init(_ act: Act, client: String, laptop: Laptop, device: String, now: Date, zone: TimeZone = .current) {
            let id = ClientPress.hex(ClientPress.random(16))
            let words = JSONValue.object([
                ("format", .number(1)), ("id", .string(id)), ("laptop", .string(laptop.id)), ("device", .string(device)), ("at", .string(Clients.stamp(now, zone))),
                ("client", .string(client)), ("do", .string(act.word)), ("args", act.args),
            ])
            self.init(id: id, laptop: laptop, device: device, payload: words.text)
        }
        init(id: String, laptop: Laptop, device: String, payload: String) {
            self.id = id
            self.laptop = laptop
            self.device = device
            self.payload = payload
        }

        /// The file for the laptop: what was signed and its signature (r and s, 64 bytes), sealed with a key made for this ask alone.
        public func sealed(_ signature: Data) throws -> ClientWrite { try sealed(signature, by: Curve25519.KeyAgreement.PrivateKey()) }

        func sealed(_ signature: Data, by once: Curve25519.KeyAgreement.PrivateKey) throws -> ClientWrite {
            guard signature.count == 64 else { throw Failure("This device couldn't sign that.") }
            let epk = once.publicKey.rawRepresentation
            let shared = try once.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: laptop.boxPub))
            let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: epk + laptop.boxPub, sharedInfo: Data("nexus-press/ask".utf8), outputByteCount: 32)
            let inside = JSONValue.object([("payload", .string(payload)), ("sig", .string(signature.base64EncodedString()))]).text
            // (a zero nonce: the key is used this once)
            let box = try ChaChaPoly.seal(Data(inside.utf8), using: key, nonce: ChaChaPoly.Nonce(data: Data(count: 12)), authenticating: Data("\(laptop.id)\n\(device)\n\(id)".utf8))
            let file = JSONValue.object([
                ("format", .number(1)), ("laptop", .string(laptop.id)), ("device", .string(device)), ("epk", .string(epk.base64EncodedString())),
                ("box", .string((box.ciphertext + box.tag).base64EncodedString())),
            ])
            return ClientWrite(path: "\(folder)/ask/\(id).json", text: file.text + "\n")
        }
    }

    // MARK: the laptop's answer

    public struct Answer: Equatable, Sendable {
        public enum State: String, Codable, Sendable { case done, refused, paired, removed }
        public var state: State
        public var why: String?
        public var at: Date
    }

    public static func answerPath(_ to: String) -> String { "\(folder)/done/\(to).json" }

    /// What the laptop said to an ask, or to this device (`to`). nil unless it is that laptop's own word on that very thing.
    public static func answer(_ text: String, from laptop: Laptop, to: String) -> Answer? {
        guard let file = try? JSONValue.parse(text), let payload = file["payload"]?.string, let sig = Data(base64Encoded: Clients.str(file, "sig")),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: laptop.signPub), key.isValidSignature(sig, for: Data(("nexus-press/done\n" + payload).utf8)),
              let p = try? JSONValue.parse(payload), Clients.whole(p, "format") == 1, Clients.str(p, "laptop") == laptop.id, Clients.str(p, "for") == to,
              let state = Answer.State(rawValue: Clients.str(p, "state")), let at = Clients.date(Clients.str(p, "at")) else { return nil }
        // (one for a device never stands for one to an ask)
        guard to.hasPrefix("d-") == (state == .paired || state == .removed) else { return nil }
        return Answer(state: state, why: Clients.some(p, "why"), at: at)
    }

    public static func answer(in data: URL, from laptop: Laptop, to: String) -> Answer? {
        guard let text = try? String(contentsOf: data.appendingPathComponent(answerPath(to)), encoding: .utf8) else { return nil }
        return answer(text, from: laptop, to: to)
    }

    // MARK: bytes

    static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static func random(_ n: Int) -> Data { SymmetricKey(size: SymmetricKeySize(bitCount: n * 8)).withUnsafeBytes { Data($0) } }
    static func hex<B: Sequence>(_ b: B) -> String where B.Element == UInt8 { b.map { String(format: "%02x", $0) }.joined() }
    static func name(_ start: String, _ bytes: Data) -> String { start + String(hex(SHA256.hash(data: bytes)).prefix(24)) }
    static func web(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    static func unweb(_ s: String) -> Data? {
        let t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: t + String(repeating: "=", count: (4 - t.count % 4) % 4))
    }
}

/// A press he made on this device, kept here until its answer has been read and for a while after: the laptop clears its answers away. A
/// new code's token and code are not in it: they are in the keychain.
public struct ClientPressed: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case waiting, done, refused, late }
    public enum Kind: String, Codable, Sendable {
        case invite, on, off, set, end, no
        case send, work, tryout, tryoutEnd, update, offer, stop, post, drop, news
        /// one of the five about invitations and access
        public var isAccess: Bool { switch self { case .invite, .on, .off, .set, .end, .no: return true; default: return false } }
    }
    public var id: String
    public var client: String
    public var kind: Kind
    /// what it is about (`ClientPress.Act.about`), and for an invitation or a person the rev of it that he saw
    public var about: String
    public var rev: Int
    /// "Make a code for Ravi"
    public var words: String
    /// a new invitation as its row shows it until the laptop has written it: whose it is, its name, "Everyday, with 1 change"
    public var person: String?
    public var name: String?
    public var gets: String?
    /// what he sent, so a refused one is there to change and send again: a message's words, a change he asked for, a note; and a title
    public var text: String?
    public var title: String?
    /// his note on a post
    public var note: String?
    /// the draft a message was, or "draft" for the news draft
    public var draft: String?
    /// what he did to a request
    public var step: ClientPress.Step?
    /// the systems an update went for
    public var systems: [String]?
    /// what was there when he pressed (`ClientPressed.seen`): what the laptop makes of it is something else
    public var seen: [String]?
    public var at: Date
    public var state = State.waiting
    public var why: String?
    public var answered: Date?
    /// he has read that it was refused
    public var read = false

    public init(_ ask: ClientPress.Ask, _ act: ClientPress.Act, client: String, words: String, gets: String? = nil, seen: [String]? = nil, now: Date) {
        id = ask.id
        self.client = client
        about = act.about
        rev = act.rev
        self.words = words
        at = now
        self.seen = seen
        switch act {
        case .invite(let i):
            kind = .invite
            person = i.person
            name = i.name
            self.gets = gets
        case .turn(_, let off, _): kind = off ? .off : .on
        case .set: kind = .set
        case .end: kind = .end
        case .no: kind = .no
        case .send(_, let t, let d): (kind, text, draft) = (.send, t, d)
        case .work(_, let s, let t, _, _): (kind, step, text) = (.work, s, t)
        case .tryout(_, _, _, let t, let n): (kind, title, text) = (.tryout, t, n)
        case .tryoutEnd: kind = .tryoutEnd
        case .update(_, let f, _, let t, let n): (kind, title, text, systems) = (.update, t, n, f.keys.map(\.rawValue).sorted())
        case .offer: kind = .offer
        case .stop: kind = .stop
        case .post(_, _, let t, let x, let n): (kind, title, text, note) = (.post, t, x, n)
        case .drop: kind = .drop
        case .news(let t, let x, let d): (kind, title, text, draft) = (.news, t, x, d ? "draft" : nil)
        }
    }

    /// The press with the laptop's answer in it. Without one for longer than the laptop takes an ask, it never will be carried out.
    public func taking(_ a: ClientPress.Answer?, now: Date) -> ClientPressed {
        guard state == .waiting || state == .late else { return self }
        var p = self
        if let a {
            p.state = a.state == .done ? .done : .refused
            p.why = a.why
            p.answered = a.at
        } else if now.timeIntervalSince(at) > ClientPress.lasts + 3600 {
            p.state = .late
        }
        return p
    }

    /// Whether what it is about has to wait: the laptop hasn't answered, or it has and what it wrote hasn't come here yet. Another press
    /// before that would be refused, since it says what was seen.
    public func holds(_ a: ClientAccess) -> Bool {
        guard kind.isAccess else { return false }
        if state == .waiting { return true }
        guard state == .done else { return false }
        switch kind {
        case .invite: return a.invite(about) == nil
        case .on, .off: return a.invite(about).map { $0.rev <= rev } ?? false
        case .set, .end: return a.person(about).map { $0.rev <= rev } ?? false
        case .no:
            guard let p = a.person(about), p.state == .asked else { return false }
            // (they can ask again: a later ask is a new one)
            return p.askedAt.map { $0 <= at } ?? true
        default: return false
        }
    }

    /// What the laptop did came by another way, or not at all: after this long its answer alone is enough.
    static let slow: TimeInterval = 3600

    /// As `holds(_: ClientAccess)`, for the others: waiting for the laptop, or done there and not in the client's files here yet. A message is
    /// `unsent`'s, since the same words can be sent twice. `seen` is what was there when he pressed.
    public func holds(_ c: Client, request: ClientRequest? = nil, now: Date = Date()) -> Bool {
        if kind.isAccess { return holds(c.access) }
        if state == .waiting { return true }
        guard state == .done, now.timeIntervalSince(answered ?? at) < Self.slow else { return false }
        return Self.seen(kind, about, c, request) == (seen ?? [])
    }

    /// What there is now of a thing a press is about, as far as the press changes it. Kept with the press, and held against later.
    public static func seen(_ kind: Kind, _ about: String, _ c: Client, _ r: ClientRequest? = nil) -> [String] {
        switch kind {
        case .work: return r.map { [$0.state.rawValue, $0.changedAt, $0.fix?.commit ?? ""] } ?? []
        case .tryout, .tryoutEnd: return r?.tryout.map { [$0.id, $0.state.rawValue, $0.at] } ?? []
        case .update: return c.updates.filter { $0.version == about && !$0.withdrawn }.map { "\($0.id) \($0.at)" }
        case .offer, .stop: return c.updates.filter { $0.id == about }.map { "\($0.people.sorted()) \($0.withdrawn)" }
        case .post, .drop: return (c.board?.asks ?? []).filter { $0.id == about || $0.work == about }.map { "\($0.id) \($0.title)\n\($0.text)\n\($0.note ?? "")" }
        case .news: return (c.board?.news ?? []).map(\.id)
        case .send, .invite, .on, .off, .set, .end, .no: return []
        }
    }

    /// His own messages in a talk, which a new one is told from.
    public static func seen(_ talk: [ClientTalkItem]) -> [String] { talk.filter { $0.from == .me }.map(\.id) }

    /// The messages he sent from here that aren't in the talk yet, in the order he sent them: each one there stands for one press, so the
    /// same words sent twice are two, and none shows twice.
    public static func unsent(_ all: [ClientPressed], _ talk: [ClientTalkItem], client: String, person: String, now: Date = Date()) -> [ClientPressed] {
        var taken: Set<String> = []
        return all.filter { $0.kind == .send && $0.client == client && $0.about == person && ($0.state == .waiting || $0.state == .done) }.sorted { $0.at < $1.at }.filter { p in
            let had = Set(p.seen ?? [])
            if let there = talk.first(where: { $0.from == .me && $0.kind == .message && $0.text == p.text && !had.contains($0.id) && !taken.contains($0.id) }) {
                taken.insert(there.id)
                return false
            }
            return p.state == .waiting || now.timeIntervalSince(p.answered ?? p.at) < slow
        }
    }
}
