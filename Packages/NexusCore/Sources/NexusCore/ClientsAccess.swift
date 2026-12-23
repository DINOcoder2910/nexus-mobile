import Foundation

// Who gets what at a client (nexus docs/access.md): its versions, the links and codes he gave out and where each stands, who came in, who
// asks to, and what each person has. Read from `clients/<client>/access.json` (what he decided), `came.json` (what the G14 said last)
// and `features.json` (the features there are to give, with their words). The laptop's rules are the truth: `access_view` in its
// desktop/backend/src/clients/access.rs, `resolve` and `may_use` in core/src/access.rs, the words in desktop/src/clients/access/store.ts.
// Fixtures/shared/client-access.json holds what both must answer.
//
// ONLY READ HERE. Every change is signed with the client's key, which is on the laptop alone, and a link's token and a code are kept
// with that key: no file in the data folder has one. A paired iPad or iPhone asks the laptop for a change: ClientsPress.swift.

/// How someone has a feature: it is there, they may add it, or it never reaches their computer.
public enum ClientMode: String, Equatable, Sendable, CaseIterable {
    case hide, offer, on
    var rank: Int { switch self { case .hide: return 0; case .offer: return 1; case .on: return 2 } }
    public var word: String { switch self { case .hide: return "Hidden"; case .offer: return "On offer"; case .on: return "On" } }
}

/// One thing someone gets, and what it needs to work. `always`: everyone has it, so nobody gives or hides it.
public struct ClientFeature: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var about: String
    public var needs: String?
    public var always = false
    /// said instead of Included, when it isn't there on every computer
    public var chip: String?
    /// other words for it, for the find
    public var also = ""
}

/// Everything there is to give at a client. `known`: its laptop kept the list; without it only what a version or a change names is here.
public struct ClientFeatures: Equatable, Sendable {
    public struct Group: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        public var items: [ClientFeature]
    }
    /// Which of it to list: all, what he can switch, what everyone has.
    public enum Show: String, Equatable, Sendable, CaseIterable {
        case all, choose, always
        public var word: String { switch self { case .all: return "All"; case .choose: return "You choose"; case .always: return "Included" } }
    }
    public var groups: [Group]
    public var known: Bool
    /// what he can switch
    public var all: [ClientFeature] { groups.flatMap(\.items).filter { !$0.always } }
    public var hasIncluded: Bool { groups.contains { $0.items.contains(where: \.always) } }

    /// The groups with what is asked for in them: every word of `find` is in the name, what it does or its other words.
    public func listed(_ show: Show, find: String) -> [Group] {
        let words = Self.plain(find).split(separator: " ")
        return groups.compactMap { g in
            let items = g.items.filter { x in
                if show == .choose && x.always || show == .always && !x.always { return false }
                let said = Self.plain("\(x.name) \(x.about) \(x.also)")
                return words.allSatisfy { said.contains($0) }
            }
            return items.isEmpty ? nil : Group(name: g.name, items: items)
        }
    }
    private static func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}

public struct ClientAccessVersion: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var about: String
    public var features: [String: ClientMode]
    var needs: [String: String]
    /// how many are on it now
    public var people: Int
    /// the G14 hasn't got the last change yet
    public var waiting: Bool
}

/// A link or a code he gave out.
public struct ClientInvite: Equatable, Sendable, Identifiable {
    public enum State: String, Equatable, Sendable { case live, off, over, used }
    public var id: String
    public var name: String
    public var version: String
    public var changes: [String: ClientMode]
    /// whose it is, for a code made for one person
    public var person: String?
    public var uses: Int?
    public var until: String?
    public var at: String
    public var state: State
    /// who came in by it, by id (computers, where it names its person)
    public var used: [String]
    public var waiting: Bool
    /// how many times it was decided: a press says which one it saw (ClientsPress.swift)
    public var rev = 0
}

