import Foundation

/// A finished version that waits for his Send, as the laptop says it in `clients/<client>/ready.json` (nexus clients/ready.rs `ready_note`);
/// which one waits and what of it already went is the laptop's rule (ready.ts `waitingFor`). Only read here.
public struct ClientReady: Equatable, Sendable {
    public struct Build: Equatable, Sendable {
        public var version: String
        public var builtAt: String
        public var title: String
        public var note: String
        public var systems: [ClientOS]
        public var date: Date? { Clients.date(builtAt) }
    }
    public var builds: [Build] = []
    /// a new version is being made: since when, for which systems
    public var makingSince: Date?
    public var makingFor: [ClientOS] = []
    /// why making one failed
    public var problem: String?

    /// `rest`: the systems still to send; `went`: those that went already.
    public struct Waiting: Equatable, Sendable {
        public var build: Build
        public var rest: [ClientOS]
        public var went: [ClientOS]
    }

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

extension Clients {
    /// nil: the laptop has said nothing about it.
    public static func ready(of client: String, in data: URL) -> ClientReady? {
        guard isName(client), let text = try? String(contentsOf: data.appendingPathComponent("\(folder)/\(client)/ready.json"), encoding: .utf8),
              let v = try? JSONValue.parse(text), v.object != nil else { return nil }
        let builds = (v["builds"]?.array ?? []).compactMap { b -> ClientReady.Build? in
            let version = str(b, "version")
            guard !version.isEmpty else { return nil }
            let systems = (b["files"]?.array ?? []).compactMap { ClientOS(rawValue: str($0, "os")) }
            return ClientReady.Build(version: version, builtAt: str(b, "builtAt"), title: str(b, "title"), note: str(b, "note"), systems: systems)
        }
        let making = v["making"]?.object == nil ? nil : v["making"]
        return ClientReady(builds: builds, makingSince: making.flatMap { date(str($0, "since")) },
                           makingFor: (making?["os"]?.array ?? []).compactMap { $0.string.flatMap(ClientOS.init(rawValue:)) }, problem: some(v, "problem"))
    }
}
