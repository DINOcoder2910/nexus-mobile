import Foundation

/// The linked Brain: what the backend's `linksOf`, `linkMap` and `linkGraph` answer (nexus ties.rs) and what the laptop's screens
/// work out from it (nexus desktop/src/brain/Linked.tsx and BrainMap.tsx), without the drawing. The links themselves are only ever
/// worked out by the Rust core; the map's places come from each thing's key, so it has the same shape on every device.
public enum BrainLinks {

    // MARK: what the backend answers

    /// Where a linked thing opens.
    public struct Open: Equatable, Hashable, Sendable {
        public var kind: String, id: String?, path: String?, name: String?, subject: String?, code: String?
        public init(kind: String, id: String? = nil, path: String? = nil, name: String? = nil, subject: String? = nil, code: String? = nil) {
            self.kind = kind; self.id = id; self.path = path; self.name = name; self.subject = subject; self.code = code
        }
        public static func read(_ v: JSONValue) -> Open? {
            guard let kind = v["kind"]?.string else { return nil }
            return Open(kind: kind, id: v["id"]?.string, path: v["path"]?.string, name: v["name"]?.string, subject: v["subject"]?.string, code: v["code"]?.string)
        }
    }

    /// A linked thing. `open` is nil for one that is gone; `subject` is its subject's name.
    public struct Node: Equatable, Hashable, Sendable, Identifiable {
        public var key: String, kind: String, title: String, hub: Bool, subject: String?, open: Open?
        public var id: String { key }
        public init(key: String, kind: String, title: String, hub: Bool = false, subject: String? = nil, open: Open? = nil) {
            self.key = key; self.kind = kind; self.title = title; self.hub = hub; self.subject = subject; self.open = open
        }
        public static func read(_ v: JSONValue) -> Node? {
            guard let key = v["key"]?.string else { return nil }
            return Node(key: key, kind: v["kind"]?.string ?? "", title: v["title"]?.string ?? key, hub: v["hub"]?.bool ?? false,
                        subject: v["subject"]?.string, open: v["open"].flatMap(Open.read))
        }
    }

    /// A thing at the other end of a link, with who made the link and why.
    public struct Item: Equatable, Hashable, Sendable {
        public var node: Node, by: String, why: String?, sure: Double?, since: String?, until: String?, from: String, to: String
        public init(node: Node, by: String = "data", why: String? = nil, sure: Double? = nil, since: String? = nil, until: String? = nil,
                    from: String = "", to: String = "") {
            self.node = node; self.by = by; self.why = why; self.sure = sure; self.since = since; self.until = until; self.from = from; self.to = to
        }
        public static func read(_ v: JSONValue) -> Item? {
            guard let node = Node.read(v) else { return nil }
            return Item(node: node, by: v["by"]?.string ?? "data", why: v["why"]?.string, sure: v["sure"]?.number, since: v["since"]?.string,
                        until: v["until"]?.string, from: v["from"]?.string ?? "", to: v["to"]?.string ?? "")
        }
    }

    /// One Linked row: every link of a type on one side ("Part of"). `total` can be more than `items` (the backend sends 60).
    public struct Group: Equatable, Sendable, Identifiable {
        public var type: String, out: Bool, label: String, total: Int, items: [Item]
        public var id: String { "\(type)|\(out)" }
        public init(type: String, out: Bool, label: String, total: Int, items: [Item]) {
            self.type = type; self.out = out; self.label = label; self.total = total; self.items = items
        }
        public static func read(_ v: JSONValue) -> Group? {
            guard let type = v["type"]?.string else { return nil }
            let items = list(v["items"], Item.read)
            return Group(type: type, out: v["out"]?.bool ?? true, label: v["label"]?.string ?? type, total: int(v["total"]) ?? items.count, items: items)
        }
    }

    /// `linksOf`. While `reading` (the links are still being worked out) ask again in `readAgain` seconds; `node` can then be nil.
    public struct Answer: Equatable, Sendable {
        public var node: Node?, groups: [Group], count: Int, reading: Bool
        public init(node: Node?, groups: [Group] = [], count: Int = 0, reading: Bool = false) {
            self.node = node; self.groups = groups; self.count = count; self.reading = reading
        }
        public static func read(_ v: JSONValue) -> Answer? {
            guard v.object != nil else { return nil }
            return Answer(node: v["node"].flatMap(Node.read), groups: list(v["groups"], Group.read), count: int(v["count"]) ?? 0, reading: v["reading"]?.bool ?? false)
        }
    }

    /// How soon a screen asks again while the backend answers `reading`, in seconds.
    public static let readAgain = 1.5