public struct ClientAccessPerson: Equatable, Sendable, Identifiable {
    public enum State: String, Equatable, Sendable { case none, asked, ended, `in` }
    public struct Account: Equatable, Sendable, Identifiable {
        public var id: String { provider }
        public var provider: String
        public var email: String?
        /// its provider checked that the address is theirs
        public var sure: Bool
        public var name: String {
            switch provider { case "google": return "Google"; case "microsoft": return "Microsoft"; case "github": return "GitHub"; default: return provider.prefix(1).uppercased() + provider.dropFirst() }
        }
    }
    public var id: String
    public var name: String?
    public var email: String?
    public var username: String?
    public var accounts: [Account]
    public var state: State
    public var version: String?
    public var versionName: String?
    /// what differs from the version for them alone
    public var changes: [String: ClientMode]
    /// what they have in the end, less what is hidden
    public var features: [String: ClientMode]
    /// he set theirs himself (else it is what their invitation says)
    public var own: Bool
    public var invite: String?
    public var note: String?
    public var askedAt: Date?
    /// when they came in, and the last time their app checked in
    public var joined: Date?
    public var seen: Date?
    public var waiting: Bool
    var needs: [String: String]
    /// how many times he decided it here, 0: never
    public var rev = 0

    public var shown: String { name ?? email ?? "Someone" }
    public var first: String { shown.components(separatedBy: " ").first ?? shown }
}

public struct ClientAccess: Equatable, Sendable {
    /// the ways in, in the order they are shown: google, microsoft, github, code
    public var signIn: [String]
    /// the default link's id
    public var main: String?
    public var versions: [ClientAccessVersion]
    public var invites: [ClientInvite]
    public var people: [ClientAccessPerson]
    public var features: ClientFeatures
    var client: String

