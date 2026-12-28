import Foundation

/// The band at the top of the Brain (Dec 23 2026; nexus desktop/src/brain/mapdraw.ts, keep the two the same): the graph of
/// everything linked (`linkGraph`) as clusters, one for each subject, college, project, person and topic, and where each stands in
/// a band of a given size with room for its name. Pure: the same graph always gives the same picture.
public enum BrainBand {
    // MARK: the graph

    public struct Node: Equatable {
        public var key: String
        public var kind: String
        public var title: String
        /// its subject's name
        public var subject: String?
        public var hub: Bool
        /// how many links it has
        public var links: Int
        /// the hub it sits beside (its place in `nodes`), -1 for none
        public var home: Int
        public init(key: String, kind: String, title: String, subject: String? = nil, hub: Bool = false, links: Int, home: Int = -1) {
            self.key = key; self.kind = kind; self.title = title; self.subject = subject; self.hub = hub; self.links = links; self.home = home
        }
    }

    public struct Graph {
        public var nodes: [Node]
        /// each link's two ends (places in `nodes`)
        public var edges: [(Int, Int)]
        /// still being worked out: ask again in a moment
        public var reading: Bool
        public init(nodes: [Node], edges: [(Int, Int)], reading: Bool = false) { self.nodes = nodes; self.edges = edges; self.reading = reading }

        /// The `linkGraph` command's answer.
        public init(_ v: JSONValue) {
            var ns: [Node] = []
            for n in v["nodes"]?.array ?? [] {
                ns.append(Node(key: n["k"]?.string ?? "", kind: n["kind"]?.string ?? "", title: n["t"]?.string ?? "", subject: n["s"]?.string,
                               hub: n["hub"]?.bool ?? false, links: Int(n["d"]?.number ?? 0), home: Int(n["h"]?.number ?? -1)))
            }
            var es: [(Int, Int)] = []
            for e in v["edges"]?.array ?? [] {
                guard let a = e.array, a.count >= 2, let from = a[0].number, let to = a[1].number else { continue }
                let f = Int(from), t = Int(to)
                if ns.indices.contains(f), ns.indices.contains(t) { es.append((f, t)) }
            }
            nodes = ns
            edges = es
            reading = v["reading"]?.bool ?? false
        }
    }

    /// What a cluster is coloured by: its subject (by name), or its own kind.
    public enum Hue: Equatable { case subject(String), kind(String) }

    /// One thing around a cluster's middle, -1 to 1 either way; `fresh` when kept in the last two weeks.
    public struct Point: Equatable {
        public var x: Double
        public var y: Double
        public var fresh: Bool
        public var hub: Bool
    }

    public struct Cluster: Identifiable, Equatable {
        public var key: String
        public var title: String
        public var kind: String
        public var hue: Hue
        /// how many things are around it
        public var count: Int
        /// the ids of what he kept about it
        public var items: Set<String>
        public var points: [Point]
        /// the clusters it shares links with, and how many
        public var near: [String: Int]
        public var id: String { key }
        /// the name in the band: without a bracket at its end, as the laptop's wsShort
        public var short: String { BrainBand.short(title) }
    }

    static let kinds: Set<String> = ["subject", "college", "project", "person", "topic"]

    /// A number from a key, the same every time (FNV-1a over UTF-16, as the laptop's `hash`).
    public static func hash(_ k: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for u in k.utf16 { h ^= UInt32(u); h = h &* 16777619 }
        return h
    }
    static func unit(_ h: UInt32) -> Double { Double(h % 100000) / 100000 }

