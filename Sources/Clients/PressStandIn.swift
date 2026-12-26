#if targetEnvironment(simulator)
import CryptoKit
import Foundation
import NexusCore

/// The simulator's Secure Enclave and laptop, for the UI tests. This whole file is only in a build for the simulator: an app on a real iPad
/// has no key but the Enclave's (PressKey.swift).
/// The laptop answers after a moment, and does what was asked in the sample's `access.json`. With `-NexusTestPressAway` it lets the device in
/// and then answers nothing, as a laptop that is off.
@MainActor
enum PressStandIn {
    static let away = ProcessInfo.processInfo.arguments.contains("-NexusTestPressAway")
    private static let box = Curve25519.KeyAgreement.PrivateKey()
    private static let signs = Curve25519.Signing.PrivateKey()
    private static var laptop: ClientPress.Laptop { .init(boxPub: box.publicKey.rawRepresentation, signPub: signs.publicKey.rawRepresentation) }

    nonisolated static func makeKey() -> (kept: Data, pub: Data) {
        let k = P256.Signing.PrivateKey()
        return (k.rawRepresentation, k.publicKey.x963Representation)
    }
    nonisolated static func sign(_ data: Data, with kept: Data) throws -> Data { try P256.Signing.PrivateKey(rawRepresentation: kept).signature(for: data).rawRepresentation }

    /// what its screen shows
    static var qr: String {
        let secret: Data = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let bytes: Data = laptop.boxPub + laptop.signPub + secret
        let text = bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        return "nexus-press:1:" + text.replacingOccurrences(of: "=", with: "")
    }

    static func paired(_ device: String, _ store: NexusStore) { say(device, "paired", nil, after: 2, store) {} }

    static func asked(_ id: String, _ act: ClientPress.Act, _ client: String, _ store: NexusStore) {
        guard !away else { return }
        let file = store.folder.appendingPathComponent("\(Clients.folder)/\(client)/access.json")
        // letting Lena back in is what this laptop says no to
        if case .set(let p, _, _, _, _) = act, p == "p-7d02" { return say(id, "refused", "Changed on the laptop since.", after: 2, store) {} }
        say(id, "done", nil, after: 2, store) {
            guard let text = try? String(contentsOf: file, encoding: .utf8), let was = try? JSONValue.parse(text) else { return }
            try? Data(did(act, was).text.utf8).write(to: file)
        }
    }

    private static func did(_ act: ClientPress.Act, _ was: JSONValue) -> JSONValue {
        func modes(_ m: [String: ClientMode]) -> JSONValue { .object(m.map { ($0.key, .string($0.value.rawValue)) }) }
        func person(_ id: String, _ rev: Int, _ set: [(String, JSONValue)]) -> JSONValue {
            var p: JSONValue = was["people"]?[id] ?? .object([("needs", .object([]))])
            for (k, v) in set + [("rev", .number(Double(rev + 1)))] { p = p.setting(k, v) }
            return was.setting("people", (was["people"] ?? .object([])).setting(id, p))
        }
        let invites: [JSONValue] = was["invites"]?.array ?? []
        switch act {
        case .invite(let i):
            let line: JSONValue = .object([
                ("id", .string(i.id)), ("name", .string(i.name)), ("rev", .number(1)), ("version", .string(i.version)), ("changes", modes(i.changes)), ("needs", .object([])),
                ("person", i.person.map { .string($0) } ?? .null), ("uses", i.uses.map { .number(Double($0)) } ?? .null), ("until", i.until.map { .string($0) } ?? .null),
                ("off", .bool(false)), ("at", .string(ISO8601DateFormatter().string(from: Date()))),
            ])
            return was.setting("invites", .array(invites + [line]))
        case .turn(let id, let off, let rev):
            let next: [JSONValue] = invites.map { i in
                guard i["id"]?.string == id else { return i }
                return i.setting("off", .bool(off)).setting("rev", .number(Double(rev + 1)))
            }
            return was.setting("invites", .array(next))
        case .set(let id, let version, let changes, _, let rev): return person(id, rev, [("version", .string(version)), ("changes", modes(changes)), ("state", .string("in"))])
        case .end(let id, let rev): return person(id, rev, [("state", .string("ended"))])
        case .no: return was
        }
    }

    /// The laptop's signed answer, written as a sync brings it.
    private static func say(_ to: String, _ state: String, _ why: String?, after seconds: Double, _ store: NexusStore, first: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            first()
            var p: [(String, JSONValue)] = [("format", .number(1)), ("laptop", .string(laptop.id)), ("for", .string(to)), ("state", .string(state))]
            if let why { p.append(("why", .string(why))) }
            p.append(("at", .string(ISO8601DateFormatter().string(from: Date()))))
            let payload = JSONValue.object(p).text
            guard let sig = try? signs.signature(for: Data(("nexus-press/done\n" + payload).utf8)) else { return }
            let file: JSONValue = .object([("payload", .string(payload)), ("sig", .string(sig.base64EncodedString()))])
            let url = store.folder.appendingPathComponent(ClientPress.answerPath(to))
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(file.text.utf8).write(to: url)
            SharedBackend.shared.changed([Clients.folder])
            await ClientsLibrary.shared.load(store.folder)
        }
    }
}
#endif
