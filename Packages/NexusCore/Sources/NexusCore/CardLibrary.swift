import Foundation

// The card library as data, with no screen in it: the cards, tags and views `cardList` answers (nexus desktop/backend cardlib.rs), what
// the table shows of a card, and a view carried between the table and a tag's file. The laptop's half is nexus
// `desktop/src/brain/library/` columns.ts, ids.ts and store.ts, and `brain/propkinds.ts`. The rules for tags, properties and renames are
// the backend's: what is here only shows a change before it is written.

public struct CardProp: Equatable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable { case text, number, date, choice, many, yesno, link, card }
    public struct Option: Equatable, Identifiable {
        public let name: String, color: String
        public var id: String { name }
        public init(name: String, color: String) { self.name = name; self.color = color }
    }
    public let name: String, kind: Kind
    public let options: [Option]
    public var id: String { name }

    public init(name: String, kind: Kind, options: [Option] = []) { self.name = name; self.kind = kind; self.options = options }
    /// A kind this version doesn't know reads as words.
    public init?(_ v: JSONValue) {
        guard let name = v["name"]?.string, !name.isEmpty else { return nil }
        self.init(name: name, kind: v["kind"]?.string.flatMap(Kind.init) ?? .text, options: (v["options"]?.array ?? []).compactMap { o in
            o["name"]?.string.map { Option(name: $0, color: o["color"]?.string ?? "grey") }
        })
    }
}

public struct CardTag: Equatable, Identifiable {
    public let name: String
    public var color: String
    public var props: [CardProp]
    /// its views as its file has them: `CardLibraryColumns.toTable` makes them the table's
    public var views: [JSONValue]
    public let cards: Int
    /// it has a file (else only cards carry it)
    public let saved: Bool
    public var id: String { name }

    public init(name: String, color: String = "grey", props: [CardProp] = [], views: [JSONValue] = [], cards: Int = 0, saved: Bool = true) {
        self.name = name; self.color = color; self.props = props; self.views = views; self.cards = cards; self.saved = saved
    }
    public init?(_ v: JSONValue) {
        guard let name = v["name"]?.string, !name.isEmpty else { return nil }
        self.init(name: name, color: v["color"]?.string ?? "grey", props: (v["props"]?.array ?? []).compactMap(CardProp.init),
                  views: v["views"]?.array ?? [], cards: v["cards"]?.number.map { Int($0) } ?? 0, saved: v["saved"]?.bool ?? true)
    }
}

/// A card as `cardList` answers it, or a topic's page that carries tags.
public struct LibraryCard: Equatable, Identifiable {
    public let id: String, path: String, title: String, kind: String, added: String
    public let topics: [String]
    public var tags: [String]
    /// by the property's name, in the file's order
    public var props: [(name: String, value: JSONValue)]
    public let excerpt: String
    public let mentions: Int
    public let topicPage: Bool
    /// where it was read, its picture, its page or second: the same facts a card on a board has
    public let note: CardNote

    public init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, !id.isEmpty, let note = CardNote(v) else { return nil }
        self.id = id
        self.note = note
        path = note.path
        title = note.title
        kind = note.kind ?? "note"
        added = v["added"]?.string ?? ""
        topics = note.topics
        tags = (v["tags"]?.array ?? []).compactMap(\.string)
        props = (v["props"]?.object ?? []).map { (name: $0.0, value: $0.1) }
        excerpt = v["excerpt"]?.string ?? ""
        mentions = v["mentions"]?.number.map { Int($0) } ?? 0
        topicPage = v["topicPage"]?.bool == true
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.title == b.title && a.tags == b.tags && a.excerpt == b.excerpt && a.mentions == b.mentions && a.added == b.added && a.topicPage == b.topicPage
            && a.note == b.note && a.props.count == b.props.count && zip(a.props, b.props).allSatisfy { $0.name == $1.name && $0.value == $1.value }
    }

    public func has(tag: String) -> Bool { tags.contains { CardLibrary.same($0, tag) } }
    /// Its value of a property, however the name is spelled in the file.
    public func value(_ name: String) -> JSONValue? { (props.first { $0.name == name } ?? props.first { CardLibrary.same($0.name, name) })?.value }
    /// "Redox, page 3"; nothing for a link, whose own top says where it is from
    public var sourceWords: String { note.source == nil ? "" : note.sourceWords }
}

/// Which cards the library shows; each place keeps its own views.
public enum CardsPlace: Hashable, Codable, Sendable {
    case all, tag(String), untagged