    /// `linkMap`: a thing and what is one link away.
    public struct RingMap: Equatable, Sendable {
        public struct Edge: Equatable, Hashable, Sendable {
            public var from: String, to: String, type: String
            public init(from: String, to: String, type: String) { self.from = from; self.to = to; self.type = type }
        }
        public var center: Node?, nodes: [Node], edges: [Edge], reading: Bool
        public init(center: Node?, nodes: [Node] = [], edges: [Edge] = [], reading: Bool = false) {
            self.center = center; self.nodes = nodes; self.edges = edges; self.reading = reading
        }
        public static func read(_ v: JSONValue) -> RingMap? {
            guard v.object != nil else { return nil }
            let edges = list(v["edges"]) { e -> Edge? in
                guard let from = e["from"]?.string, let to = e["to"]?.string else { return nil }
                return Edge(from: from, to: to, type: e["type"]?.string ?? "")
            }
            return RingMap(center: v["center"].flatMap(Node.read), nodes: list(v["nodes"], Node.read), edges: edges, reading: v["reading"]?.bool ?? false)
        }
        /// One or two links read better as the list: the map shows from three.
        public var worthDrawing: Bool { center != nil && nodes.count >= 3 }
        /// The link types on the map, for its legend, in the order they come.
        public var types: [String] {
            var seen = Set<String>()
            return edges.map(\.type).filter { seen.insert($0).inserted }
        }
        /// Whether a line touches the middle (drawn stronger than one between two things around it).
        public func atCenter(_ e: Edge) -> Bool { e.from == center?.key || e.to == center?.key }
    }

    /// A thing in `linkGraph`: `d` is how many links it has, `h` the hub it sits beside (its index, or -1).
    public struct GNode: Equatable, Hashable, Sendable {
        public var k: String, kind: String, t: String, s: String?, hub: Bool, d: Int, h: Int, open: Open?
        public init(k: String, kind: String, t: String, s: String? = nil, hub: Bool = false, d: Int = 0, h: Int = -1, open: Open? = nil) {
            self.k = k; self.kind = kind; self.t = t; self.s = s; self.hub = hub; self.d = d; self.h = h; self.open = open
        }
        public static func read(_ v: JSONValue) -> GNode? {
            guard let k = v["k"]?.string else { return nil }
            return GNode(k: k, kind: v["kind"]?.string ?? "", t: v["t"]?.string ?? k, s: v["s"]?.string, hub: v["hub"]?.bool ?? false,
                         d: int(v["d"]) ?? 0, h: int(v["h"]) ?? -1, open: v["open"].flatMap(Open.read))
        }
        public var node: Node { Node(key: k, kind: kind, title: t, hub: hub, subject: s, open: open) }
    }

    /// `linkGraph`: everything linked. What each thing touches is worked out once, when it is made (his data: about 4,500 things and
    /// 8,500 links), so a card or a lit neighbourhood doesn't go through every link again.
    public struct Graph: Equatable, Sendable {
        public struct Edge: Equatable, Hashable, Sendable {
            public var from: Int, to: Int, type: Int
            public init(_ from: Int, _ to: Int, _ type: Int) { self.from = from; self.to = to; self.type = type }
        }
        public struct Count: Equatable, Sendable {
            public var hubs: Int, things: Int, links: Int, alone: Int
            public init(hubs: Int = 0, things: Int = 0, links: Int = 0, alone: Int = 0) {
                self.hubs = hubs; self.things = things; self.links = links; self.alone = alone
            }
        }
        /// A link seen from one of its ends: the thing at the other end and the link's type.
        struct Touch: Sendable { var other: Int, type: Int }

        public let types: [String], nodes: [GNode], edges: [Edge], count: Count, reading: Bool
        /// Node numbers, the most linked first: the order names are drawn in.
        public let ranked: [Int]
        let touches: [[Touch]]
        let lower: [String]
        let byKey: [String: Int]

        /// Links to a thing that isn't in `nodes`, or of a type that isn't in `types`, are left out.
        public init(types: [String], nodes: [GNode], edges: [Edge], count: Count = Count(), reading: Bool = false) {
            let good = edges.filter { nodes.indices.contains($0.from) && nodes.indices.contains($0.to) && types.indices.contains($0.type) }
            var touches = [[Touch]](repeating: [], count: nodes.count)
            for e in good {
                touches[e.from].append(Touch(other: e.to, type: e.type))
                if e.from != e.to { touches[e.to].append(Touch(other: e.from, type: e.type)) }
            }
            self.types = types; self.nodes = nodes; self.edges = good; self.count = count; self.reading = reading
            self.touches = touches
            ranked = nodes.indices.sorted { nodes[$0].d != nodes[$1].d ? nodes[$0].d > nodes[$1].d : $0 < $1 }
            lower = nodes.map { $0.t.lowercased() }
            byKey = Dictionary(nodes.enumerated().map { ($1.k, $0) }, uniquingKeysWith: { a, _ in a })
        }
        public static func read(_ v: JSONValue) -> Graph? {
            guard v.object != nil else { return nil }
            // (a node that can't be read keeps its place: the links and home hubs are numbers into this list)
            let nodes = (v["nodes"]?.array ?? []).map { GNode.read($0) ?? GNode(k: "", kind: "gone", t: "") }
            let edges = list(v["edges"]) { e -> Edge? in
                guard let a = e.array, a.count >= 3, let from = int(a[0]), let to = int(a[1]), let type = int(a[2]) else { return nil }
                return Edge(from, to, type)
            }
            let c = v["count"]
            let count = Count(hubs: int(c?["hubs"]) ?? 0, things: int(c?["things"]) ?? 0, links: int(c?["links"]) ?? 0, alone: int(c?["alone"]) ?? 0)
            return Graph(types: (v["types"]?.array ?? []).map { $0.string ?? "" }, nodes: nodes, edges: edges, count: count, reading: v["reading"]?.bool ?? false)
        }
        public static func == (a: Graph, b: Graph) -> Bool {
            a.reading == b.reading && a.count == b.count && a.types == b.types && a.nodes == b.nodes && a.edges == b.edges
        }
        /// Where a thing is in `nodes`.
        public func index(of key: String) -> Int? { byKey[key] }
        /// What a thing is linked to, each once, in the links' order.
        public func near(_ i: Int) -> [Int] {
            guard touches.indices.contains(i) else { return [] }
            var seen = Set<Int>()
            return touches[i].map(\.other).filter { seen.insert($0).inserted }
        }
    }