    public static func short(_ name: String) -> String {
        guard let r = name.range(of: #"\s*\([^)]*\)\s*$"#, options: .regularExpression) else { return name }
        let s = String(name[..<r.lowerBound])
        return s.isEmpty ? name : s
    }

    /// How far a hub's own things reach around it.
    static func reach(_ kind: String, _ m: Int) -> Double {
        kind == "subject" ? 40 + 13 * Double(m).squareRoot() : 10 + 5 * Double(m).squareRoot()
    }

    // MARK: the clusters

    /// The graph as clusters, the ones with most kept and most around them first; a hub with nothing around it makes none.
    /// `since`: a thing kept on that day or later is fresh. One pass over the things and one over the links.
    public static func clusters(_ g: Graph, items: [Brain.Item], since: String) -> [Cluster] {
        let nodes = g.nodes
        var kids = [Int](repeating: 0, count: nodes.count)
        for n in nodes where nodes.indices.contains(n.home) { kids[n.home] += 1 }
        let tops = roots(nodes)

        var by: [Int: Cluster] = [:]
        var order: [Int] = []
        for (i, n) in nodes.enumerated() where n.links > 0 && kinds.contains(n.kind) {
            by[i] = Cluster(key: n.key, title: n.title, kind: n.kind, hue: hue(i, nodes), count: 0, items: [], points: [], near: [:])
            order.append(i)
        }
        var kept: [String: Brain.Item] = [:]
        for i in items { kept["file:" + i.path] = i }

        func put(_ r: Int, _ i: Int) {
            guard by[r] != nil else { return }
            let n = nodes[i]
            let it = kept[n.key]
            if let it, by[r]?.items.insert(it.id).inserted != true { return }
            var x: Double, y: Double
            if tops[i] == r {
                (x, y) = offset(i, from: r, nodes, kids)
            } else {
                // a thing beside another hub on the map is drawn beside this one too, from its own key
                let h = Double(hash(n.key)), far = reach(nodes[r].kind, 6)
                x = cos(h) * far
                y = sin(h) * far
            }
            by[r]?.points.append(Point(x: x, y: y, fresh: it.map { $0.day >= since } ?? false, hub: n.hub))
        }
        for (i, n) in nodes.enumerated() where n.links > 0 && tops[i] >= 0 && tops[i] != i { put(tops[i], i) }
        for (a, z) in g.edges {
            if by[z] != nil, kept[nodes[a].key] != nil { put(z, a) }
            if by[a] != nil, kept[nodes[z].key] != nil { put(a, z) }
            let ra = tops[a], rz = tops[z]
            if ra >= 0, rz >= 0, ra != rz, by[ra] != nil, by[rz] != nil { by[ra]?.near[nodes[rz].key, default: 0] += 1 }
        }
        // named on the kept thing itself, though the links haven't been worked out again yet
        var named: [String: [Int]] = [:]
        for i in order { named[nodes[i].title.lowercased(), default: []].append(i) }
        for it in items { for t in it.topics { for i in named[t.lowercased()] ?? [] { by[i]?.items.insert(it.id) } } }

        for i in order {
            guard var c = by[i] else { continue }
            var far = 1.0
            for p in c.points { far = max(far, hypot(p.x, p.y)) }
            for k in c.points.indices { c.points[k].x /= far; c.points[k].y /= far }
            c.count = max(c.points.count, c.items.count, 1)
            by[i] = c
        }
        // a topic called what a subject or person is called is that one's cluster, not a second one beside it
        var first: [String: Int] = [:]
        for i in order where nodes[i].kind != "topic" && first[nodes[i].title.lowercased()] == nil { first[nodes[i].title.lowercased()] = i }
        for i in order where nodes[i].kind == "topic" {
            guard let s = first[nodes[i].title.lowercased()], let c = by[i], var same = by[s] else { continue }
            same.count += c.items.subtracting(same.items).count
            same.items.formUnion(c.items)
            for p in c.points { same.points.append(Point(x: p.x * 0.7, y: p.y * 0.7, fresh: p.fresh, hub: p.hub)) }
            by[s] = same
            by[i] = nil
        }
        func rank(_ c: Cluster) -> Int { (c.kind == "subject" ? 1000 : 0) + c.items.count * 6 + min(200, c.count) }
        let full: [Cluster] = order.compactMap { by[$0] }.filter { !$0.points.isEmpty || !$0.items.isEmpty }
        return full.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra > rb : a.key < b.key
        }
    }

    /// Each thing's cluster (its place in `nodes`), -1 when it is in none.
    private static func roots(_ nodes: [Node]) -> [Int] {
        var top = [Int](repeating: -2, count: nodes.count)
        func root(_ i: Int, _ depth: Int) -> Int {
            if top[i] != -2 { return top[i] }
            let n = nodes[i]
            var r = -1
            if kinds.contains(n.kind) { r = i } else if nodes.indices.contains(n.home), n.home != i, depth < 8 { r = root(n.home, depth + 1) }
            top[i] = r
            return r
        }
        for i in nodes.indices { _ = root(i, 0) }
        return top
    }