    public var asks: [ClientAccessPerson] { people.filter { $0.state == .asked } }
    public var ended: [ClientAccessPerson] { people.filter { $0.state == .ended } }
    /// who is in, the latest to check in first
    public var came: [ClientAccessPerson] {
        let all = people.filter { $0.state == .in }
        return all.enumerated().sorted { a, b in
            let x: Date = a.element.seen ?? .distantPast, y: Date = b.element.seen ?? .distantPast
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
    }
    public func person(_ id: String) -> ClientAccessPerson? { people.first { $0.id == id } }
    public func version(_ id: String?) -> ClientAccessVersion? { versions.first { $0.id == id } }
    public func invite(_ id: String?) -> ClientInvite? { invites.first { $0.id == id } }

    /// people sign in with a code and nothing else
    public var byCode: Bool { signIn == ["code"] }
    /// an invitation can be a link: the join page is the Community's
    public var hasLinks: Bool { client == "community" && !byCode }
    public var title: String { byCode ? "Codes and versions" : "Invitations" }
    public func isLink(_ i: ClientInvite) -> Bool { hasLinks && i.person == nil }

    /// The default link, then the ones that still let someone in, then the rest, each newest first.
    public var inOrder: [ClientInvite] {
        func group(_ i: ClientInvite) -> Int { i.id == main ? 0 : i.state == .live ? 1 : 2 }
        return invites.enumerated().sorted { a, b in
            let x = group(a.element), y = group(b.element)
            if x != y { return x < y }
            return a.element.at == b.element.at ? a.offset < b.offset : a.element.at > b.element.at
        }.map(\.element)
    }
    /// The codes of theirs that still work, the newest first.
    public func codes(of person: String) -> [ClientInvite] { inOrder.filter { $0.person == person && $0.state == .live } }

    // MARK: what someone has

    /// How a version, with someone's own changes over it, gives one feature: never more than what that one needs.
    public func mode(_ feature: String, in version: ClientAccessVersion?, changes: [String: ClientMode] = [:], needs: [String: String] = [:]) -> ClientMode {
        var all: [String: String] = [:]
        for f in features.all { all[f.id] = f.needs }
        all.merge(version?.needs ?? [:]) { $1 }
        all.merge(needs) { $1 }
        return Self.mode(feature, has: (version?.features ?? [:]).merging(changes) { $1 }, needs: all)
    }
    public func mode(_ feature: String, for p: ClientAccessPerson) -> ClientMode { mode(feature, in: version(p.version), changes: p.changes, needs: p.needs) }

    /// (a circle of needs ends when every one of it was looked at)
    static func mode(_ feature: String, has: [String: ClientMode], needs: [String: String]) -> ClientMode {
        var m: ClientMode = has[feature] ?? .hide, at = feature
        for _ in 0..<needs.count {
            guard let n = needs[at] else { break }
            let cap: ClientMode = has[n] ?? .hide
            if cap.rank < m.rank { m = cap }
            at = n
        }
        return m
    }

    /// What each feature needs, by the client's own list.
    public var allNeeds: [String: String] {
        var out: [String: String] = [:]
        for f in features.all { out[f.id] = f.needs }
        return out
    }
    /// The changes after a press on one feature: what it needs comes up with it, and a change back to the version is no change.
    public func changing(_ feature: String, to mode: ClientMode, in version: ClientAccessVersion?, changes: [String: ClientMode]) -> [String: ClientMode] {
        let base: [String: ClientMode] = version?.features ?? [:], needs = allNeeds
        var out = changes
        func put(_ id: String, _ m: ClientMode) { out[id] = (base[id] ?? .hide) == m ? nil : m }
        put(feature, mode)
        var next = needs[feature]
        for _ in 0..<8 {
            guard let id = next else { break }
            if self.mode(id, in: version, changes: out).rank < mode.rank { put(id, mode) }
            next = needs[id]
        }
        return out
    }

    /// a code is one of the ways in, so one person can be given theirs
    public var takesCodes: Bool { signIn.contains("code") }
    /// The join page's address for a link's token.
    public static func link(_ token: String) -> String { "https://nexus.halfsoldered.com/join/" + token }

    // MARK: words

    static func count(_ n: Int, _ one: String, _ more: String? = nil) -> String { "\(n) \(n == 1 ? one : more ?? one + "s")" }

    /// "3 features, 2 on offer", "Every feature", "The basics"
    public func words(_ v: ClientAccessVersion) -> String {
        let modes = features.all.map { mode($0.id, in: v) }
        let on = modes.filter { $0 == .on }.count, offer = modes.filter { $0 == .offer }.count
        if on == 0 && offer == 0 { return "The basics" }
        var parts: [String] = []
        if features.known && on == modes.count { parts.append("Every feature") } else if on > 0 { parts.append(Self.count(on, "feature")) }
        if offer > 0 { parts.append("\(offer) on offer") }
        return parts.joined(separator: ", ")
    }
    /// "IB student, with 2 changes"
    public func words(version id: String?, changes: [String: ClientMode]) -> String {
        let name = version(id)?.name ?? "No version"
        return changes.isEmpty ? name : "\(name), with \(Self.count(changes.count, "change"))"
    }
    /// How often it works: "Works once", "Two computers, until Sun 6 Dec".
    public func works(_ i: ClientInvite) -> String {
        let code = byCode || i.person != nil
        let often: String
        switch i.uses {
        case nil: often = code ? "Any number of computers" : "Works until you turn it off"
        case 1?: often = code ? "One computer" : "Works once"
        case let n?: often = code ? "\(n) computers" : "Works \(n) times"
        }
        return i.until.map { "\(often), until \(Days.label($0))" } ?? often
    }
    /// Where it stands: "Not used yet", "Used by Tara", "On 2 computers", "Turned off".
    public func stands(_ i: ClientInvite) -> String {
        if i.state == .off { return "Turned off" }
        if i.state == .over { return "Its last day has passed" }
        if i.used.isEmpty { return "Not used yet" }
        if byCode || i.person != nil { return "On \(Self.count(i.used.count, "computer"))" }
        var who: [String] = []
        for u in i.used {
            let name = person(u)?.name ?? "someone who left"
            if !who.contains(name) { who.append(name) }
        }
        return who.count <= 2 ? "Used by \(who.joined(separator: " and "))" : "\(who.count) people came in"
    }
    /// How someone came in: "Default link", "Their code", "Tara's invitation".
    public func cameBy(_ p: ClientAccessPerson) -> String? {
        guard let i = invite(p.invite) else { return nil }
        if i.id == main { return "Default link" }
        return i.person == nil ? "\(i.name)'s invitation" : "Their code"
    }
    /// In a line, for the client's overview: who asks first, then who is still to come, else how many are in.
    public var line: String {
        if !asks.isEmpty { return "\(Self.names(asks.map(\.shown))) asked to come in" }
        if versions.isEmpty { return "Nobody can come in yet" }
        let coming = invites.filter { $0.id != main && $0.state == .live && $0.used.isEmpty }
        if !coming.isEmpty { return "\(Self.names(coming.map(\.name))) invited, not here yet" }
        return came.isEmpty ? "Nobody has come in yet" : "\(Self.count(came.count, "person", "people")) in"
    }
    static func names(_ n: [String]) -> String {
        if n.count > 3 { return "\(n[0]), \(n[1]) and \(n.count - 2) more" }
        guard n.count > 1, let last = n.last else { return n.first ?? "" }
        return "\(n.dropLast().joined(separator: ", ")) and \(last)"
    }
}

// MARK: - reading it

extension ClientAccess {
    static let ways = ["google", "microsoft", "github", "code"]