    public var name: String {
        switch self {
        case .all: return "Cards"
        case .tag(let t): return t
        case .untagged: return "Not tagged"
        }
    }
    /// what its table is known by on this device (which view was used last)
    public var page: String {
        switch self {
        case .all, .untagged: return "cards"
        case .tag(let t): return "cards-\(CardLibraryColumns.slugOf(t))"
        }
    }
    public func holds(_ c: LibraryCard) -> Bool {
        switch self {
        case .all: return true
        case .tag(let t): return c.has(tag: t)
        case .untagged: return c.tags.isEmpty
        }
    }
}

extension CardsPlace {
    /// a card is dropped here and gets this tag
    public var tag: String? { if case .tag(let t) = self { return t }; return nil }
}

/// One command to the backend that changes cards, tags or views.
public struct CardCommand: Equatable {
    public let cmd: String
    public let args: [(String, JSONValue)]
    public init(_ cmd: String, _ args: [(String, JSONValue)]) { self.cmd = cmd; self.args = args }
    public static func == (a: Self, b: Self) -> Bool { a.cmd == b.cmd && JSONValue.object(a.args) == .object(b.args) }

    /// `props`: a value `.null` empties the property.
    public static func set(_ ids: [String], addTags: [String] = [], removeTags: [String] = [], props: [(String, JSONValue)] = []) -> CardCommand {
        func list(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }
        var a: [(String, JSONValue)] = [("ids", list(ids))]
        if !addTags.isEmpty { a.append(("addTags", list(addTags))) }
        if !removeTags.isEmpty { a.append(("removeTags", list(removeTags))) }
        if !props.isEmpty { a.append(("props", .object(props))) }
        return CardCommand("cardSet", a)
    }
}

public struct CardLibrary: Equatable {
    public var cards: [LibraryCard]
    public var tags: [CardTag]
    /// the whole library's views, as brain/views.json has them
    public var views: [JSONValue]
    /// all the words of a card that has more than its excerpt, for Find (`cardList {only: "words"}`)
    public var full: [String: String] = [:]
    /// who mentions whom is still being worked out: ask again in a moment
    public var reading: Bool

    public init(_ v: JSONValue) {
        cards = (v["cards"]?.array ?? []).compactMap(LibraryCard.init)
        tags = (v["tags"]?.array ?? []).compactMap(CardTag.init)
        views = v["views"]?.array ?? []
        reading = v["reading"]?.bool == true
    }
    public static func words(_ v: JSONValue) -> [String: String] {
        Dictionary((v["words"]?.object ?? []).compactMap { p in p.1.string.map { (p.0, $0) } }, uniquingKeysWith: { $1 })
    }

    public static func same(_ a: String, _ b: String) -> Bool { a == b || a.lowercased() == b.lowercased() }
    public func tag(_ name: String) -> CardTag? { tags.first { Self.same($0.name, name) } }
    public func card(_ id: String) -> LibraryCard? { cards.first { $0.id == id || $0.path == id } }

    // MARK: a change before it is written

    /// What is plain to see at once: a card's tags and values, a view, a tag's colour. A rename or a new card shows with the next read.
    public mutating func show(_ c: CardCommand) {
        let a = JSONValue.object(c.args)
        func list(_ k: String) -> [String] { (a[k]?.array ?? []).compactMap(\.string) }
        switch c.cmd {
        case "cardSet":
            let ids = Set(list("ids") + [a["id"]?.string].compactMap { $0 }), add = list("addTags"), remove = list("removeTags"), whole = a["tags"]?.array?.compactMap(\.string)
            for i in cards.indices where ids.contains(cards[i].id) || ids.contains(cards[i].path) {
                var t = (whole ?? cards[i].tags).filter { x in !remove.contains { Self.same($0, x) } }
                for x in add where !t.contains(where: { Self.same($0, x) }) { t.append(x) }
                if t != cards[i].tags { cards[i].tags = t }
                for (name, value) in a["props"]?.object ?? [] {
                    let at = cards[i].props.firstIndex { Self.same($0.name, name) }
                    let empty = value == .null || value == .string("") || value == .array([])
                    if let at { if empty { cards[i].props.remove(at: at) } else { cards[i].props[at].value = value } } else if !empty { cards[i].props.append((name: name, value: value)) }
                }
            }
        case "brainRemove": cards.removeAll { $0.id == a["id"]?.string }
        case "viewSave", "viewRemove":
            let name = a["tag"]?.string ?? "", at = tags.firstIndex { Self.same($0.name, name) }
            if !name.isEmpty && at == nil { return }
            var l = at.map { tags[$0].views } ?? views
            if c.cmd == "viewRemove" { l.removeAll { $0["id"] == a["id"] } } else if let v = a["view"] {
                if let i = l.firstIndex(where: { $0["id"] == v["id"] }) { l[i] = v } else { l.append(v) }
            }
            if let at { tags[at].views = l } else { views = l }
        case "tagSave":
            guard let at = tags.firstIndex(where: { Self.same($0.name, a["name"]?.string ?? "") }) else { return }
            if let color = a["color"]?.string { tags[at].color = color }
            if let props = a["props"]?.array { tags[at].props = props.compactMap(CardProp.init) }
        default: break
        }
    }
}

