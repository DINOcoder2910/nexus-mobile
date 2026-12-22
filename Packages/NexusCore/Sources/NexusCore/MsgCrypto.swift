// Nexus Messages' end-to-end encryption on the iPad and iPhone, in CryptoKit: the same as the laptop's nexus core/src/msgcrypto.rs
// (golden vectors in MsgCryptoTests, also pinned there). Each device has an X25519 key; a message is sealed once with
// ChaCha20-Poly1305 under a random key, and that key is wrapped for every reader device with a key from
// HKDF-SHA256(ECDH, salt: the message id, info: "nexus-msg-wrap|<from device>|<to device>"). Both seals are bound to the header
// "nexus-msg|<conversation>|<message id>|<from device>". A sealed thing is base64(nonce 12 bytes, ciphertext, tag 16 bytes).
// A file is sealed with its own key (AAD "nexus-blob"); the key travels inside the message that names it.
import CryptoKit
import Foundation

public enum MsgCrypto {
    public struct Failure: Error, CustomStringConvertible {
        public var description: String
        public init(_ d: String) { description = d }
    }

    public static func newSecret() -> Data { Curve25519.KeyAgreement.PrivateKey().rawRepresentation }
    public static func randomB64(_ n: Int) -> String {
        SymmetricKey(size: SymmetricKeySize(bitCount: n * 8)).withUnsafeBytes { Data($0) }.base64EncodedString()
    }
    public static func publicOf(_ secret: Data) throws -> String {
        try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secret).publicKey.rawRepresentation.base64EncodedString()
    }
    public static func header(_ conv: String, _ msgId: String, _ fromDev: String) -> String { "nexus-msg|\(conv)|\(msgId)|\(fromDev)" }

    static func key32(_ b64: String) throws -> Data {
        guard let d = Data(base64Encoded: b64.trimmingCharacters(in: .whitespaces)), d.count == 32 else { throw Failure("a key that isn't 32 bytes of base64") }
        return d
    }
    static func wrapKey(_ mine: Data, _ theirs: Data, _ msgId: String, _ fromDev: String, _ toDev: String) throws -> SymmetricKey {
        let me = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: mine)
        let shared = try me.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs))
        let ikm = shared.withUnsafeBytes { SymmetricKey(data: Data($0)) }
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: Data(msgId.utf8), info: Data("nexus-msg-wrap|\(fromDev)|\(toDev)".utf8), outputByteCount: 32)
    }
    static func sealWith(_ key: SymmetricKey, _ aad: String, _ plain: Data) throws -> String {
        let out: Data = try ChaChaPoly.seal(plain, using: key, authenticating: Data(aad.utf8)).combined
        return out.base64EncodedString()
    }
    static func openWith(_ key: SymmetricKey, _ aad: String, _ sealed: String) throws -> Data {
        guard let d = Data(base64Encoded: sealed.trimmingCharacters(in: .whitespaces)), d.count >= 28 else { throw Failure("too short") }
        do { return try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: d), using: key, authenticating: Data(aad.utf8)) }
        catch { throw Failure("it doesn't open with this device's key") }
    }

    /// Seal `plain` from this device for the readers (device id, public key as base64): the body, and the key wrapped per reader.
    public static func seal(secret: Data, fromDev: String, conv: String, msgId: String, readers: [(String, String)], plain: Data) throws -> (body: String, keys: [(String, String)]) {
        let aad = header(conv, msgId, fromDev)
        let mk = SymmetricKey(size: .bits256)
        let body = try sealWith(mk, aad, plain)
        let mkData = mk.withUnsafeBytes { Data($0) }
        var keys: [(String, String)] = []
        for (dev, pk) in readers {
            let wk = try wrapKey(secret, key32(pk), msgId, fromDev, dev)
            keys.append((dev, try sealWith(wk, aad, mkData)))
        }
        return (body, keys)
    }

    /// Open a message sealed for this device by `fromDev`, whose public key is `fromPub`.
    public static func open(secret: Data, myDev: String, fromDev: String, fromPub: String, conv: String, msgId: String, body: String, wrapped: String) throws -> Data {
        let aad = header(conv, msgId, fromDev)
        let wk = try wrapKey(secret, key32(fromPub), msgId, fromDev, myDev)
        let mk = try openWith(wk, aad, wrapped)
        guard mk.count == 32 else { throw Failure("a message key of the wrong length") }
        return try openWith(SymmetricKey(data: mk), aad, body)
    }

    /// Sealed with a key both sides already have (32 bytes), bound to `aad`: a shared design's changes, title and link (StudioRooms;
    /// msgcrypto.rs `seal_in`, `open_in`).
    public static func sealIn(key: Data, aad: String, plain: Data) throws -> String {
        guard key.count == 32 else { throw Failure("a key of the wrong length") }
        return try sealWith(SymmetricKey(data: key), aad, plain)
    }
    public static func openIn(key: Data, aad: String, sealed: String) throws -> Data {
        guard key.count == 32 else { throw Failure("a key of the wrong length") }
        return try openWith(SymmetricKey(data: key), aad, sealed)
    }
    public static func sha256(_ words: String) -> Data { Data(SHA256.hash(data: Data(words.utf8))) }

    public static func sealBlob(keyB64: String, plain: Data) throws -> Data {
        guard let d = Data(base64Encoded: try sealWith(SymmetricKey(data: key32(keyB64)), "nexus-blob", plain)) else { throw Failure("sealing") }
        return d
    }
    public static func openBlob(keyB64: String, sealed: Data) throws -> Data {
        try openWith(SymmetricKey(data: key32(keyB64)), "nexus-blob", sealed.base64EncodedString())
    }

    /// Two people's safety number: 12 groups of 5 digits, the same on both sides, from all of both people's device keys.
    public static func safetyNumber(_ a: [String], _ b: [String]) -> String {
        func side(_ keys: [String]) -> [UInt8] { Array(SHA256.hash(data: Data(keys.sorted().joined(separator: ",").utf8))) }
        var x = side(a)
        var y = side(b)
        if y.lexicographicallyPrecedes(x) { swap(&x, &y) }
        let d: [UInt8] = Array(SHA256.hash(data: Data(x + y)))
        let d2: [UInt8] = Array(SHA256.hash(data: Data(d)))
        let all: [UInt8] = d + d2
        var groups: [String] = []
        var i = 0
        while groups.count < 12 {
            var n: UInt64 = 0
            for b in all[i..<(i + 5)] { n = n * 256 + UInt64(b) }
            groups.append(String(format: "%05llu", n % 100_000))
            i += 5
        }
        return groups.joined(separator: " ")
    }
}
