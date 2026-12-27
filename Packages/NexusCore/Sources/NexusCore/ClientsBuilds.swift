import Foundation

// What co-developers built (nexus docs/co-developers.md sections 5 and 6), read from `clients/<client>/builds/<person>/<key>/` as the
// laptop keeps it (desktop/backend/src/clients/builds.rs `builds_view`, `build_code`, `builds_of`): a file for each round, their pictures
// beside them, and `state.json`, what he decided. A round is written once and never changed; `state.json` is the laptop's alone.
// The one file the iPad and iPhone write there is `read.json`, `{"read":"<a round's message id>","at":"…"}`: he has looked at it here.
// A build is new when its newest round is past both that and `read` in state.json.
//
// Paths are shown and compared as they were sent. A feature someone doesn't have is hidden in the code they get, so a path in it may be
// a stand-in; the laptop puts the real name back from the release (`real_paths`), which isn't here.

// MARK: - what the reading gives

/// What a co-developer is given to build with.
public enum ClientBuildLevel: String, Equatable, Sendable {
    case all, kit
    public var words: String { self == .all ? "All the code" : "Building kit" }
}

/// How many builds someone sent, for the lists: from the lines of their talk, so no round is opened.
public struct ClientBuildCounts: Equatable, Sendable {
    public struct Newest: Equatable, Sendable {
        public var key: String
        /// "sent you Habits, 3 changes"
        public var text: String
        public var at: String
        public var date: Date? { Clients.date(at) }
    }
    public var all: Int
    /// Those he hasn't looked at; one build counts once, however many rounds it has.
    public var new: Int
    /// The latest of the new ones.
    public var newest: Newest?
    public init(all: Int = 0, new: Int = 0, newest: Newest? = nil) {
        self.all = all
        self.new = new
        self.newest = newest
    }
}

/// Everything a client's co-developers sent, by feature, the latest first.
public struct ClientBuilds: Equatable, Sendable {
    public var features: [ClientBuildFeature]
    /// Builds he hasn't looked at.
    public var unread: Int { features.flatMap(\.builds).filter { $0.unread && !$0.unasked }.count }
    public subscript(person: String, key: String) -> ClientBuild? { features.flatMap(\.builds).first { $0.person == person && $0.key == key } }
}

/// One feature with everyone's build of it, the latest first.
public struct ClientBuildFeature: Equatable, Sendable, Identifiable {
    public var id: String { feature.map { "feature/\($0)" } ?? "new/\(own)" }
    /// The feature's id in Nexus; nil for a new one, whose own id (`my-…`) is `own`.
    public var feature: String?
    public var own: String
    public var name: String
    public var at: String
    public var builds: [ClientBuild]
    public var isNew: Bool { feature == nil }
    public var date: Date? { Clients.date(at) }
}

/// One person's build of one feature, over all its rounds.
public struct ClientBuild: Equatable, Sendable, Identifiable {
    /// One time they sent it.
    public struct Round: Equatable, Sendable, Identifiable {
        public var id: String { round }
        /// Its file's name: `1`, or `1-<message id>` when the same round came in another letter.
        public var round: String
        public var at: String
        public var note: String
        /// The version of Nexus it was built on.
        public var base: String
        public var starting: Bool
        /// The ids of its changes.
        public var changes: [String]
        public var pictures: [ClientFile]
        public var date: Date? { Clients.date(at) }
    }
    /// A change they made and didn't send.
    public struct Left: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        /// It didn't work; otherwise they took it back themselves.
        public var broken: Bool
    }
    public var id: String { "\(client)/\(person)/\(key)" }
    public var client: String
    public var person: String
    public var personName: String
    public var key: String
    /// The feature it changes; nil for a new one.
    public var feature: String?
    public var name: String
    /// What they set out to do, in their words.
    public var about: String
    /// What they said with the newest round.
    public var note: String
    public var at: String
    public var base: String
    /// What they had to build with when they sent it, and what they have now (nil: not a co-developer now).
    public var sentLevel: ClientBuildLevel?
    public var level: ClientBuildLevel?
    /// Their access as access.json has it: `in`, `ended`, …
    public var access: String?
    /// They have only said that they are starting it.
    public var starting: Bool
    /// It came from someone who isn't a co-developer: only ever shown, never counted as new.
    public var unasked: Bool
    public var unread: Bool
    /// The newest round's pictures, or the last there were.
    public var pictures: [ClientFile]
    /// Oldest first.
    public var rounds: [Round]
    /// Every change that ever came, as it last came.
    public var changes: [ClientBuildChange]
    public var left: [Left]
    /// The newest round's message id, what "read" is kept by.
    public var newest: String
    public var date: Date? { Clients.date(at) }
}