// MARK: Undo

/// One file a change wrote: its words before (nil: it wasn't there) and a stamp of what was written. `cardUndo` takes them back whole.
public struct CardUndoStep: Equatable {
    public let path: String
    let text: JSONValue
    var now: JSONValue

    public static func read(_ answer: JSONValue) -> [CardUndoStep] {
        // (`brainRemove` answers the file it took away: nothing is there now)
        if answer["undo"] == nil, let p = answer["path"]?.string, let t = answer["text"], t.string != nil { return [CardUndoStep(path: p, text: t, now: .null)] }
        return (answer["undo"]?.array ?? []).compactMap { u in u["path"]?.string.map { CardUndoStep(path: $0, text: u["text"] ?? .null, now: u["now"] ?? .null) } }
    }
    /// Several changes' undos as one: a file changed twice goes back to before the first, checked against what the last one wrote.
    public static func join(_ lists: [[CardUndoStep]]) -> [CardUndoStep] {
        var out: [CardUndoStep] = []
        for u in lists.joined() {
            if let i = out.firstIndex(where: { $0.path == u.path }) { out[i].now = u.now } else { out.append(u) }
        }
        return out
    }
    public static func command(_ steps: [CardUndoStep]) -> CardCommand {
        CardCommand("cardUndo", [("undo", .array(steps.map { .object([("path", .string($0.path)), ("text", $0.text), ("now", $0.now)]) }))])
    }
}

// MARK: columns

public enum CardLibraryColumns {
    static let kindWords = ["note": "Note", "link": "Link", "photo": "Photo", "voice": "Voice note", "video": "Video", "file": "File", "topic": "Topic", "person": "Person"]
    public static func kindWord(_ kind: String) -> String { kindWords[kind] ?? kind }

    public static func asList(_ v: JSONValue?) -> [String] {
        guard let v, v != .null, v != .string("") else { return [] }
        return v.array.map { $0.map(plain) } ?? [plain(v)]
    }
    /// A value as words, for a box or a line.
    public static func asWords(_ v: JSONValue?) -> String {
        guard let v else { return "" }
        if let b = v.bool { return b ? "Yes" : "No" }
        return asList(v).joined(separator: ", ")
    }
    private static func plain(_ v: JSONValue) -> String { v.string ?? v.number.map(JSONValue.format) ?? v.text }

    static func isDay(_ s: String) -> Bool {
        let b = Array(s.utf8)
        return b.count == 10 && b.indices.allSatisfy { $0 == 4 || $0 == 7 ? b[$0] == 45 : (48...57).contains(b[$0]) }
    }

    /// A value as its column holds it, and the words of one that doesn't fit the kind ("about 300" in a number): shown, never dropped.
    public static func fitted(_ kind: CardProp.Kind, _ v: JSONValue?) -> (value: TableValue, words: String?) {
        guard let v, v != .null, v != .string("") else { return (.none, nil) }
        let not: (TableValue, String?) = (.none, asWords(v))
        switch kind {
        case .number: return v.number.map { (.number($0), nil) } ?? not
        case .yesno: return v.bool.map { (.bool($0), nil) } ?? not
        case .date: return v.string.flatMap { isDay($0) ? (.text($0), nil) : nil } ?? not
        case .many, .card: let l = asList(v); return (l.isEmpty ? .none : .many(l), nil)
        case .choice: let l = asList(v); return l.count > 1 ? not : (.text(l.first), nil)
        case .text, .link: return (.text(asWords(v)), nil)
        }
    }