    /// The weekly tidy-up, kept in the synced file links/lint.json.
    public struct Lint: Equatable, Sendable {
        public struct Pair: Equatable, Hashable, Sendable {
            public var a: Node, b: Node
            public init(a: Node, b: Node) { self.a = a; self.b = b }
        }
        public struct Loose: Equatable, Hashable, Sendable {
            public var subject: Node, count: Int
            public init(subject: Node, count: Int) { self.subject = subject; self.count = count }
        }
        public static let path = "links/lint.json"
        public var day: String, orphans: [Node], duplicates: [Pair], loose: [Loose], links: Int, things: Int, hubs: Int
        public init(day: String = "", orphans: [Node] = [], duplicates: [Pair] = [], loose: [Loose] = [], links: Int = 0, things: Int = 0, hubs: Int = 0) {
            self.day = day; self.orphans = orphans; self.duplicates = duplicates; self.loose = loose
            self.links = links; self.things = things; self.hubs = hubs
        }
        public static func read(_ v: JSONValue) -> Lint? {
            guard v.object != nil else { return nil }
            let pairs = list(v["duplicates"]) { d -> Pair? in
                guard let a = d["a"].flatMap(Node.read), let b = d["b"].flatMap(Node.read) else { return nil }
                return Pair(a: a, b: b)
            }
            let loose = list(v["loose"]) { l -> Loose? in
                guard let s = l["subject"].flatMap(Node.read) else { return nil }
                return Loose(subject: s, count: int(l["count"]) ?? 0)
            }
            return Lint(day: v["day"]?.string ?? "", orphans: list(v["orphans"], Node.read), duplicates: pairs, loose: loose,
                        links: int(v["links"]) ?? 0, things: int(v["things"]) ?? 0, hubs: int(v["hubs"]) ?? 0)
        }
    }

    static func list<T>(_ v: JSONValue?, _ read: (JSONValue) -> T?) -> [T] { (v?.array ?? []).compactMap(read) }
    static func int(_ v: JSONValue?) -> Int? { v?.number.flatMap { Int(exactly: $0.rounded()) } }

    // MARK: words

    /// Who made a link, said plainly.
    public static func madeBy(_ i: Item) -> String {
        let why = (i.why ?? "").isEmpty ? "" : "\(i.why ?? ""). "
        let past = (i.until ?? "").isEmpty ? "" : "Until \(i.until ?? ""). "
        switch i.by {
        case "decider": return "\(past)\(why)Linked by the decision model."
        case "haiku": return "\(past)\(why)Linked by Claude (Haiku)."
        case "claude": return "\(past)\(why)Claude filed it here."
        default: return "\(past)From where it is in your data."
        }
    }

    static let kindWords = [
        "subject": "Subject", "unit": "Unit", "exam": "Exam", "college": "College", "project": "Project", "person": "Person", "topic": "Topic",
        "place": "Place", "task": "Task", "pdf": "PDF", "board": "Board", "note": "Note", "lesson": "Lesson", "deck": "Deck",
        "recording": "Recording", "idea": "Idea", "brain": "Kept", "mail": "Mail", "file": "File",
    ]
    public static func kindWord(_ kind: String) -> String { kindWords[kind] ?? kind }

    /// A title cut to `n` characters, the last one "…".
    public static func short(_ t: String, _ n: Int) -> String { t.count > n ? "\(t.prefix(max(0, n - 1)))…" : t }

    // MARK: the small map

    /// Where a thing sits on the small map. `side` is where its name goes: 1 to its right, -1 to its left, 0 in the middle (above it
    /// when `above`, else under it), so names stay outside the ring.
    public struct Spot: Equatable, Sendable {
        public var key: String, x: Double, y: Double, side: Int, above: Bool
        public init(key: String, x: Double, y: Double, side: Int, above: Bool) {
            self.key = key; self.x = x; self.y = y; self.side = side; self.above = above
        }
    }