/// One change in a build.
public struct ClientBuildChange: Equatable, Sendable, Identifiable {
    /// What he decided about it.
    public enum State: String, Equatable, Sendable { case taken, left, asked }
    public struct Piece: Equatable, Sendable, Identifiable {
        /// The nth file's mth place in it, `n.m`; `n.0` for a file with no lines to show.
        public var id: String
        public var file: String
        /// What the lines are in (a function's name), when git knew.
        public var head: String
        public var added: Int
        public var removed: Int
    }
    /// Someone else's change to the same lines.
    public struct Touch: Hashable, Sendable {
        public var person: String
        public var personName: String
        public var key: String
        public var change: String
        public var title: String
        public var file: String
        /// Both had the same version of the file, so it is certain.
        public var sure: Bool
    }
    public var id: String
    public var title: String
    public var why: String
    public var at: String
    /// The round it last came in.
    public var round: String
    /// False when they have since taken it back.
    public var inLast: Bool
    public var files: [String]
    public var added: Int
    public var removed: Int
    public var pieces: [Piece]
    public var state: State?
    public var stateAt: String?
    /// What he said with it.
    public var said: String?
    /// The pieces he took, when not the whole of it.
    public var takenPieces: [String]?
    /// They sent it another way since he decided.
    public var changedSince: Bool
    public var touches: [Touch]

    public var date: Date? { Clients.date(at) }
    public var stateDate: Date? { stateAt.flatMap { Clients.date($0) } }
    /// All of it is in Nexus as they last sent it.
    public var isIn: Bool { state == .taken && takenPieces == nil && !changedSince }
    /// Its pieces that are in Nexus already.
    public var piecesIn: [String] {
        if changedSince { return [] }
        return isIn ? pieces.map(\.id) : takenPieces ?? []
    }
    /// "Small, 2 files"
    public var size: String {
        let lines: Int = added + removed
        let word: String = lines <= 15 ? "Small" : lines <= 120 ? "Medium" : "Large"
        return "\(word), \(files.count) \(files.count == 1 ? "file" : "files")"
    }
}

/// A change's code as it was sent.
public struct ClientBuildCode: Equatable, Sendable, Identifiable {
    public struct Line: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case added, removed, same }
        public var kind: Kind
        /// Without the mark in front.
        public var text: String
    }
    public struct Piece: Equatable, Sendable, Identifiable {
        public var id: String
        public var file: String
        public var head: String
        /// The patch's own words for it.
        public var text: String
        /// None for a picture, or a file that only moved.
        public var lines: [Line]
        /// Where a file that moved was before.
        public var movedFrom: String?
        public var isPicture: Bool { ClientFile(name: file, path: file).isPicture }
    }
    public var id: String
    public var title: String
    public var why: String
    public var round: String
    public var base: String
    public var pieces: [Piece]
}

// MARK: - reading and the one write

extension Client {
    /// Builds he hasn't looked at, over its people. Apart from `unread`, as on the laptop.
    public var newBuilds: Int { people.reduce(0) { $0 + $1.builds.new } }
    /// Whether it has a Builds page: a co-developer, or something one sent.
    public var hasBuilds: Bool { people.contains { $0.build != nil || $0.builds.all > 0 } }
}

