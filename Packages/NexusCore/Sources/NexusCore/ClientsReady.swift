import Foundation

/// What the laptop has ready to send to a client: `clients/<client>/ready.json` (nexus docs/access.md, "Clients and shipping from the phone").
/// The laptop writes it and never reads it back; it is only for showing here, and a press names the sha256 of each installer it shows.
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
        public var commit: String
        public var title: String
        public var note: String
        public var files: [File]
        public var id: String { version }
        public var date: Date? { Clients.date(builtAt) }
        /// "Mac and Windows"
        public var systems: String { files.map(\.os.word).joined(separator: " and ") }
    }
    /// A version being made now.
    public struct Making: Equatable, Sendable {
        public var since: String
        public var os: ClientOS?
        public var version: String
        public var date: Date? { Clients.date(since) }
    }
    public var at: String
    /// The newest version first.
    public var builds: [Build]
    public var making: Making?
    /// Why the laptop couldn't make one, in words.
    public var problem: String?
    public var isEmpty: Bool { builds.isEmpty && making == nil && problem == nil }

    /// Nil for no file, a broken one or a newer format. A version that isn't whole is left out: what he can't see he can't send.
    public init?(_ v: JSONValue?) {
        guard let v, v.object != nil, Clients.whole(v, "format") == 1 else { return nil }
        at = Clients.str(v, "at")
        builds = (v["builds"]?.array ?? []).compactMap { b -> Build? in
            let version = Clients.str(b, "version"), all: [JSONValue] = b["files"]?.array ?? []
            let files = all.compactMap { f -> File? in
                let sha = Clients.str(f, "sha256")
                guard let os = ClientOS(rawValue: Clients.str(f, "os")), Self.isSha(sha) else { return nil }
                return File(os: os, size: Clients.whole(f, "size"), sha256: sha)
            }
            guard Clients.version(version) != nil, !files.isEmpty, files.count == all.count, Set(files.map(\.os)).count == files.count else { return nil }
            return Build(version: version, builtAt: Clients.str(b, "builtAt"), commit: Clients.str(b, "commit"), title: Clients.str(b, "title"), note: Clients.str(b, "note"),
                         files: files.sorted { $0.os.rawValue < $1.os.rawValue })
        }.sorted { Clients.compareVersions($0.version, $1.version) > 0 }
        if let m = v["making"], m.object != nil {
            making = Making(since: Clients.str(m, "since"), os: ClientOS(rawValue: Clients.str(m, "os")), version: Clients.str(m, "version"))
        }
        problem = Clients.some(v, "problem")
    }

    static func isSha(_ s: String) -> Bool { s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
}
