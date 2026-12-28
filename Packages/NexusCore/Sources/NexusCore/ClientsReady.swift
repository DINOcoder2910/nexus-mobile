import Foundation

/// What the laptop has ready to send to a client: `clients/<client>/ready.json` (nexus docs/access.md, "Clients and shipping from the phone";
/// clients/ready.rs `ready_note`). The laptop writes it and never reads it back: a press names the sha256 of each installer it shows. Which
/// version waits and what of it already went is the laptop's rule (ready.ts `waitingFor`).
public struct ClientReady: Equatable, Sendable {
    public struct File: Equatable, Sendable, Identifiable {
        public var os: ClientOS
        public var size: Int?
        public var sha256: String
        public var id: String { os.rawValue }
    }
    public struct Build: Equatable, Sendable, Identifiable {
        public var version: String
        public var builtAt: String
        public var title: String
        public var note: String
        public var files: [File]
        public var id: String { version }
        public var date: Date? { Clients.date(builtAt) }
        public var systems: [ClientOS] { files.map(\.os) }
    }
    /// The newest version first.
    public var builds: [Build]
    /// a new version is being made: since when, for which systems
    public var makingSince: Date?
    public var makingFor: [ClientOS] = []
    /// Why the laptop couldn't make one, in words.
    public var problem: String?

    /// `rest`: the systems still to send; `went`: those that went already.
    public struct Waiting: Equatable, Sendable {
        public var build: Build
        public var rest: [ClientOS]
        public var went: [ClientOS]
        /// The version with only the installers that are still to send.
        public var left: Build {
            var b = build
            b.files = b.files.filter { rest.contains($0.os) }
            return b
        }
    }

    /// Nil for no file, a broken one or a newer format. A version that isn't whole is left out: what he can't see he can't send.
    public init?(_ v: JSONValue?) {
        guard let v, v.object != nil, Clients.whole(v, "format") == 1 else { return nil }
        builds = (v["builds"]?.array ?? []).compactMap { b -> Build? in
            let version = Clients.str(b, "version"), all: [JSONValue] = b["files"]?.array ?? []
            let files = all.compactMap { f -> File? in
                let sha = Clients.str(f, "sha256")
                guard let os = ClientOS(rawValue: Clients.str(f, "os")), Self.isSha(sha) else { return nil }
                return File(os: os, size: Clients.whole(f, "size"), sha256: sha)
            }
            guard Clients.version(version) != nil, !files.isEmpty, files.count == all.count, Set(files.map(\.os)).count == files.count else { return nil }
            return Build(version: version, builtAt: Clients.str(b, "builtAt"), title: Clients.str(b, "title"), note: Clients.str(b, "note"),
                         files: files.sorted { $0.os.rawValue < $1.os.rawValue })
        }.sorted { Clients.compareVersions($0.version, $1.version) > 0 }
        if let m = v["making"], m.object != nil {
            makingSince = Clients.date(Clients.str(m, "since"))
            makingFor = (m["os"]?.array ?? []).compactMap { $0.string.flatMap(ClientOS.init(rawValue:)) }
        }
        problem = Clients.some(v, "problem")
    }

    static func isSha(_ s: String) -> Bool { s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }

    /// The version that waits, nil when everything made went out or was passed by.
    public func waiting(at c: Client) -> Waiting? {
        for b in builds {
            func gone(_ os: ClientOS) -> [ClientUpdate] { c.updates.filter { $0.os == os && !($0.withdrawn && $0.sentAt == nil) } }
            let rest = b.systems.filter { os in
                !gone(os).contains { u in
                    let n = Clients.compareVersions(u.version, b.version)
                    return n > 0 || (n == 0 && !u.byHand)
                }
            }
            guard !rest.isEmpty else { continue }
            let went = [ClientOS.macos, .windows].filter { os in !rest.contains(os) && gone(os).contains { $0.version == b.version && !$0.byHand } }
            return Waiting(build: b, rest: rest, went: went)
        }
        return nil
    }

    /// "Mac and Windows"
    public static func words(_ os: [ClientOS]) -> String { [ClientOS.macos, .windows].filter(os.contains).map(\.word).joined(separator: " and ") }
}

extension Client {
    /// Who the newest version went to, whom a new one is offered to first (the laptop's `lastPeople`): `*` for everyone, also before the
    /// first; nobody when it went only to people who are off the app or have beta updates, so he picks.
    public var lastPeople: [String] {
        let sent = updates.filter { !$0.withdrawn && !$0.byHand && $0.people != ["+beta"] }
        guard let top = sent.map(\.version).max(by: { Clients.compareVersions($0, $1) < 0 }) else { return ["*"] }
        let got = Set(sent.filter { $0.version == top }.flatMap(\.people))
        return got.contains("*") ? ["*"] : people.filter { !$0.off && got.contains($0.id) }.map(\.id)
    }
}
