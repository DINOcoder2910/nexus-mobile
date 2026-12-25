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

    /// The five things that can be asked for, as the laptop's own commands take them.
    public enum Act: Equatable, Sendable {
        case invite(NewInvite)
        case turn(invite: String, off: Bool, rev: Int)
        case set(person: String, version: String, changes: [String: ClientMode], needs: [String: String], rev: Int)
        case end(person: String, rev: Int)
        case no(person: String)

        var word: String {
            switch self { case .invite: return "invite"; case .turn: return "inviteSet"; case .set: return "set"; case .end: return "end"; case .no: return "no" }
        }
        var args: JSONValue {
            func modes(_ m: [String: ClientMode]) -> JSONValue { .object(m.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value.rawValue)) }) }
            // (only for what is changed: the laptop takes no more than that either)
            func needed(_ n: [String: String], _ m: [String: ClientMode]) -> JSONValue { .object(n.filter { m[$0.key] != nil }.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }) }
            func rev(_ n: Int) -> JSONValue { .number(Double(n)) }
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
            }
        }
        /// the invitation or the person it is about
        public var about: String {
            switch self { case .invite(let i): return i.id; case .turn(let id, _, _): return id; case .set(let p, _, _, _, _): return p; case .end(let p, _): return p; case .no(let p): return p }
        }
        var rev: Int {
            switch self { case .turn(_, _, let n): return n; case .set(_, _, _, _, let n): return n; case .end(_, let n): return n; case .invite, .no: return 0 }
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
    public enum Kind: String, Codable, Sendable { case invite, on, off, set, end, no }
    public var id: String
    public var client: String
    public var kind: Kind
    /// the invitation or the person, and the rev of it that he saw
    public var about: String
    public var rev: Int
    /// "Make a code for Ravi"
    public var words: String
    /// a new invitation as its row shows it until the laptop has written it: whose it is, its name, "Everyday, with 1 change"
    public var person: String?
    public var name: String?
    public var gets: String?
    public var at: Date
    public var state = State.waiting
    public var why: String?
    public var answered: Date?
    /// he has read that it was refused
    public var read = false

    public init(_ ask: ClientPress.Ask, _ act: ClientPress.Act, client: String, words: String, gets: String? = nil, now: Date) {
        id = ask.id
        self.client = client
        about = act.about
        rev = act.rev
        self.words = words
        at = now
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
        }
    }
}
