#if targetEnvironment(simulator)
import CryptoKit
import Foundation
import NexusCore

/// The simulator's Secure Enclave and laptop, for the UI tests. This whole file is only in a build for the simulator: an app on a real iPad
/// has no key but the Enclave's (PressKey.swift).
/// The laptop answers after a moment, and does what was asked in the sample's files. With `-NexusTestPressAway` it lets the device in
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
        // and a message to Ravi
        if case .send(let p, _, _) = act, p == "ravi" { return say(id, "refused", "Ravi's app can't take messages yet.", after: 2, store) {} }
        let kind = ClientPressed(ClientPress.Ask(act, client: client, laptop: laptop, device: "", now: Date()), act, client: client, words: "", now: Date()).kind
        if !kind.isAccess {
            return say(id, "done", nil, after: 2, store) { send(act, store.folder.appendingPathComponent("\(Clients.folder)/\(client)")) }
        }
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
        default: return was
        }
    }

    // MARK: what goes to a client, and Claude's work

    private static func send(_ act: ClientPress.Act, _ dir: URL) {
        let now: JSONValue = .string(ISO8601DateFormatter().string(from: Date()))
        let id = "\(Int64(Date().timeIntervalSince1970 * 1000))-\(String(format: "%06x", Int.random(in: 0..<0x1000000)))"
        func s(_ t: String) -> JSONValue { .string(t) }
        func all(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }
        func text(_ file: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)) ?? "" }
        func write(_ file: String, _ t: String) { try? Data(t.utf8).write(to: dir.appendingPathComponent(file)) }
        /// every line of a file, changed where it is the one; and lines after them
        func lines(_ file: String, adding: [JSONValue] = [], _ change: (JSONValue) -> JSONValue) {
            let was: [JSONValue] = text(file).split(separator: "\n").compactMap { try? JSONValue.parse(String($0)) }
            write(file, (was.map(change) + adding).map { $0.text + "\n" }.joined())
        }
        func board(_ part: String, _ change: ([JSONValue]) -> [JSONValue]) {
            guard let b = try? JSONValue.parse(text("board.json")) else { return }
            write("board.json", b.setting(part, .array(change(b[part]?.array ?? []))).text)
        }
        switch act {
        case .send(let person, let words, let draft):
            lines("\(person)/talk.jsonl", adding: [.object([("id", s(id)), ("from", s("me")), ("at", now), ("kind", s("message")), ("text", s(words)), ("state", s("sent"))])]) { $0 }
            if let draft { try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(person)/drafts/\(draft).json")) }
        case .work(let work, let step, _, _, _):
            let to: ClientRequest.State
            switch step {
            case .fix, .more: to = .queued
            case .ship: to = .shipping
            case .done: to = .shipped
            case .close: to = .closed
            case .stop, .open: to = .asked
            }
            lines("work.jsonl") { $0["id"]?.string == work ? $0.setting("state", s(to.rawValue)).setting("changedAt", now) : $0 }
        case .tryout(let work, _, let who, let title, let note):
            let t: JSONValue = .object([("id", s("t-" + id)), ("state", s("making")), ("title", s(title)), ("note", s(note)), ("for", all(who)), ("at", now)])
            lines("work.jsonl") { $0["id"]?.string == work ? $0.setting("tryout", t) : $0 }
        case .tryoutEnd(let work):
            lines("work.jsonl") { w in
                guard w["id"]?.string == work, let t = w["tryout"] else { return w }
                return w.setting("tryout", t.setting("state", s("ended")))
            }
        case .update(let version, let files, let who, let title, let note):
            let new: [JSONValue] = files.map { os, sha in
                .object([("version", s(version)), ("os", s(os.rawValue)), ("title", s(title)), ("note", s(note)), ("for", all(who)), ("at", now), ("sha256", s(sha)), ("how", s("link")), ("state", s("sent")), ("sentAt", now)])
            }
            lines("updates.jsonl", adding: new) { $0 }
            write("ready.json", #"{"format":1,"at":"","builds":[],"making":null,"problem":null}"#)
        case .offer(let version, let os, _, let who):
            lines("updates.jsonl") { u in
                guard u["version"]?.string == version, u["os"]?.string == os.rawValue else { return u }
                let had: [String] = (u["for"]?.array ?? []).compactMap(\.string)
                return u.setting("for", all(who.contains("*") || had.contains("*") ? ["*"] : had + who.filter { !had.contains($0) })).setting("withdrawn", .bool(false))
            }
        case .stop(let version, let os):
            lines("updates.jsonl") { $0["version"]?.string == version && $0["os"]?.string == os.rawValue ? $0.setting("withdrawn", .bool(true)) : $0 }
        case .post(let work, let post, let title, let words, let note):
            let words: [(String, JSONValue)] = [("title", s(title)), ("text", s(words)), ("note", note.isEmpty ? .null : s(note))]
            board("asks") { asks in
                guard let post else { return asks + [.object([("id", s(id)), ("work", s(work)), ("at", now), ("state", s("asked")), ("votes", .number(1)), ("by", .array([]))] + words)] }
                return asks.map { a in a["id"]?.string == post ? words.reduce(a) { $0.setting($1.0, $1.1) } : a }
            }
        case .drop(let post): board("asks") { $0.filter { $0["id"]?.string != post } }
        case .news(let title, let words, let draft):
            board("news") { $0 + [.object([("id", s(id)), ("title", s(title)), ("text", s(words)), ("at", now)])] }
            if draft { try? FileManager.default.removeItem(at: dir.appendingPathComponent("news-draft.json")) }
        case .invite, .turn, .set, .end, .no: break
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