    /// Where a thing stands from its cluster's middle: around its home hub, from its own key.
    private static func offset(_ i: Int, from r: Int, _ nodes: [Node], _ kids: [Int]) -> (Double, Double) {
        var x = 0.0, y = 0.0, at = i, steps = 0
        while at != r, steps < 10, nodes.indices.contains(nodes[at].home) {
            let h = hash(nodes[at].key), home = nodes[at].home
            let turn = unit(h) * Double.pi * 2
            let d = reach(nodes[home].kind, max(1, kids[home])) * (0.35 + 0.65 * unit(h >> 7).squareRoot())
            x += cos(turn) * d
            y += sin(turn) * d
            at = home
            steps += 1
        }
        return (x, y)
    }

    /// A hub's colour: its subject's, else its home hub's, else its kind's.
    private static func hue(_ i: Int, _ nodes: [Node]) -> Hue {
        var at = i, steps = 0
        while true {
            let n = nodes[at]
            if let s = n.subject, !s.isEmpty { return .subject(s) }
            guard n.kind != "subject", nodes.indices.contains(n.home), n.home != at, steps < 6 else { return .kind(n.kind) }
            at = n.home
            steps += 1
        }
    }

    // MARK: the band

    public struct Placed: Equatable {
        public var cluster: Cluster
        public var x: Double
        public var y: Double
        public var r: Double
        /// the name's width
        public var width: Double
    }

    /// Where each cluster goes in a band `w` by `h`: a big one in a column of its own, small ones two to a column, never touching and
    /// with room for the name under each (`widthOf`, points; `name` its height); the ones that don't fit are left to the list below.
    /// `top`: the biggest a disc gets (a low band has smaller ones, so two small ones still stand over each other in it)
    public static func pack(_ list: [Cluster], w: Double, h: Double, name: Double = 22, top: Double = 72, widthOf: (String) -> Double) -> [Placed] {
        struct Sized { var c: Cluster; var r: Double; var w: Double }
        struct Col { var l: [Sized]; var w: Double }
        let gap = 26.0, minR = 13.0
        let most = Double(max(24, list.map(\.count).max() ?? 1))
        let maxR = max(minR, min(top, (h - name) / 2 - 6))
        let half = (h - 2 * name) / 4 - 3
        var cols: [Col] = []
        var used = 0.0
        // the column with room for a second small one
        var open: Int?
        for c in list {
            let s = Sized(c: c, r: minR + (maxR - minR) * (Double(c.count) / most).squareRoot(), w: min(150, widthOf(c.short)))
            let own = max(2 * s.r, s.w) + gap
            if s.r <= half, let o = open {
                let wide = max(cols[o].w, own)
                if used - cols[o].w + wide <= w {
                    used += wide - cols[o].w
                    cols[o].w = wide
                    cols[o].l.append(s)
                    open = nil
                    continue
                }
            }
            if used + own > w { continue }
            cols.append(Col(l: [s], w: own))
            used += own
            if s.r <= half { open = cols.count - 1 }
        }
        // the order across is each column's own, not its size, so the band doesn't read as a ranking
        cols.sort { hash($0.l[0].c.key) < hash($1.l[0].c.key) }
        let air = cols.isEmpty ? 0 : min(90, (w - used) / Double(cols.count))
        var x = (w - used - air * Double(cols.count)) / 2
        var out: [Placed] = []
        for col in cols {
            let cx = x + (col.w + air) / 2
            if col.l.count == 1 {
                let s = col.l[0]
                let room = h - name - 2 * s.r
                let y = s.r + room * (0.2 + 0.6 * unit(hash(s.c.key) >> 5))
                out.append(Placed(cluster: s.c, x: cx, y: y, r: s.r, width: s.w))
            } else {
                for (j, s) in col.l.enumerated() {
                    let y = Double(j) * (h / 2) + (h / 2 - name) / 2
                    out.append(Placed(cluster: s.c, x: cx, y: y, r: s.r, width: s.w))
                }
            }
            x += col.w + air
        }
        return out
    }
}

public extension Brain {
    /// What was kept on one day.
    struct DayGroup: Identifiable {
        public var day: String
        public var items: [Item]
        public var id: String { day }
    }

    /// The kept things by day, in the order they come (newest first): one pass, so thousands stay quick.
    static func byDay(_ items: [Item]) -> [DayGroup] {
        var out: [DayGroup] = []
        var at: [String: Int] = [:]
        for x in items {
            if let i = at[x.day] { out[i].items.append(x) } else {
                at[x.day] = out.count
                out.append(DayGroup(day: x.day, items: [x]))
            }
        }
        return out
    }
}
