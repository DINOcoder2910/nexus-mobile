import Foundation

/// A node of a mind map on a board (docs/data-format.md "Mind map"), kept as its JSON object: an edit leaves every field and node this
/// app doesn't know as it was.
public struct MapNode: Equatable {
    public private(set) var json: JSONValue

    public init?(_ v: JSONValue?) {
        guard let v, v.object != nil, v["id"]?.string != nil else { return nil }
        json = v
    }
    public init(id: String, text: String, kids: [MapNode] = []) {
        json = .object([("id", .string(id)), ("text", .string(text))])
        if !kids.isEmpty { json = json.setting("kids", .array(kids.map(\.json))) }
    }

    public var id: String { json["id"]?.string ?? "" }
    public var text: String { json["text"]?.string ?? "" }
    /// a Brain card in the node's place: its id
    public var card: String? { json["card"]?.string.flatMap { $0.isEmpty ? nil : $0 } }
    public var isFolded: Bool { json["fold"]?.bool == true }
    /// its own colour, when it is one of the palette's
    public var color: String? { json["color"]?.string.flatMap { CardColor(rawValue: $0) == nil ? nil : $0 } }
    /// its branches (what this app can't read stays where it is, unseen)
    public var kids: [MapNode] { (json["kids"]?.array ?? []).compactMap { MapNode($0) } }

    public func with(_ key: String, _ value: JSONValue?) -> MapNode {
        var c = self
        c.json = json.setting(key, value)
        return c
    }
}

/// Mind maps on a board: the tree, its edits and colours, without the screen. The laptop's rules (nexus desktop/src/board/mindmap.ts),
/// held to the same cases (dev/shared/mindmap.json). Where nodes go: MindMapLayout.swift; lists in and out: MindMapWords.swift.
public enum MindMap {
    public static let type = "mindmap"
    public enum Way: String, Sendable { case right, down }

    /// the colours the first-level branches take in turn
    public static let branchColors = ["blue", "green", "orange", "purple", "pink", "yellow", "red"]

    public static func isMap(_ it: BoardItem) -> Bool { it.type == type }
    public static func way(_ it: BoardItem) -> Way { it.string("way") == "down" ? .down : .right }
    public static func root(_ it: BoardItem) -> MapNode? { MapNode(it.json["root"]) }

    /// A new map; `box` is written with it.
    public static func item(id: String, root: MapNode, way: Way = .right, x: Double, y: Double, size: Size) -> BoardItem {
        BoardItem(id: id, type: type, x: whole(x), y: whole(y), fields: [
            ("way", .string(way.rawValue)), ("root", root.json), ("box", boxField(root, way, size)),
        ])
    }

    /// The map after an edit: branches that were there keep their colour, and `box` is written with the change.
    public static func saved(_ it: BoardItem, root after: MapNode, way: Way? = nil, size: Size) -> BoardItem {
        let now: MapNode = root(it).map { settled($0, after) } ?? after
        let w: Way = way ?? MindMap.way(it)
        var out: BoardItem = it.with("root", now.json)
        if way != nil { out = out.with("way", .string(w.rawValue)) }
        return out.with("box", boxField(now, w, size))
    }

    /// `box` as it is kept: [left, top, width, height] from the root's top left corner.
    static func boxField(_ root: MapNode, _ way: Way, _ size: Size) -> JSONValue {
        let b: Box = layout(root, way, size: size).box
        return .array([b.left, b.top, b.right - b.left, b.bottom - b.top].map { .number(whole($0)) })
    }

    /// All of a map on the board as its `box` says; worked out roughly when it has none.
    public static func bounds(_ it: BoardItem) -> (x: Double, y: Double, w: Double, h: Double) {
        let n: [Double] = (it.json["box"]?.array ?? []).compactMap(\.number)
        if n.count == 4, n[2] > 0, n[3] > 0 { return (it.x + n[0], it.y + n[1], n[2], n[3]) }
        guard let r = root(it) else { return (it.x, it.y, 160, 48) }
        let b: Box = layout(r, way(it), size: guess).box
        return (it.x + b.left, it.y + b.top, b.right - b.left, b.bottom - b.top)
    }
    /// About a node's size, for a map no app has drawn yet.
    static let guess: Size = { n, level in
        let wide: Double = level == 0 ? 10 : level == 1 ? 8 : 7
        let side: Double = level == 0 ? 38 : level == 1 ? 26 : 16
        let line: Double = level == 0 ? 25 : level == 1 ? 21 : 19
        let words = Double(max(1, n.text.utf16.count)) * wide
        let lines: Double = (words / textMax).rounded(.up)
        return (min(textMax, words) + side, lines * line + (level == 0 ? 22 : level == 1 ? 14 : 8))
    }

    /// as JavaScript rounds
    static func whole(_ n: Double) -> Double { (n + 0.5).rounded(.down) + 0 }

    // MARK: finding