extension Clients {
    /// Everything a client's co-developers sent (nil: no such client). It opens every round, so off the main thread.
    public static func builds(of client: String, in data: URL) -> ClientBuilds? {
        guard let f = Folder(data: data, client: client) else { return nil }
        var features: [ClientBuildFeature] = []
        var marks: [Mark] = []
        let access = f.access()
        for k in f.keptBuilds() {
            guard let b = f.build(k, access[k.person], &marks) else { continue }
            if let i = features.firstIndex(where: { $0.feature == b.build.feature && $0.own == b.own }) {
                features[i].builds.append(b.build)
            } else {
                features.append(ClientBuildFeature(feature: b.build.feature, own: b.own, name: b.build.name, at: "", builds: [b.build]))
            }
        }
        addTouches(&features, marks)
        for i in features.indices {
            features[i].builds = latestFirst(features[i].builds) { $0.at }
            features[i].at = features[i].builds.first?.at ?? ""
        }
        return ClientBuilds(features: latestFirst(features) { $0.at })
    }

    /// One change's code, by piece, from the round named or the last it came in.
    public static func buildCode(_ change: String, key: String, by person: String, of client: String, round: String? = nil, in data: URL) -> ClientBuildCode? {
        guard let f = Folder(data: data, client: client), let k = f.keptBuild(person, key) else { return nil }
        for r in k.rounds.reversed() where round == nil || r.file == round {
            guard let x = r.changes.first(where: { str($0, "id") == change }) else { continue }
            let pieces: [ClientBuildCode.Piece] = ClientPatch.pieces(str(x, "patch")).map { p in
                ClientBuildCode.Piece(id: p.id, file: p.file, head: p.head, text: p.text, lines: p.lines, movedFrom: p.movedFrom)
            }
            return ClientBuildCode(id: change, title: clip(str(x, "title"), 200), why: clip(str(x, "why"), 1000), round: r.file, base: r.base, pieces: pieces)
        }
        return nil
    }

    /// He has looked at a build: the `read.json` to write, or nil when it, or the laptop's state.json, says so already. It marks the rounds
    /// that were read into `build`, so one that comes in meanwhile stays new.
    public static func markBuildRead(_ build: ClientBuild, in data: URL, now: Date = Date(), timeZone: TimeZone = .current) -> ClientWrite? {
        guard let f = Folder(data: data, client: build.client), isBuildKey(build.person), isBuildKey(build.key),
              after(build.newest, f.buildRead(build.person, build.key)) else { return nil }
        let text = JSONValue.object([("read", .string(build.newest)), ("at", .string(stamp(now, timeZone)))]).text
        return ClientWrite(path: "\(folder)/\(build.client)/builds/\(build.person)/\(build.key)/\(buildReadFile)", text: text)
    }

    static let buildStateFile = "state.json"
    static let buildReadFile = "read.json"