    /// The places of `nodes` around the middle (width / 2, height / 2), in their order. At the laptop's 680 by 320 they are the laptop's.
    public static func ring(_ nodes: [Node], width: Double, height: Double) -> [Spot] {
        let rx = width * 190 / 680, ry = height * 120 / 320
        return nodes.enumerated().map { i, n in
            let a = Double(i) / Double(nodes.count) * Double.pi * 2 - Double.pi / 2 + 0.01
            let c = cos(a), s = sin(a)
            return Spot(key: n.key, x: width / 2 + c * rx, y: height / 2 + s * ry, side: abs(c) < 0.2 ? 0 : (c > 0 ? 1 : -1), above: s < 0)
        }
    }

    // MARK: the hubs list

    /// The kinds of hub on the Brain's front page, in order (units sit on their subject's page).
    public static let hubHeads: [(kind: String, head: String)] = [
        ("subject", "Subjects"), ("exam", "Exams"), ("college", "Colleges"), ("project", "Projects"), ("person", "People"), ("topic", "Topics"),
        ("place", "Other places"),
    ]
    /// How many of a long group show before "Show all".
    public static let hubFold = 8

    /// A hub's row. Hubs that share a name ("Paper 1 exam" in six subjects) show their subject as `title` and the name as `sub`.
    public struct HubRow: Equatable, Sendable, Identifiable {
        public var node: Node, title: String, sub: String?, count: Int
        public var id: String { node.key }
        public init(node: Node, title: String, sub: String? = nil, count: Int) {
            self.node = node; self.title = title; self.sub = sub; self.count = count
        }
    }
    public struct HubGroup: Equatable, Sendable, Identifiable {
        public var kind: String, head: String, rows: [HubRow]
        public var id: String { kind }
        public init(kind: String, head: String, rows: [HubRow]) { self.kind = kind; self.head = head; self.rows = rows }
        /// The number beside the heading: only a long group has one.
        public var number: Int? { rows.count > BrainLinks.hubFold ? rows.count : nil }
        /// The rows to show; when fewer than all, "Show all N" follows. Subjects always show whole.
        public func shown(all: Bool) -> [HubRow] { all || kind == "subject" ? rows : Array(rows.prefix(BrainLinks.hubFold)) }
    }

    /// The hubs list from the whole graph (not from `linkHubs`: that command writes the tidy-up's file).
    public static func hubGroups(_ g: Graph) -> [HubGroup] {
        var byKind: [String: [Int]] = [:]
        for (i, n) in g.nodes.enumerated() where n.hub { byKind[n.kind, default: []].append(i) }
        return hubHeads.compactMap { kind, head in
            guard let list = byKind[kind] else { return nil }
            var times: [String: Int] = [:]
            for i in list { times[g.lower[i], default: 0] += 1 }
            let sorted = list.sorted { g.lower[$0] != g.lower[$1] ? g.lower[$0] < g.lower[$1] : $0 < $1 }
            let rows = sorted.map { i -> HubRow in
                let n = g.nodes[i]
                guard times[g.lower[i], default: 0] > 1, let subject = n.s, !subject.isEmpty else { return HubRow(node: n.node, title: n.t, count: n.d) }
                let sub = kind == "exam" ? n.t.replacingOccurrences(of: "\\s*exam$", with: "", options: [.regularExpression, .caseInsensitive]) : n.t
                return HubRow(node: n.node, title: subject, sub: sub, count: n.d)
            }
            return HubGroup(kind: kind, head: head, rows: rows)
        }
    }

    // MARK: the whole map

    /// Where a thing is on the map and how big its dot is. `hue` is "ws:<subject name>", a kind of thing, or "alone".
    public struct Placed: Equatable, Sendable {
        public var x: Double, y: Double, r: Double, hue: String, hub: Bool
        public init(x: Double, y: Double, r: Double, hue: String, hub: Bool = false) {
            self.x = x; self.y = y; self.r = r; self.hue = hue; self.hub = hub
        }
    }

    /// A number from a key, the same every time and on every device (FNV-1a over UTF-16, as the laptop's).
    static func hash(_ k: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for u in k.utf16 { h = (h ^ UInt32(u)) &* 16_777_619 }
        return h
    }
    static func unit(_ h: UInt32) -> Double { Double(h % 100_000) / 100_000 }

    /// Where the hubs that belong to no subject gather, inside the ring of subjects.
    static let camp: [String: (Double, Double)] = [
        "person": (-130, -45), "topic": (130, -45), "project": (125, 75), "college": (-125, 75), "place": (0, -125),
    ]
    static let trayStep = 15.0

    /// The tray at the map's foot: what nothing links to yet (`n` things), in rows.
    public struct Tray: Equatable, Sendable {
        public var x: Double, y: Double, w: Double, h: Double, n: Int
    }