    /// `head` is client.json; the other three are nil when there is no such file yet.
    init(client: String, head: JSONValue, access: JSONValue?, came: JSONValue?, features list: JSONValue?, now: Date = Date()) {
        let str = Clients.str, some = Clients.some
        self.client = client
        let picked = head["signIn"]?.array?.compactMap(\.string)
        signIn = picked.map { p in Self.ways.filter(p.contains) } ?? ["code"]
        main = some(access, "default")

        func modes(_ v: JSONValue?) -> [String: ClientMode] {
            var out: [String: ClientMode] = [:]
            for (f, m) in v?.object ?? [] { if let m = m.string.flatMap(ClientMode.init(rawValue:)) { out[f] = m } }
            return out
        }
        func needs(_ v: JSONValue?) -> [String: String] {
            var out: [String: String] = [:]
            for (f, n) in v?["needs"]?.object ?? [] { if let n = n.string { out[f] = n } }
            return out
        }
        /// what the G14 has of this kind: each id's rev
        func revs(_ key: String) -> [String: Int] {
            var out: [String: Int] = [:]
            for x in came?[key]?.array ?? [] { out[str(x, "id")] = Clients.whole(x, "rev") ?? 0 }
            return out
        }
        func behind(_ v: JSONValue?, _ id: String, _ there: [String: Int]) -> Bool { (Clients.whole(v, "rev") ?? 0) > (there[id] ?? 0) }
        func time(_ v: JSONValue?, _ key: String) -> Date? { v?[key]?.number.map { Date(timeIntervalSince1970: $0) } }

        let revVersions = revs("versions"), revInvites = revs("invites"), revGrants = revs("grants")
        let appName = str(head, "appName")
        var made: [ClientAccessVersion] = (access?["versions"]?.array ?? []).filter { !str($0, "id").isEmpty }.map { v in
            let id = str(v, "id"), name = str(v, "name")
            // the version a client starts with holds every feature of its app, so it says whose everything it is
            let whole = name == "Everything" && !appName.isEmpty
            return ClientAccessVersion(id: id, name: whole ? "Everything in \(appName)" : name, about: str(v, "about"), features: modes(v["features"]), needs: needs(v), people: 0, waiting: behind(v, id, revVersions))
        }

        var usedBy: [String: [String]] = [:]
        for x in came?["invites"]?.array ?? [] { usedBy[str(x, "id")] = x["used"]?.array?.compactMap(\.string) ?? [] }
        let gave: [ClientInvite] = (access?["invites"]?.array ?? []).filter { !str($0, "id").isEmpty }.map { i in
            let id = str(i, "id"), used = usedBy[id] ?? []
            return ClientInvite(id: id, name: str(i, "name"), version: str(i, "version"), changes: modes(i["changes"]), person: some(i, "person"), uses: Clients.whole(i, "uses"), until: some(i, "until"),
                                at: str(i, "at"), state: Self.state(i, used: used.count, now: now), used: used, waiting: behind(i, id, revInvites), rev: Clients.whole(i, "rev") ?? 0)
        }
        invites = gave

        // his own people, then whoever the G14 knows and he hasn't in his list
        var ids: [String] = [], names: [String: String] = [:], there: [String: JSONValue] = [:]
        for p in head["people"]?.array ?? [] {
            let id = str(p, "id")
            guard Clients.isName(id), !ids.contains(id) else { continue }
            ids.append(id)
            names[id] = some(p, "name")
        }
        for w in came?["people"]?.array ?? [] {
            let id = str(w, "person")
            guard Clients.isName(id), there[id] == nil else { continue }
            there[id] = w
            if !ids.contains(id) { ids.append(id) }
        }
        people = ids.map { id in
            let who = there[id], own = access?["people"]?[id]
            let mine = own?.object != nil
            let invite = gave.first { $0.id == str(who, "invite") }
            let raw = mine ? own : (access?["invites"]?.array ?? []).first { invite != nil && str($0, "id") == invite?.id }
            let state = ClientAccessPerson.State(rawValue: mine ? str(own, "state") : str(who, "state")) ?? .none
            let version = some(raw, "version"), changes = modes(raw?["changes"]), need = needs(raw)
            let v = made.first { $0.id == version }
            var has: [String: ClientMode] = [:]
            if state == .in, let v {
                let all = v.features.merging(changes) { $1 }, needed = v.needs.merging(need) { $1 }
                for f in all.keys {
                    let m = Self.mode(f, has: all, needs: needed)
                    if m != .hide { has[f] = m }
                }
            }
            var accounts: [ClientAccessPerson.Account] = (who?["accounts"]?.array ?? []).map { a in
                ClientAccessPerson.Account(provider: str(a, "provider"), email: some(a, "email"), sure: a["emailSure"]?.bool != false)
            }
            // (one from before there was a choice of accounts signed in with Google)
            if accounts.isEmpty, let mail = some(who, "email") { accounts = [.init(provider: "google", email: mail, sure: true)] }
            let asks = state == .asked ? who?["asked"] : nil
            return ClientAccessPerson(id: id, name: names[id] ?? some(who, "name"), email: some(who, "email"), username: some(who, "username"), accounts: accounts, state: state,
                                      version: version, versionName: v?.name, changes: changes, features: has, own: mine, invite: invite?.id, note: some(asks, "note"), askedAt: time(asks, "at"),
                                      joined: time(who, "at"), seen: time(who, "seen"), waiting: mine && behind(own, id, revGrants), needs: need, rev: mine ? Clients.whole(own, "rev") ?? 0 : 0)
        }
        for i in made.indices { made[i].people = people.filter { $0.state == .in && $0.version == made[i].id }.count }
        versions = made
        features = Self.list(list, versions: made, invites: gave, people: people)
    }