    /// A build's key, theirs to choose: `a-z 0-9 -`, 80 at most.
    static func isBuildKey(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard !b.isEmpty, b.count <= 80, b[0] != 45 else { return false }
        return b.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// (the order they had is kept where two are of the same time)
    private static func latestFirst<T>(_ all: [T], _ at: (T) -> String) -> [T] {
        var rows: [(value: T, at: Double, place: Int)] = []
        for (i, x) in all.enumerated() { rows.append((value: x, at: ms(at(x)), place: i)) }
        rows.sort { a, b in a.at == b.at ? a.place < b.place : a.at > b.at }
        return rows.map { $0.value }
    }

    // MARK: who touches the same lines

    /// Lines of a file one change of someone's touches, as places in what they were sent.
    struct Mark {
        var person: String
        var key: String
        var change: String
        var file: String
        var from: Int
        var to: Int
        var base: String
    }

    private static func addTouches(_ features: inout [ClientBuildFeature], _ marks: [Mark]) {
        func name(_ person: String, _ key: String, _ change: String) -> String { "\(person)/\(key)/\(change)" }
        var titles: [String: (person: String, title: String)] = [:]
        for b in features.flatMap(\.builds) { for x in b.changes { titles[name(b.person, b.key, x.id)] = (b.personName, x.title) } }
        let mine: [String: [Mark]] = Dictionary(grouping: marks) { name($0.person, $0.key, $0.change) }
        let there: [String: [Mark]] = Dictionary(grouping: marks) { $0.file }
        for g in features.indices {
            for b in features[g].builds.indices {
                let build = features[g].builds[b]
                for c in build.changes.indices {
                    var out: [ClientBuildChange.Touch] = []
                    var had: Set<ClientBuildChange.Touch> = []
                    for m in mine[name(build.person, build.key, build.changes[c].id)] ?? [] {
                        for o in there[m.file] ?? [] where o.person != m.person && o.from <= m.to && m.from <= o.to {
                            let who = titles[name(o.person, o.key, o.change)]
                            let t = ClientBuildChange.Touch(person: o.person, personName: who?.person ?? o.person, key: o.key, change: o.change, title: who?.title ?? "",
                                                            file: o.file, sure: o.base == m.base)
                            if had.insert(t).inserted { out.append(t) }
                        }
                    }
                    features[g].builds[b].changes[c].touches = out
                }
            }
        }
    }
}

// MARK: - the files

extension Clients {
    /// One round as kept; `file` is its name without `.json`.
    struct KeptRound {
        var file: String
        var head: JSONValue
        var build: JSONValue? { head["build"] }
        var changes: [JSONValue] { head["build"]?["changes"]?.array ?? [] }
        var id: String { str(head, "id") }
        var base: String { str(head["build"]?["base"], "version") }
        var unasked: Bool { head["unasked"]?.bool == true }
        var starting: Bool { head["build"]?["starting"]?.bool == true }
    }
    /// One build as kept: its rounds, oldest first.
    struct KeptBuild {
        var person: String
        var key: String
        var rounds: [KeptRound]
        var state: JSONValue?
    }
}

extension Clients.Folder {
    /// access.json's `people`: `{<id>: {state, build, …}}`
    func access() -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for (id, v) in Self.object(dir.appendingPathComponent("access.json"))?["people"]?.object ?? [] { out[id] = v }
        return out
    }
    /// what someone builds with now: only while they are in
    func level(_ access: JSONValue?) -> ClientBuildLevel? {
        Clients.str(access, "state") == "in" ? ClientBuildLevel(rawValue: Clients.str(access, "build")) : nil
    }

    func buildFolder(_ person: String, _ key: String) -> URL {
        dir.appendingPathComponent("builds").appendingPathComponent(person).appendingPathComponent(key)
    }
    /// the last round he looked at, on the laptop or here
    func buildRead(_ person: String, _ key: String) -> String {
        let at = buildFolder(person, key)
        let laptop = Clients.str(Self.object(at.appendingPathComponent(Clients.buildStateFile)), "read")
        let here = Clients.str(Self.object(at.appendingPathComponent(Clients.buildReadFile)), "read")
        return Clients.after(here, laptop) ? here : laptop
    }

    /// how many builds someone sent, from the lines of their talk: a round can be 11 MB, so none is opened for a list
    func buildCounts(_ person: String, _ talk: [JSONValue]) -> ClientBuildCounts {
        var last: [String: JSONValue] = [:]
        for x in talk where Clients.str(x, "kind") == "build" && Clients.str(x, "from") == "them" && x["build"]?["unasked"]?.bool != true {
            let key = Clients.str(x["build"], "key")
            guard Clients.isBuildKey(key) else { continue }
            if let had = last[key], !Clients.after(Clients.str(x, "id"), Clients.str(had, "id")) { continue }
            last[key] = x
        }
        let new = last.filter { key, x in Clients.after(Clients.str(x, "id"), buildRead(person, key)) }
        let newest = new.max { a, b in Clients.after(Clients.str(b.value, "id"), Clients.str(a.value, "id")) }
        return ClientBuildCounts(all: last.count, new: new.count, newest: newest.map { key, x in
            ClientBuildCounts.Newest(key: key, text: Clients.str(x, "text"), at: Clients.str(x, "at"))
        })
    }

    private func names(_ url: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }

    /// everyone's, also of someone who isn't on the list any more
    func keptBuilds() -> [Clients.KeptBuild] {
        let root = dir.appendingPathComponent("builds")
        return names(root).filter(Clients.isBuildKey).flatMap { person in
            names(root.appendingPathComponent(person)).compactMap { keptBuild(person, $0) }
        }
    }
    func keptBuild(_ person: String, _ key: String) -> Clients.KeptBuild? {
        guard Clients.isBuildKey(person), Clients.isBuildKey(key) else { return nil }
        let at = buildFolder(person, key)
        var rounds: [Clients.KeptRound] = []
        for n in names(at) where n.hasSuffix(".json") && n != Clients.buildStateFile && n != Clients.buildReadFile {
            guard let v = Self.object(at.appendingPathComponent(n)), v["build"]?.object != nil else { continue }
            rounds.append(Clients.KeptRound(file: String(n.dropLast(5)), head: v))
        }
        guard !rounds.isEmpty else { return nil }
        rounds.sort { a, b in a.id == b.id ? a.file < b.file : Clients.after(b.id, a.id) }
        return Clients.KeptBuild(person: person, key: key, rounds: rounds, state: Self.object(at.appendingPathComponent(Clients.buildStateFile)))
    }

    /// one build as it is shown, and the lines its changes touch
    func build(_ k: Clients.KeptBuild, _ access: JSONValue?, _ marks: inout [Clients.Mark]) -> (build: ClientBuild, own: String)? {
        // (once one round was asked for, those that weren't are left out)
        let unasked = k.rounds.allSatisfy(\.unasked)
        let rounds = k.rounds.filter { unasked || !$0.unasked }
        guard let last = rounds.last else { return nil }
        let b = last.build

        // every change that ever came, as it last came: one gone from the newest round can still be taken
        var changes: [(round: Int, change: JSONValue)] = []
        var place: [String: Int] = [:]
        for (n, r) in rounds.enumerated() {
            for x in r.changes {
                let id = Clients.str(x, "id")
                if let i = place[id] { changes[i] = (n, x) } else { place[id] = changes.count; changes.append((n, x)) }
            }
        }
        for (n, r) in rounds.enumerated() {
            for s in ClientPatch.spans(r.changes) {
                guard let i = place[s.change], changes[i].round == n else { continue }
                marks.append(Clients.Mark(person: k.person, key: k.key, change: s.change, file: s.file, from: s.from, to: s.to, base: r.base))
            }
        }
        let decided = k.state?["changes"]
        let shown: [ClientBuildChange] = changes.map { c in change(c.change, in: rounds, at: c.round, decided?[Clients.str(c.change, "id")]) }

        let sent: [ClientBuild.Round] = rounds.map { r in
            ClientBuild.Round(round: r.file, at: Clients.str(r.head, "at"), note: Clients.clip(Clients.str(r.build, "note"), 2000), base: r.base, starting: r.starting,
                              changes: r.changes.map { Clients.str($0, "id") }, pictures: files(r.head).filter(\.isPicture))
        }
        let left: [ClientBuild.Left] = (b?["left"]?.array ?? []).map { x in
            ClientBuild.Left(id: Clients.str(x, "id"), title: Clients.clip(Clients.str(x, "title"), 200), broken: Clients.str(x, "why") == "broken")
        }
        let onList = people.first { $0.id == k.person }.flatMap { Clients.some($0.head, "name") }
        let feature: String? = b?["feature"]?.string
        let build = ClientBuild(client: id, person: k.person, personName: onList ?? Clients.some(last.head, "who") ?? k.person, key: k.key, feature: feature,
                                name: Clients.clip(Clients.str(b, "name"), 80), about: Clients.clip(Clients.str(b, "about"), 2000), note: Clients.clip(Clients.str(b, "note"), 2000),
                                at: Clients.str(last.head, "at"), base: last.base, sentLevel: ClientBuildLevel(rawValue: Clients.str(b, "level")), level: level(access),
                                access: Clients.some(access, "state"), starting: rounds.allSatisfy(\.starting), unasked: unasked,
                                unread: Clients.after(last.id, buildRead(k.person, k.key)), pictures: sent.last { !$0.pictures.isEmpty }?.pictures ?? [],
                                rounds: sent, changes: shown, left: left, newest: last.id)
        return (build, feature ?? Clients.str(b, "own"))
    }