    /// Where everything is. `reach`: how far each thing's own things lie around it.
    public struct Placement: Equatable, Sendable {
        public var pos: [Placed], tray: Tray?, reach: [Double]
    }

    /// The hubs that are a cluster of their own on the map.
    static let rootKinds: Set<String> = ["subject", "college", "project", "person", "topic", "place"]
    static func isRoot(_ n: GNode) -> Bool { n.d > 0 && rootKinds.contains(n.kind) }

    /// A topic called what a subject, a person or a college is called is that one's, not a second cluster beside it: its things and
    /// links go to the other, and `stands` says which key stands for it now. (This, `layout`, `rootsOf` and `between` are ports of the
    /// laptop's desktop/src/brain/mapdraw.ts, number for number: change both together.)
    public static func joined(_ g: Graph) -> (graph: Graph, stands: [String: String]) {
        let nodes = g.nodes
        var named: [String: Int] = [:]
        for (i, n) in nodes.enumerated() where isRoot(n) && n.kind != "topic" { named[g.lower[i]] = i }
        let to: [Int] = nodes.indices.map { nodes[$0].kind == "topic" ? named[g.lower[$0]] ?? $0 : $0 }
        guard to.enumerated().contains(where: { $0.offset != $0.element }) else { return (g, [:]) }
        var at = [Int](repeating: -1, count: nodes.count)
        var out: [GNode] = [], stands: [String: String] = [:]
        for (i, n) in nodes.enumerated() {
            if to[i] == i { at[i] = out.count; out.append(n) } else { stands[n.k] = nodes[to[i]].k }
        }
        func now(_ i: Int) -> Int { at[to[i]] }
        for i in out.indices where nodes.indices.contains(out[i].h) { out[i].h = now(out[i].h) }
        let edges: [Graph.Edge] = g.edges.compactMap { e in
            let a = now(e.from), b = now(e.to)
            return a == b ? nil : Graph.Edge(a, b, e.type)
        }
        for (i, n) in nodes.enumerated() where to[i] != i { out[now(i)].d += n.d }
        return (Graph(types: g.types, nodes: out, edges: edges, count: g.count, reading: g.reading), stands)
    }

    /// Which cluster each thing is in (the hub at the end of its homes), -1 for one in none.
    public static func rootsOf(_ g: Graph) -> [Int] {
        let nodes = g.nodes
        var top = [Int](repeating: -2, count: nodes.count)
        func rootOf(_ i: Int, _ depth: Int) -> Int {
            if top[i] != -2 { return top[i] }
            let n = nodes[i]
            top[i] = isRoot(n) ? i : nodes.indices.contains(n.h) && n.h != i && depth < 8 ? rootOf(n.h, depth + 1) : -1
            return top[i]
        }
        for i in nodes.indices { _ = rootOf(i, 0) }
        return top
    }

    /// What two clusters share, as one line of the map: `n` links.
    public struct Shared: Equatable, Sendable {
        public var a: Int, b: Int, n: Int
        /// which way its curve bends, from the two keys
        public var bendsUp: Bool
    }

    /// How many links each two clusters share, in the links' order.
    public static func between(_ g: Graph, _ root: [Int]) -> [Shared] {
        var out: [Shared] = [], at: [Int: Int] = [:]
        for e in g.edges {
            let p = root[e.from], q = root[e.to]
            if p < 0 || q < 0 || p == q { continue }
            let a = min(p, q), b = max(p, q), k = a * g.nodes.count + b
            if let i = at[k] { out[i].n += 1 } else {
                at[k] = out.count
                out.append(Shared(a: a, b: b, n: 1, bendsUp: hash(g.nodes[a].k + g.nodes[b].k) % 2 == 1))
            }
        }
        return out
    }

    /// The strongest of those only: with everything a little about everything else, all of them would be a net over the picture.
    public static func curves(_ g: Graph, _ root: [Int]) -> [Shared] {
        let clusters = root.enumerated().reduce(0) { $0 + ($1.offset == $1.element ? 1 : 0) }
        let most = max(12, Int((1.5 * Double(clusters)).rounded()))
        let sorted = between(g, root).enumerated().sorted { $0.element.n != $1.element.n ? $0.element.n > $1.element.n : $0.offset < $1.offset }
        return sorted.prefix(most).map(\.element)
    }

    /// What belongs to a thing whose page is open: everything under it, and what it is linked to.
    public static func family(_ g: Graph, _ at: Int) -> Set<Int> {
        guard g.nodes.indices.contains(at) else { return [] }
        var out = Set(g.near(at)).union([at])
        for i in g.nodes.indices {
            var j = i, depth = 0
            while j != at, depth < 8, g.nodes.indices.contains(g.nodes[j].h), g.nodes[j].h != j { j = g.nodes[j].h; depth += 1 }
            if j == at { out.insert(i) }
        }
        return out
    }