    public struct Found: Equatable {
        public var node: MapNode
        public var up: MapNode?
        public var level: Int
        /// its place among its siblings
        public var at: Int
    }
    public static func find(_ root: MapNode, _ id: String) -> Found? {
        func look(_ n: MapNode, _ up: MapNode?, _ level: Int, _ at: Int) -> Found? {
            if n.id == id { return Found(node: n, up: up, level: level, at: at) }
            for (i, k) in n.kids.enumerated() { if let f = look(k, n, level + 1, i) { return f } }
            return nil
        }
        return look(root, nil, 0, 0)
    }
    public static func walk(_ n: MapNode, level: Int = 0, _ f: (MapNode, Int) -> Void) {
        f(n, level)
        for k in n.kids { walk(k, level: level + 1, f) }
    }
    /// how many nodes a fold of it hides
    public static func under(_ n: MapNode) -> Int { n.kids.reduce(0) { $0 + 1 + under($1) } }
    public static func ids(_ n: MapNode) -> Set<String> {
        var out = Set<String>()
        walk(n) { x, _ in out.insert(x.id) }
        return out
    }
    /// the branch after `id` among its siblings (nil: it is last)
    public static func next(_ root: MapNode, _ id: String) -> String? {
        guard let f = find(root, id), let kids = f.up?.kids, kids.indices.contains(f.at + 1) else { return nil }
        return kids[f.at + 1].id
    }

    // MARK: edits (each gives a new root)

    /// The node changed by `f`, or taken out (nil).
    static func change(_ n: MapNode, _ id: String, _ f: (MapNode) -> MapNode?) -> MapNode? {
        if n.id == id { return f(n) }
        guard let had = n.json["kids"]?.array else { return n }
        var hit = false
        var kids: [JSONValue] = []
        for k in had {
            guard !hit, let node = MapNode(k), let _ = find(node, id) else { kids.append(k); continue }
            hit = true
            if let c = change(node, id, f) { kids.append(c.json) }
        }
        if !hit { return n }
        return kids.isEmpty ? n.with("kids", nil).with("fold", nil) : n.with("kids", .array(kids))
    }
    /// A field of a node set, or taken away (nil).
    public static func patch(_ root: MapNode, _ id: String, _ key: String, _ value: JSONValue?) -> MapNode {
        change(root, id) { $0.with(key, value) } ?? root
    }
    /// A node put under `parent`, before its branch `before` (nil: last); a folded parent opens.
    public static func insert(_ root: MapNode, _ node: MapNode, under parent: String, before: String?) -> MapNode {
        change(root, parent) { p in
            var kids: [JSONValue] = p.json["kids"]?.array ?? []
            let at: Int = before.flatMap { b in kids.firstIndex { MapNode($0)?.id == b } } ?? kids.count
            kids.insert(node.json, at: at)
            return p.with("fold", nil).with("kids", .array(kids))
        } ?? root
    }
    public static func remove(_ root: MapNode, _ id: String) -> MapNode {
        id == root.id ? root : change(root, id) { _ in nil } ?? root
    }
    /// A branch moved under `parent`, before `before`; nil when it would change nothing or go inside itself.
    public static func move(_ root: MapNode, _ id: String, under parent: String, before: String?) -> MapNode? {
        guard let f = find(root, id), let up = f.up, !ids(f.node).contains(parent), find(root, parent) != nil else { return nil }
        let to: String? = before == id ? next(root, id) : before
        if up.id == parent, next(root, id) == to { return nil }
        return insert(remove(root, id), f.node, under: parent, before: to)
    }
    /// A branch up a level, right after the one it was under.
    public static func outdent(_ root: MapNode, _ id: String) -> MapNode? {
        guard let up = find(root, id)?.up, let over = find(root, up.id)?.up else { return nil }
        return move(root, id, under: over.id, before: next(root, up.id))
    }
    /// A branch one place on (or back) among its siblings.
    public static func shift(_ root: MapNode, _ id: String, by n: Int) -> MapNode? {
        guard let f = find(root, id), let up = f.up else { return nil }
        let kids: [MapNode] = up.kids
        guard kids.indices.contains(f.at + n) else { return nil }
        let before: String? = n < 0 ? kids[f.at - 1].id : kids.indices.contains(f.at + 2) ? kids[f.at + 2].id : nil
        return move(root, id, under: up.id, before: before)
    }
    /// A branch whose nodes get ids nothing in `taken` has (it joins another map).
    public static func renamed(_ n: MapNode, taken: Set<String>, fresh: () -> String) -> MapNode {
        var out: MapNode = taken.contains(n.id) ? n.with("id", .string(fresh())) : n
        if let kids = n.json["kids"]?.array {
            out = out.with("kids", .array(kids.map { k in MapNode(k).map { renamed($0, taken: taken, fresh: fresh).json } ?? k }))
        }
        return out
    }

    // MARK: colours

    /// Each first-level branch's colour: its own, else the next one no sibling was given.
    public static func colors(_ root: MapNode) -> [String: String] {
        let kids: [MapNode] = root.kids
        let used = Set(kids.compactMap(\.color))
        let free: [String] = branchColors.filter { !used.contains($0) }
        let list: [String] = free.isEmpty ? branchColors : free
        var out: [String: String] = [:]
        var i = 0
        for k in kids {
            if let own = k.color { out[k.id] = own } else { out[k.id] = list[i % list.count]; i += 1 }
        }
        return out
    }
    /// After an edit, the branches that were there keep the colour they had: one that would change by itself gets it written down.
    public static func settled(_ before: MapNode, _ edited: MapNode) -> MapNode {
        let was: [String: String] = colors(before)
        var had = Set<String>() // (those with a colour of their own then)
        for k in before.kids where k.color != nil { had.insert(k.id) }
        var after: MapNode = edited
        for _ in 0..<40 {
            let now: [String: String] = colors(after)
            guard let off = after.kids.first(where: { k in
                k.color == nil && was[k.id] != nil && !had.contains(k.id) && now[k.id] != was[k.id]
            }), let c = was[off.id] else { break }
            after = patch(after, off.id, "color", .string(c))
        }
        return after
    }
}
