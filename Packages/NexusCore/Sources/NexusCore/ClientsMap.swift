import Foundation

/// The map of a client's app: what each screen is for, who asked for it, its pieces and what it leads to, and the parts shared between his
/// clients' apps. The laptop makes it from the code and keeps a copy in the data folder (`clients/<client>/map.json`, nexus
/// docs/clients-map.md); the open requests by screen are worked out here from work.jsonl and the talks, by the laptop's rule.
public struct ClientMap: Equatable, Sendable {
    public struct Screen: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var what: String
        public var asked: Asked?
        /// Not everyone has it: it comes with a feature.
        public var extra: Bool
        /// Ids of `pieces`, each of them there.
        public var pieces: [String]
        /// Ids of `screens`, each of them there.
        public var opens: [String]
        /// The open requests whose words came from it.
        public var reports: [Report]
    }
    /// Who asked for a screen.
    public struct Asked: Equatable, Sendable {
        public var who: String
        /// A day, YYYY-MM-DD ("" when it isn't known).
        public var when: String
        public var words: String
    }
    public struct Report: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var state: ClientRequest.State
    }
    public struct Piece: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var what: String
        /// The shared part it is.
        public var shared: String?
        /// Round every page (search, say).
        public var everywhere: Bool
        /// The pieces that use it (ids).
        public var within: [String]
        /// The screens that have it (ids).
        public var screens: [String]
    }
    /// A part more than one app can use.
    public struct Shared: Equatable, Sendable, Identifiable {
        public struct Use: Equatable, Sendable, Identifiable {
            public var id: String { client }
            public var client: String
            public var version: Int
        }
        public var id: String
        public var name: String
        public var what: String
        /// The client it was first made for.
        public var from: String?
        public var uses: [Use]
        public var newest: Int?
        /// What is new in the newest.
        public var news: String
        public func isBehind(_ u: Use) -> Bool { newest.map { u.version < $0 } ?? false }
    }
    public var app: String
    public var screens: [Screen]
    public var pieces: [Piece]
    public var shared: [Shared]

    public subscript(screen id: String) -> Screen? { screens.first { $0.id == id } }
    public subscript(piece id: String) -> Piece? { pieces.first { $0.id == id } }

    /// "6 screens, 2 shared parts"
    public var words: String {
        let s = screens.count == 1 ? "1 screen" : "\(screens.count) screens"
        guard !shared.isEmpty else { return s }
        return s + (shared.count == 1 ? ", 1 shared part" : ", \(shared.count) shared parts")
    }
}

extension Clients {
    /// The map of a client's app (nil: no such client, or the laptop has kept no map of it yet).
    public static func map(of client: String, in data: URL) -> ClientMap? {
        guard let f = Folder(data: data, client: client), let kept = Folder.object(f.dir.appendingPathComponent("map.json")) else { return nil }
        return f.map(kept)
    }

    /// A screen's name as the reports are matched by it: "action-points" is "Action points".
    static func plainScreen(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }
}

extension Clients.Folder {
    fileprivate func map(_ kept: JSONValue) -> ClientMap? {
        let m = kept["map"]
        /// the ones with an id, each id once
        func list(_ v: JSONValue?) -> [(id: String, v: JSONValue)] {
            var had: Set<String> = []
            return (v?.array ?? []).compactMap { x in
                guard let id = Clients.some(x, "id"), had.insert(id).inserted else { return nil }
                return (id, x)
            }
        }
        func ids(_ v: JSONValue?, in there: Set<String>) -> [String] {
            var had: Set<String> = []
            return (v?.array ?? []).compactMap(\.string).filter { there.contains($0) && had.insert($0).inserted }
        }
        let screens = list(m?["screens"]), pieces = list(m?["parts"])
        guard !screens.isEmpty else { return nil }
        let screenIds = Set(screens.map(\.id)), pieceIds = Set(pieces.map(\.id))
        let reports = self.reports(screens.map { (id: $0.id, name: Clients.str($0.v, "name")) })
        return ClientMap(
            app: Clients.str(m, "app"),
            screens: screens.map { id, x in
                ClientMap.Screen(id: id, name: Clients.some(x, "name") ?? id, what: Clients.str(x, "for"), asked: asked(x["asked"]),
                                 extra: Clients.str(x, "from") == "feature", pieces: ids(x["parts"], in: pieceIds), opens: ids(x["opens"], in: screenIds).filter { $0 != id }, reports: reports[id] ?? [])
            },
            pieces: pieces.map { id, x in
                ClientMap.Piece(id: id, name: Clients.some(x, "name") ?? id, what: Clients.str(x, "for"), shared: Clients.some(x, "shared"),
                                everywhere: x["everywhere"]?.bool == true, within: ids(x["in"], in: pieceIds), screens: ids(x["screens"], in: screenIds))
            },
            shared: list(kept["parts"]).map { id, x in
                let uses = (x["uses"]?.object ?? []).compactMap { c, _ in Clients.whole(x["uses"], c).map { ClientMap.Shared.Use(client: c, version: $0) } }
                return ClientMap.Shared(id: id, name: Clients.some(x, "name") ?? id, what: Clients.str(x, "for"), from: Clients.some(x, "from"),
                                        uses: uses.sorted { $0.client < $1.client }, newest: Clients.whole(x, "newest"), news: Clients.str(x, "what"))
            })
    }

    private func asked(_ v: JSONValue?) -> ClientMap.Asked? {
        let a = ClientMap.Asked(who: Clients.str(v, "who"), when: Clients.str(v, "when"), words: Clients.str(v, "words"))
        return a.who.isEmpty && a.words.isEmpty ? nil : a
    }

    /// The open requests by the screen their words came from (the laptop's `reports_by_screen`, desktop/backend/src/clients/map.rs): a
    /// report says the screen as the app calls it ("Action points"), or by its route where the menu has no name for it.
    private func reports(_ screens: [(id: String, name: String)]) -> [String: [ClientMap.Report]] {
        var talks: [String: [JSONValue]] = [:]
        var out: [String: [ClientMap.Report]] = [:]
        for w in work() {
            guard let state = ClientRequest.State(rawValue: Clients.str(w, "state")), state != .sent, state != .closed else { continue }
            let id = Clients.str(w, "id")
            for i in w["items"]?.array ?? [] {
                let p = Clients.str(i, "person"), item = Clients.str(i, "id")
                guard Clients.isName(p) else { continue }
                let talk = talks[p] ?? self.talk(p)
                talks[p] = talk
                let said = Clients.plainScreen(Clients.str(talk.first { Clients.str($0, "id") == item }, "screen"))
                guard !said.isEmpty, let on = screens.first(where: { Clients.plainScreen($0.name) == said || Clients.plainScreen($0.id) == said }) else { continue }
                if out[on.id]?.contains(where: { $0.id == id }) == true { continue }
                out[on.id, default: []].append(.init(id: id, title: Clients.str(w, "title"), state: state))
            }
        }
        return out
    }
}