    /// Where each thing goes: subjects on a ring (each with the room its things need), everything else around its home hub, from its
    /// own key; clusters stand clear of each other; what nothing links to is in rows in a tray under it all. `pane`: for a place about
    /// as tall as it is wide.
    public static func layout(_ g: Graph, pane: Bool = false) -> Placement {
        let nodes = g.nodes
        let english = Locale(identifier: "en")
        let subjects = nodes.indices.filter { nodes[$0].kind == "subject" && nodes[$0].d > 0 }.sorted {
            let c = nodes[$0].k.compare(nodes[$1].k, options: [], range: nil, locale: english) // (the laptop's localeCompare)
            return c == .orderedSame ? $0 < $1 : c == .orderedAscending
        }
        let wide = pane ? 1.08 : 1.8, tall = pane ? 1.12 : 0.86
        var kids = [Int](repeating: 0, count: nodes.count)
        for n in nodes where nodes.indices.contains(n.h) { kids[n.h] += 1 }
        let reach: [Double] = nodes.indices.map { i in
            let m = Double(max(1, kids[i])).squareRoot()
            return nodes[i].kind == "subject" ? 40 + 13 * m : 10 + 5 * m
        }
        var out = [Placed?](repeating: nil, count: nodes.count)
        func hueOf(_ n: GNode) -> String { if let s = n.s, !s.isEmpty { return "ws:\(s)" } else { return n.kind } }

        // each subject's share of the ring is the room it needs, so two busy ones never run into each other
        let need: [Double] = subjects.map { reach[$0] + 45 }
        let all: Double = need.reduce(0, +)
        let ring: Double = max(235 + (need.max() ?? 0) * 0.8, (2 * all) / (Double.pi * 2 * tall))
        var before: Double = -(need.first ?? 0)
        for (j, i) in subjects.enumerated() {
            let a: Double = ((before + need[j]) / all) * Double.pi - Double.pi / 2
            before += 2 * need[j]
            out[i] = Placed(x: cos(a) * ring * wide, y: sin(a) * ring * tall, r: 0, hue: hueOf(nodes[i]))
        }

        func place(_ i: Int, _ depth: Int) -> Placed {
            if let have = out[i] { return have }
            let n = nodes[i], h = hash(n.k)
            let a: Double = unit(h) * Double.pi * 2, far: Double = unit(h >> 7).squareRoot()
            let p: Placed
            if nodes.indices.contains(n.h), n.h != i, depth < 6 {
                let home = place(n.h, depth + 1)
                let d: Double = reach[n.h] * (0.35 + 0.65 * far)
                p = Placed(x: home.x + cos(a) * d, y: home.y + sin(a) * d, r: 0, hue: (n.s ?? "").isEmpty ? home.hue : hueOf(n))
            } else {
                let c = camp[n.kind] ?? (0, 0)
                let d: Double = 78 * far
                p = Placed(x: (c.0 + cos(a) * d) * 1.4, y: c.1 + sin(a) * d, r: 0, hue: hueOf(n))
            }
            out[i] = p
            return p
        }

        let tops = nodes.indices.filter { isRoot(nodes[$0]) && nodes[$0].h < 0 }
        for (i, p) in zip(tops, apart(nodes, reach, tops, tops.map { place($0, 0) })) { out[i] = p }

        var loose: [Int] = [], foot = 0.0
        for (i, n) in nodes.enumerated() { if n.d == 0 { loose.append(i) } else { foot = max(foot, place(i, 0).y) } }
        var tray: Tray?
        if !loose.isEmpty {
            let cols = min(loose.count, max(12, Int(((ring * wide * 1.6) / trayStep).rounded(.down))))
            let rows = (loose.count + cols - 1) / cols
            let w = Double(cols) * trayStep + 14, h = Double(rows) * trayStep + 14
            let t = Tray(x: -w / 2, y: foot + 110, w: w, h: h, n: loose.count)
            for (j, i) in loose.enumerated() {
                let x: Double = t.x + 7 + (Double(j % cols) + 0.5) * trayStep, y: Double = t.y + 7 + (Double(j / cols) + 0.5) * trayStep
                out[i] = Placed(x: x, y: y, r: 0, hue: "alone")
            }
            tray = t
        }
        let pos: [Placed] = nodes.indices.map { i in
            var p = place(i, 0)
            p.hub = nodes[i].hub && nodes[i].d > 0
            p.r = p.hub ? min(11, 3 + Double(nodes[i].d).squareRoot() * 0.6) : 1.8
            return p
        }
        return Placement(pos: pos, tray: tray, reach: reach)
    }