    /// The choices of a property: its own in their order, then any a card has that isn't one (yet, or any more).
    static func choices(_ p: CardProp, _ cards: [LibraryCard]) -> [TableOption] {
        var out = p.options.map { TableOption($0.name, $0.name, mark: $0.color) }
        var seen = Set(out.map(\.id))
        for c in cards {
            let ids: [String]
            switch fitted(p.kind, c.value(p.name)).value {
            case .text(let s): ids = [s]
            case .many(let l): ids = l
            default: ids = []
            }
            for id in ids where seen.insert(id).inserted { out.append(TableOption(id, id, mark: "grey")) }
        }
        return out
    }

    // (a column is as wide as its words, so the title gets the rest: a letter is about 7 points, a chip has 14 round its words and 4 beside it)
    private static let letter = 7.2, round = 22.0
    private static func fit(_ name: String, _ longest: Double, _ least: Double, _ most: Double) -> Double {
        min(most, max(least, Double(name.count) * 6.8 + round + 18, longest + round)).rounded()
    }
    private static func chips(_ names: [String]) -> Double { names.reduce(0) { $0 + Double($1.count) * letter + 18 } }

    static func column(_ p: CardProp, _ cards: [LibraryCard], _ titles: (String) -> String) -> DataColumn<LibraryCard> {
        let name = p.name, kind = p.kind
        var options: [TableOption]?
        if kind == .choice || kind == .many { options = choices(p, cards) }
        if kind == .card {
            var seen = Set<String>()
            options = cards.flatMap { asList($0.value(name)) }.filter { seen.insert($0).inserted }.map { TableOption($0, titles($0)) }
        }
        let names = Dictionary((options ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
        func most(_ f: (LibraryCard) -> Double) -> Double { cards.reduce(0) { max($0, f($1)) } }
        func letters(_ c: LibraryCard) -> Double { Double(asWords(c.value(name)).count) }
        func odd(_ c: LibraryCard) -> Double { Double((fitted(kind, c.value(name)).words ?? "").count) * letter }
        let width: Double, table: TableKind
        switch kind {
        case .text, .link: (table, width) = (.text, fit(name, most { letters($0) * letter }, 110, 190))
        case .card, .many: (table, width) = (.many, fit(name, most { chips(asList($0.value(name)).map { names[$0] ?? $0 }) }, 100, 200))
        case .choice: (table, width) = (.choice, fit(name, max(most(odd), (options ?? []).map { chips([$0.name]) }.max() ?? 0), 84, 170))
        case .number: (table, width) = (.number, fit(name, most { letters($0) * 7.6 }, 72, 130))
        case .date: (table, width) = (.date, fit(name, most(odd), 116, 160))
        case .yesno: (table, width) = (.yesno, fit(name, most(odd), 72, 130))
        }
        let odds: ((LibraryCard) -> String)? = [.number, .yesno, .date, .choice].contains(kind) ? { fitted(kind, $0.value(name)).words ?? "" } : nil
        return DataColumn(colId(name), name, table, options: options, none: "No \(name.lowercased())", width: width, show: odds) { fitted(kind, $0.value(name)).value }
    }

    /// what is used, the most used first
    private static func uses(_ cards: [LibraryCard], _ of: (LibraryCard) -> [String]) -> [String] {
        var n: [String: Int] = [:]
        for c in cards { for v in of(c) { n[v, default: 0] += 1 } }
        return n.sorted { a, b in a.value != b.value ? a.value > b.value : TableRules.natural(a.key, b.key) == .orderedAscending }.map(\.key)
    }

    /// The columns of the whole library, or of one tag: its properties first, in their order, a card's own facts after them, hidden.
    /// `titles`: a card's title by its id. `full`: all of a card's words, where they are more than its first (CardLibrary.full).
    public static func columns(cards: [LibraryCard], tags: [CardTag], tag: CardTag? = nil, titles: (String) -> String, full: [String: String] = [:]) -> [DataColumn<LibraryCard>] {
        typealias C = DataColumn<LibraryCard>
        let hide = tag != nil
        func list(_ l: [String]) -> TableValue { l.isEmpty ? .none : .many(l) }
        func words(_ s: String) -> TableValue { s.isEmpty ? .none : .text(s) }
        var out: [C] = [C("title", "Title", .text, width: 380) { .text($0.title.isEmpty ? "Untitled" : $0.title) }]
        for p in tag?.props ?? [] { out.append(column(p, cards, titles)) }
        out.append(C("tags", "Tags", .many, options: tags.map { TableOption($0.name, $0.name, mark: $0.color) }, none: "Not tagged", hide: hide, width: 150) { list($0.tags) })
        out.append(C("topics", "About", .many, options: uses(cards) { $0.topics }.map { TableOption($0, $0) }, none: "No topic", hide: hide, width: 140) { list($0.topics) })
        out.append(C("kind", "Kind", .choice, options: uses(cards) { [$0.kind] }.map { TableOption($0, kindWord($0)) }, hide: hide, width: 90) { .text($0.kind) })
        out.append(C("added", "Kept", .date, none: "No day", hide: hide, width: 110) { let d = String($0.added.prefix(10)); return isDay(d) ? .text(d) : .none })
        out.append(C("from", "Read in", .text, hide: true, width: 210) { words($0.sourceWords) })
        out.append(C("mentions", "Mentions", .number, hide: hide, width: 100) { $0.mentions > 0 ? .number(Double($0.mentions)) : .none })
        // (hidden, and what Find reads: all of a card's words, in any view)
        out.append(C("words", "Words", .text, hide: true, width: 320, show: { $0.excerpt }) { words(full[$0.id] ?? $0.excerpt) })
        return out
    }

    /// The property a column of a tag shows; nil for a card's own facts.
    public static func prop(_ column: String, of tag: CardTag?) -> CardProp? { tag?.props.first { colId($0.name) == column } }

    /// A view there is before he makes one.
    public struct FirstView {
        public let id: String, name: String
        public let look: TableLook
        public var empty: String?
    }
    /// The views every library has: all of it, the newest as a list; a tag's as a table, and by its first property that is one choice.
    public static func firstViews(_ tag: CardTag? = nil) -> [FirstView] {
        let newest = [TableSort("added", desc: true)]
        guard let tag else {
            return [FirstView(id: "all", name: "All", look: TableLook(sort: newest), empty: "No cards yet."),
                    FirstView(id: "recent", name: "Recent", look: TableLook(sort: newest, group: [TableGroup("added", desc: true, by: "week")],
                                                                           cols: ["title", "tags", "topics", "added", "words"], layout: "list"))]
        }
        var out = [FirstView(id: "table", name: "Table", look: TableLook(sort: newest), empty: "No card is tagged “\(tag.name)” yet.")]
        if let by = tag.props.first(where: { $0.kind == .choice }) {
            out.append(FirstView(id: "by", name: "By \(by.name.lowercased())", look: TableLook(sort: newest, by: colId(by.name), layout: "board")))
        }
        return out
    }

    /// What a new card starts with, from the group, column and filter it was made in: the values by column id (`cardNew`'s tags, topics, props).
    public static func startsWith(_ values: [(String, JSONValue)], tag: CardTag? = nil) -> (tags: [String], topics: [String], props: [(String, JSONValue)]) {
        var tags = tag.map { [$0.name] } ?? [], topics: [String] = [], props: [(String, JSONValue)] = []
        for (id, v) in values where v != .null && v != .string("") && v != .array([]) {
            if id == "tags" {
                let had = tags
                tags += asList(v).filter { t in !had.contains { CardLibrary.same($0, t) } }
            } else if id == "topics" {
                topics = asList(v)
            } else if let p = prop(id, of: tag) {
                props.append((p.name, v))
            }
        }
        return (tags, topics, props)
    }

    // MARK: ids (ids.ts)

    // In a tag's file and in views.json a column is called what it is: a property by its own name, a card's own facts by @title, @tags …
    // The table takes ids of letters, figures, - and _ alone, 40 at most. The same name has the same id on every device, whatever its case.

    static let own = ["title", "tags", "topics", "kind", "added", "from", "mentions", "words"]

    /// JavaScript's toLowerCase: a Greek word's last sigma has a form of its own there, and not in Swift
    private static func lower(_ s: String) -> String {
        guard s.contains("\u{3A3}") else { return s.lowercased() }
        let u = Array(s.unicodeScalars)
        var out = String.UnicodeScalarView()
        for (i, c) in u.enumerated() {
            let last = c.value == 0x3A3 && i > 0 && u[i - 1].properties.isAlphabetic && !(i + 1 < u.count && u[i + 1].properties.isAlphabetic)
            if last { out.append("\u{3C2}") } else { out.append(contentsOf: c.properties.lowercaseMapping.unicodeScalars) }
        }
        return String(out)
    }

    /// 53 bits of a name (cyrb53), over its UTF-16 units as JavaScript counts them
    static func hash(_ s: String) -> String {
        var a: UInt32 = 0xdead_beef, b: UInt32 = 0x41c6_ce57
        for c in s.utf16 {
            a = (a ^ UInt32(c)) &* 2_654_435_761
            b = (b ^ UInt32(c)) &* 1_597_334_677
        }
        a = ((a ^ (a >> 16)) &* 2_246_822_507) ^ ((b ^ (b >> 13)) &* 3_266_489_909)
        b = ((b ^ (b >> 16)) &* 2_246_822_507) ^ ((a ^ (a >> 13)) &* 3_266_489_909)
        return String(UInt64(b & 2_097_151) << 32 + UInt64(a), radix: 36)
    }

    /// The letters an id can hold ("Año leído" is "ano-leido").
    static func slug(_ s: String, _ most: Int = 22) -> String {
        var out = ""
        for c in lower(CardNames.bare(s)).unicodeScalars {
            if (97...122).contains(c.value) || (48...57).contains(c.value) { out.unicodeScalars.append(c) } else if !out.hasSuffix("-") { out += "-" }
        }
        out = String(out.prefix(most))
        if out.hasPrefix("-") { out.removeFirst() }
        if out.hasSuffix("-") { out.removeLast() }
        return out
    }
    /// A slug that no other name has.
    public static func slugOf(_ name: String) -> String {
        let n = lower(name.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines))
        return [slug(n), hash(n)].filter { !$0.isEmpty }.joined(separator: "-")
    }
    /// The table's id of a column: "@title" is "title", a property "p-status-…".
    public static func colId(_ name: String) -> String { name.hasPrefix("@") ? String(name.dropFirst()) : "p-\(slugOf(name))" }

    // MARK: a view carried across

    /// A view with every column it names given its other name (nil: that part goes); whatever else it holds stays.
    private static func each(_ v: JSONValue, _ to: (String) -> String?) -> JSONValue {
        func rule(_ r: JSONValue) -> JSONValue? {
            if let inner = r["rules"]?.array { let l = inner.compactMap(rule); return l.isEmpty ? nil : r.setting("rules", .array(l)) }
            return named(r)
        }
        func named(_ x: JSONValue) -> JSONValue? { x["col"]?.string.flatMap(to).map { x.setting("col", .string($0)) } }
        var out = v
        if let f = v["filter"], f.object != nil { out = out.setting("filter", f.setting("rules", .array((f["rules"]?.array ?? []).compactMap(rule)))) }
        for k in ["sort", "group"] { if let l = v[k]?.array { out = out.setting(k, .array(l.compactMap(named))) } }
        if let l = v["cols"]?.array { out = out.setting("cols", .array(l.compactMap { $0.string.flatMap(to).map { .string($0) } })) }
        if let l = v["calc"]?.object { out = out.setting("calc", .object(l.compactMap { p in to(p.0).map { ($0, p.1) } })) }
        if let by = v["by"]?.string, !by.isEmpty { out = out.setting("by", to(by).map { .string($0) }) }
        return out
    }
    /// A view of a file, for the table (a property that is gone keeps an id no column has: the table leaves it out).
    public static func toTable(_ v: JSONValue) -> JSONValue { each(v, colId) }
    /// A view of the table, for its file. `props`: the names of the properties there are.
    public static func toFile(_ v: JSONValue, props: [String]) -> JSONValue {
        let names = Dictionary(props.map { (colId($0), $0) }, uniquingKeysWith: { $1 })
        return each(v) { names[$0] ?? (own.contains($0) ? "@\($0)" : nil) }
    }

    /// What to tell the backend after the table changed its views: `before` as the file has them, `after` as the table does. A property a
    /// view names and the tag no longer has (its file may not have come yet) keeps its name.
    public static func viewCommands(before: [JSONValue], after: [JSONValue], tag: CardTag? = nil) -> [CardCommand] {
        let of: [(String, JSONValue)] = tag.map { [("tag", .string($0.name))] } ?? []
        var out: [CardCommand] = []
        for v in before where !after.contains(where: { $0["id"] == v["id"] }) { if let id = v["id"] { out.append(CardCommand("viewRemove", of + [("id", id)])) } }
        for v in after {
            let old = before.first { $0["id"] == v["id"] }
            if let old, toTable(old) == v { continue }
            var named: [String] = []
            if let old { _ = each(old) { if !$0.hasPrefix("@") { named.append($0) }; return $0 } }
            out.append(CardCommand("viewSave", of + [("view", toFile(v, props: named + (tag?.props.map(\.name) ?? [])))]))
        }
        return out
    }
}