    /// Whether it still lets someone in. Its last day counts in the time zone it was signed in, the offset its `at` ends with.
    static func state(_ i: JSONValue, used: Int, now: Date) -> ClientInvite.State {
        if i["off"]?.bool != false { return .off }
        if let last = i["until"]?.string {
            guard let (y, m, d) = Days.parts(last) else { return .over }
            let here = now.timeIntervalSince1970 + Double(offset(Clients.str(i, "at")))
            if Int((here / 86_400).rounded(.down)) > Days.number(y, m, d) { return .over }
        }
        if let n = Clients.whole(i, "uses"), used >= n { return .used }
        return .live
    }
    /// The seconds "+05:30" puts a time ahead of UTC.
    static func offset(_ at: String) -> Int {
        let t = Array(at.suffix(6))
        guard t.count == 6, t[0] == "+" || t[0] == "-", t[3] == ":", let h = Int(String(t[1...2])), let m = Int(String(t[4...5])) else { return 0 }
        return (t[0] == "-" ? -1 : 1) * (h * 3600 + m * 60)
    }

    /// The laptop's list; without one, whatever a version or a change names, under a name made of its id.
    private static func list(_ v: JSONValue?, versions: [ClientAccessVersion], invites: [ClientInvite], people: [ClientAccessPerson]) -> ClientFeatures {
        let groups: [ClientFeatures.Group] = (v?["groups"]?.array ?? []).map { g in
            let items = (g["items"]?.array ?? []).filter { !Clients.str($0, "id").isEmpty }.map { x in
                ClientFeature(id: Clients.str(x, "id"), name: Clients.some(x, "name") ?? Clients.str(x, "id"), about: Clients.str(x, "about"), needs: Clients.some(x, "needs"),
                              always: x["always"]?.bool == true, chip: Clients.some(x, "chip"), also: Clients.str(x, "also"))
            }
            return ClientFeatures.Group(name: Clients.str(g, "name"), items: items)
        }.filter { !$0.items.isEmpty }
        if !groups.isEmpty { return ClientFeatures(groups: groups, known: true) }
        var ids: Set<String> = []
        for x in versions { ids.formUnion(x.features.keys) }
        for x in invites { ids.formUnion(x.changes.keys) }
        for x in people { ids.formUnion(x.changes.keys) }
        let items = ids.sorted().map { ClientFeature(id: $0, name: $0.prefix(1).uppercased() + $0.dropFirst().replacingOccurrences(of: "-", with: " "), about: "", needs: nil) }
        return ClientFeatures(groups: items.isEmpty ? [] : [.init(name: "Features", items: items)], known: false)
    }
}