    /// Clusters stand clear of each other, names and all: pushed apart from where their own keys put them, so each stays near its place.
    private static func apart(_ nodes: [GNode], _ reach: [Double], _ tops: [Int], _ start: [Placed]) -> [Placed] {
        var at = start
        let room: [Double] = tops.map { reach[$0] + (nodes[$0].kind == "subject" ? 34 : 27) }
        for t in 0..<120 {
            var hit = false
            for a in at.indices { at[a].x *= 0.994; at[a].y *= 0.994 }
            for a in at.indices {
                for b in at.indices where b > a {
                    let both: Double = room[a] + room[b]
                    var dx: Double = at[b].x - at[a].x, dy: Double = at[b].y - at[a].y
                    let d: Double = (dx * dx + dy * dy).squareRoot()
                    if d >= both { continue }
                    if d < 0.01 {
                        let w: Double = unit(hash(nodes[tops[b]].k)) * Double.pi * 2
                        dx = cos(w); dy = sin(w)
                    } else { dx /= d; dy /= d }
                    // (the bigger of the two moves less)
                    let push: Double = (both - d) * 0.5, mine: Double = room[b] / both
                    at[a].x -= dx * push * mine; at[a].y -= dy * push * mine
                    at[b].x += dx * push * (1 - mine); at[b].y += dy * push * (1 - mine)
                    hit = true
                }
            }
            if !hit && t > 60 { break }
        }
        return at
    }

    /// How the map is looked at: `s` points for each of its units, moved by `x`, `y` (in its units) from the middle of the screen.
    public struct Camera: Equatable, Sendable {
        public var s: Double, x: Double, y: Double
        public init(s: Double = 1, x: Double = 0, y: Double = 0) { self.s = s; self.x = x; self.y = y }

        public func toScreen(_ p: Placed, width: Double, height: Double) -> (x: Double, y: Double) {
            (width / 2 + (p.x + x) * s, height / 2 + (p.y + y) * s)
        }
        /// Zoomed by `f`, what is under (atX, atY) staying where it is; 0.15 to 14 as on the laptop.
        public func zoomed(by f: Double, atX: Double, atY: Double, width: Double, height: Double) -> Camera {
            guard s > 0, f > 0 else { return self }
            let to = min(14, max(min(0.15, s), s * f)), dx = atX - width / 2, dy = atY - height / 2
            return Camera(s: to, x: dx / to - dx / s + x, y: dy / to - dy / s + y)
        }
        /// Moved by a drag of `dx`, `dy` points.
        public func moved(dx: Double, dy: Double) -> Camera { s > 0 ? Camera(s: s, x: x + dx / s, y: y + dy / s) : self }
        /// With a thing in the middle (3 when it is picked or found; the laptop opens the map on a thing at 2.6).
        public static func on(_ p: Placed, s: Double = 3) -> Camera { Camera(s: s, x: -p.x, y: -p.y) }
    }