    private func change(_ x: JSONValue, in rounds: [Clients.KeptRound], at n: Int, _ decided: JSONValue?) -> ClientBuildChange {
        let id = Clients.str(x, "id")
        let pieces: [ClientBuildChange.Piece] = ClientPatch.pieces(Clients.str(x, "patch")).map { p in
            ClientBuildChange.Piece(id: p.id, file: p.file, head: p.head, added: p.runs.reduce(0) { $0 + $1.added }, removed: p.runs.reduce(0) { $0 + $1.gone })
        }
        var files: [String] = []
        for p in pieces where !files.contains(p.file) { files.append(p.file) }
        let state = ClientBuildChange.State(rawValue: Clients.str(decided, "state"))
        // sent again another way since he decided
        let then = rounds.first { $0.file == Clients.str(decided, "file") }?.changes.first { Clients.str($0, "id") == id }
        let changed: Bool = state != nil && then.map { Clients.str($0, "patch") != Clients.str(x, "patch") } ?? false
        return ClientBuildChange(id: id, title: Clients.clip(Clients.str(x, "title"), 200), why: Clients.clip(Clients.str(x, "why"), 1000), at: Clients.str(x, "at"),
                                 round: rounds[n].file, inLast: n + 1 == rounds.count, files: files,
                                 added: pieces.reduce(0) { $0 + $1.added }, removed: pieces.reduce(0) { $0 + $1.removed }, pieces: pieces,
                                 state: state, stateAt: Clients.some(decided, "at"), said: Clients.some(decided, "text"),
                                 takenPieces: decided?["pieces"]?.array.map { $0.compactMap(\.string) }, changedSince: changed, touches: [])
    }
}

// MARK: - a patch

/// A patch as its pieces: the nth file's mth hunk is `n.m`, and a file with no hunks (a picture, a new name) is `n.0`. The laptop reads
/// the same ids (builds.rs `pieces`, builds.mjs `pieces`); Fixtures/shared/codev-build.json holds all three to it. It is read by its
/// bytes, since Swift takes "\r\n" as one character.
struct ClientPatch {
    /// One run of changed lines: where it stood (`old`, `gone` lines) and where it stands (`new`, `added` lines).
    struct Run {
        var old: Int
        var gone: Int
        var new: Int
        var added: Int
    }
    var id: String
    var file: String
    var head: String = ""
    var bytes: [UInt8]
    var runs: [Run] = []
    var movedFrom: String?
    var hasLines: Bool = true

    var text: String { String(decoding: bytes, as: UTF8.self) }

    /// The lines to show: without git's own, and without the mark in front of each.
    var lines: [ClientBuildCode.Line] {
        guard hasLines else { return [] }
        var out: [ClientBuildCode.Line] = []
        for raw in Self.split(bytes[...]).dropFirst() {
            let l = Self.trimmed(raw)
            let rest = String(decoding: l.dropFirst(), as: UTF8.self)
            switch l.first {
            case UInt8(ascii: "+"): out.append(.init(kind: .added, text: rest))
            case UInt8(ascii: "-"): out.append(.init(kind: .removed, text: rest))
            case UInt8(ascii: "\\"): continue
            default: out.append(.init(kind: .same, text: rest))
            }
        }
        return out
    }