    /// Everything in sight.
    public static func fit(_ placed: [Placed], width: Double, height: Double) -> Camera {
        guard let first = placed.first, width > 0, height > 0 else { return Camera() }
        var x0 = first.x, x1 = first.x, y0 = first.y, y1 = first.y
        for p in placed { x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
        return Camera(s: min(width / (x1 - x0 + 120), height / (y1 - y0 + 120)), x: -(x0 + x1) / 2, y: -(y0 + y1) / 2)
    }

    /// Every cluster in sight with its things (the tray only where there is nothing else), clear of what stands over the map's top and foot.
    public static func whole(_ p: Placement, _ g: Graph, _ root: [Int], width: Double, height: Double, top: Double = 50, foot: Double = 34) -> Camera {
        var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
        for (i, a) in p.pos.enumerated() where g.nodes[i].d > 0 {
            let r: Double = root[i] == i ? p.reach[i] : 0
            x0 = min(x0, a.x - r); x1 = max(x1, a.x + r); y0 = min(y0, a.y - r); y1 = max(y1, a.y + r)
        }
        if !x0.isFinite {
            guard let t = p.tray else { return Camera() }
            x0 = t.x; x1 = t.x + t.w; y0 = t.y; y1 = t.y + t.h
        }
        let across: Double = (width - 56) / max(1, x1 - x0), down: Double = (height - top - foot) / max(1, y1 - y0)
        let s: Double = max(0.02, min(1.6, across, down))
        return Camera(s: s, x: -(x0 + x1) / 2, y: -(y0 + y1) / 2 + (top - foot) / 2 / s)
    }

    /// One thing in the middle: a hub with all that is around it, anything else close up.
    public static func onto(_ p: Placement, _ i: Int, width: Double, height: Double, least: Double = 0) -> Camera {
        guard p.pos[i].hub else { return .on(p.pos[i], s: max(least, 3)) }
        return .on(p.pos[i], s: min(3.2, max(least, (min(width, height) * 0.38) / (p.reach[i] + 14))))
    }
    /// The thing a finger at (x, y) on the screen means, or nil: the nearest dot within `reach` points (the biggest dot is drawn under 18).
    /// A hub counts as `hubLead` points nearer than it is, so it wins over the small dots crowded around it, yet a dot
    /// touched well away from the hub's middle is still that dot.
    public static func hitTest(_ placed: [Placed], x: Double, y: Double, camera: Camera, width: Double, height: Double,
                               reach: Double = 22, hubLead: Double = 8) -> Int? {
        var best: Int?, least = Double.infinity
        for (i, p) in placed.enumerated() {
            let at = camera.toScreen(p, width: width, height: height)
            let dx = at.x - x, dy = at.y - y
            let d = (dx * dx + dy * dy).squareRoot()
            guard d <= reach else { continue }
            let score = p.hub ? d - hubLead : d
            if score < least { least = score; best = i }
        }
        return best
    }

    /// What the search box finds by name, at most 6: what is called just that first, then hubs, then the most linked.
    public static func find(_ g: Graph, _ q: String) -> [Int] {
        let low = q.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !low.isEmpty else { return [] }
        let hits = g.nodes.indices.filter { g.lower[$0].contains(low) }
        return Array(hits.sorted { a, b in
            let same = (g.lower[a] == low, g.lower[b] == low)
            if same.0 != same.1 { return same.0 }
            if g.nodes[a].hub != g.nodes[b].hub { return g.nodes[a].hub }
            return g.nodes[a].d != g.nodes[b].d ? g.nodes[a].d > g.nodes[b].d : a < b
        }.prefix(6))
    }

    /// The card of a picked thing: its kind, its links by type, the hubs and busiest things it is linked to.
    public struct Card: Equatable, Sendable {
        public struct With: Equatable, Sendable, Identifiable {
            public var index: Int, title: String
            public var id: Int { index }
            public init(index: Int, title: String) { self.index = index; self.title = title }
        }
        public var kind: String, subject: String?, title: String, links: String, with: [With], more: Int
        public init(kind: String, subject: String?, title: String, links: String, with: [With], more: Int) {
            self.kind = kind; self.subject = subject; self.title = title; self.links = links; self.with = with; self.more = more
        }
    }

    public static func card(_ g: Graph, _ i: Int) -> Card? {
        guard g.nodes.indices.contains(i) else { return nil }
        let n = g.nodes[i]
        var order: [Int] = [], by: [Int: Int] = [:]
        for t in g.touches[i] {
            if by[t.type] == nil { order.append(t.type) }
            by[t.type, default: 0] += 1
        }
        let total = g.touches[i].count
        let parts = order.enumerated().sorted { a, b in
            let x = by[a.element, default: 0], y = by[b.element, default: 0]
            return x != y ? x > y : a.offset < b.offset
        }.map { "\(by[$0.element, default: 0]) \(g.types[$0.element])" }
        let links = total == 0 ? "Nothing links to it yet" : "\(total) link\(total == 1 ? "" : "s"): \(parts.joined(separator: ", "))"
        let others = g.near(i).enumerated().sorted { a, b in
            let x = g.nodes[a.element], y = g.nodes[b.element]
            if x.hub != y.hub { return x.hub }
            return x.d != y.d ? x.d > y.d : a.offset < b.offset
        }.map(\.element)
        return Card(kind: kindWord(n.kind), subject: n.kind == "subject" ? nil : n.s, title: n.t, links: links,
                    with: others.prefix(4).map { Card.With(index: $0, title: short(g.nodes[$0].t, 28)) }, more: max(0, others.count - 4))
    }

    // MARK: the tidy-up

    public enum TidyLine: Equatable, Sendable {
        /// "12 files not tied to a unit yet", and the subjects with the most
        case loose(String, detail: String)
        /// "Same one twice?" and the two, each opening
        case twice(Node, Node)
        /// "3 files linked to nothing", and the first few
        case orphans(String, detail: String)
    }

    /// The tidy-up's one quiet line and what opens under it: "`summary`", then "`count` to tidy" when there is any.
    public struct Tidy: Equatable, Sendable {
        public var summary: String, count: Int, lines: [TidyLine]
        public init(summary: String, count: Int, lines: [TidyLine]) { self.summary = summary; self.count = count; self.lines = lines }
    }

    public static func tidy(_ l: Lint) -> Tidy {
        var lines: [TidyLine] = []
        let loose = l.loose.reduce(0) { $0 + $1.count }
        if loose > 0 {
            let most = l.loose.enumerated().sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            let detail = most.prefix(3).map { "\($0.element.subject.title) \($0.element.count)" }.joined(separator: " · ")
            lines.append(.loose("\(thousands(loose)) file\(loose == 1 ? "" : "s") not tied to a unit yet", detail: detail))
        }
        for d in l.duplicates { lines.append(.twice(d.a, d.b)) }
        if !l.orphans.isEmpty {
            let n = l.orphans.count
            lines.append(.orphans("\(thousands(n)) file\(n == 1 ? "" : "s") linked to nothing", detail: l.orphans.prefix(3).map(\.title).joined(separator: " · ")))
        }
        return Tidy(summary: "\(thousands(l.things)) things · \(thousands(l.links)) links", count: lines.count, lines: lines)
    }

    /// 4347 as "4,347", whatever the device's region (as the laptop writes it).
    public static func thousands(_ n: Int) -> String {
        var out = "", digits = String(n.magnitude)[...]
        while digits.count > 3 { out = ",\(digits.suffix(3))\(out)"; digits = digits.dropLast(3) }
        return (n < 0 ? "-" : "") + digits + out
    }
}