    static func pieces(_ patch: String) -> [ClientPatch] {
        var out: [ClientPatch] = []
        var top = ClientPatch(id: "", file: "", bytes: [], hasLines: false)
        var n = 0, h = 0
        var old = 0, new = 0
        func flush() { if n > 0 && h == 0 { out.append(top) } }
        let all = Array(patch.utf8)
        for line in split(all[...]) {
            let l = trimmed(line)
            if starts(l, "diff --git ") {
                flush()
                n += 1
                h = 0
                let words = String(decoding: l, as: UTF8.self)
                var file = words.range(of: " b/", options: [.backwards, .literal]).map { String(words[$0.upperBound...]) } ?? ""
                while file.hasSuffix("\"") { file.removeLast() }
                top = ClientPatch(id: "\(n).0", file: file, bytes: Array(line), hasLines: false)
            } else if n == 0 {
                continue
            } else if starts(l, "@@ -") {
                h += 1
                let rest = String(decoding: l.dropFirst(4), as: UTF8.self)
                let nums = rest.split(separator: " ", omittingEmptySubsequences: false).prefix(2).map(place)
                let was = nums.first ?? (at: 0, count: 0)
                let now = nums.count > 1 ? nums[1] : (at: 0, count: 0)
                // (with no lines, git names the line before)
                old = was.at + (was.count == 0 ? 1 : 0)
                new = now.at + (now.count == 0 ? 1 : 0)
                let head = rest.range(of: "@@", options: .literal).map { Clients.clip(String(rest[$0.upperBound...]), 120) } ?? ""
                out.append(ClientPatch(id: "\(n).\(h)", file: top.file, head: head, bytes: Array(line)))
            } else if h == 0 {
                top.bytes += line
                if starts(l, "+++ b/") {
                    top.file = String(decoding: l.dropFirst(6), as: UTF8.self)
                    while top.file.hasSuffix("\t") { top.file.removeLast() }
                } else if starts(l, "rename from ") {
                    top.movedFrom = String(decoding: l.dropFirst(12), as: UTF8.self)
                }
            } else {
                let i = out.count - 1
                out[i].bytes += line
                var gone = 0, added = 0
                switch l.first {
                case UInt8(ascii: "-"): gone = 1
                case UInt8(ascii: "+"): added = 1
                case UInt8(ascii: "\\"): continue
                default:
                    old += 1
                    new += 1
                    continue
                }
                if let r = out[i].runs.last, r.old + r.gone == old, r.new + r.added == new {
                    let j = out[i].runs.count - 1
                    out[i].runs[j].gone += gone
                    out[i].runs[j].added += added
                } else {
                    out[i].runs.append(Run(old: old, gone: gone, new: new, added: added))
                }
                old += gone
                new += added
            }
        }
        flush()
        return out
    }

    /// Where each change of a round is on what they were sent, whatever the changes before it moved.
    static func spans(_ changes: [JSONValue]) -> [(change: String, file: String, from: Int, to: Int)] {
        var out: [(change: String, file: String, from: Int, to: Int)] = []
        var past: [String: [[Run]]] = [:]
        for c in changes {
            var here: [String: [Run]] = [:]
            for p in pieces(Clients.str(c, "patch")) { here[p.file, default: []] += p.runs }
            for file in here.keys.sorted() {
                let runs = here[file] ?? []
                let was = past[file] ?? []
                for r in runs {
                    var from = r.old, to = r.old + r.gone
                    for w in was.reversed() {
                        from = before(w, from, end: false)
                        to = before(w, to, end: true)
                    }
                    out.append((change: Clients.str(c, "id"), file: file, from: from, to: to))
                }
                past[file, default: []].append(runs)
            }
        }
        return out
    }

    /// A place in a file after `runs`, as the place it was before them (`end`: the far side of a run it falls in).
    private static func before(_ runs: [Run], _ p: Int, end: Bool) -> Int {
        var shift = 0
        for r in runs {
            if p < r.new { break }
            if p <= r.new + r.added { return r.old + (end ? r.gone : 0) }
            shift += r.added - r.gone
        }
        return p - shift
    }

    /// `12,3` of a hunk's head: a line and how many (held to what a file can have, so no number someone sends can overflow)
    private static func place(_ s: Substring) -> (at: Int, count: Int) {
        let parts = s.drop { $0 == "+" }.split(separator: ",", omittingEmptySubsequences: false)
        func whole(_ i: Int, _ none: Int) -> Int { parts.count > i ? min(max(Int(parts[i]) ?? none, 0), 1_000_000_000) : none }
        return (at: whole(0, 0), count: whole(1, 1))
    }

    /// Each line with its end.
    private static func split(_ all: ArraySlice<UInt8>) -> [ArraySlice<UInt8>] {
        var out: [ArraySlice<UInt8>] = []
        var from = all.startIndex
        for i in all.indices where all[i] == 10 {
            out.append(all[from...i])
            from = i + 1
        }
        if from < all.endIndex { out.append(all[from...]) }
        return out
    }
    private static func trimmed(_ l: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        var l = l
        while let c = l.last, c == 10 || c == 13 { l.removeLast() }
        return l
    }
    private static func starts(_ l: ArraySlice<UInt8>, _ s: StaticString) -> Bool {
        s.withUTF8Buffer { l.starts(with: $0) }
    }
}
