import Foundation

/// A card opened (`cardGet`): its row, all its words, and its tags with their properties (nexus desktop/src/brain/propkinds.ts).
public struct CardFull: Equatable {
    public var row: LibraryCard
    /// its tags in its own order, each as its file says (grey and empty when only cards carry it)
    public var tags: [CardTag]
    public let from: String
    public let file: String?
    /// the Brain's place it is filed in ("Read later")
    public let place: String
    /// a photo's own line on top of its words: shown as the picture, never as words
    public let picture: String

    public init?(_ v: JSONValue) {
        guard let row = LibraryCard(v) else { return nil }
        self.row = row
        tags = (v["tagProps"]?.array ?? []).compactMap(CardTag.init)
        from = v["from"]?.string ?? ""
        file = v["file"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        place = v["place"]?.string ?? ""
        picture = file == nil ? "" : CardPicture.split(row.note.text).picture
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.row == b.row && a.row.note == b.row.note && a.row.kind == b.row.kind && a.row.topics == b.row.topics && a.tags == b.tags && a.from == b.from
            && a.file == b.file && a.place == b.place && a.row.props.map(\.name) == b.row.props.map(\.name) && a.row.props.map(\.value) == b.row.props.map(\.value)
    }

    public var rows: [CardPropRow] { CardPropRow.rows(tags: tags, props: row.props) }

    /// Shows a change before it is written, as `CardLibrary.show` does. `known`: every tag, for the properties of one just put on.
    public mutating func show(_ c: CardCommand, known: [CardTag] = []) {
        let a = JSONValue.object(c.args)
        func names(_ k: String) -> [String] { (a[k]?.array ?? []).compactMap(\.string) }
        switch c.cmd {
        case "cardSet":
            guard names("ids").contains(row.id) else { return }
            let off = names("removeTags")
            tags.removeAll { t in off.contains { CardLibrary.same($0, t.name) } }
            for n in names("addTags") where !tags.contains(where: { CardLibrary.same($0.name, n) }) {
                tags.append(known.first { CardLibrary.same($0.name, n) } ?? CardTag(name: n, saved: false))
            }
            row.tags = tags.map(\.name)
            for (name, value) in a["props"]?.object ?? [] {
                let i = row.props.firstIndex { CardLibrary.same($0.name, name) }
                if value == .null { if let i { row.props.remove(at: i) } }
                else if let i { row.props[i].value = value }
                else { row.props.append((name: name, value: value)) }
            }
        case "tagSave":
            guard let n = a["name"]?.string, let i = tags.firstIndex(where: { CardLibrary.same($0.name, n) }) else { return }
            if let c = a["color"]?.string { tags[i].color = c }
            if let p = a["props"]?.array { tags[i].props = p.compactMap(CardProp.init) }
        default: break
        }
    }
}

/// One row of a card: a property, its value, and which of the card's tags have it (none: its tag was taken off, the value stayed).
public struct CardPropRow: Identifiable {
    public let prop: CardProp
    public let value: JSONValue?
    public var tags: [CardTag]
    public var id: String { prop.name.lowercased() }

    /// Each tag's properties in the tag's own order (one two tags share once), then values no tag of it explains.
    public static func rows(tags: [CardTag], props: [(name: String, value: JSONValue)]) -> [CardPropRow] {
        var out: [CardPropRow] = []
        for t in tags {
            for p in t.props {
                if let i = out.firstIndex(where: { CardLibrary.same($0.prop.name, p.name) }) { out[i].tags.append(t); continue }
                out.append(CardPropRow(prop: p, value: props.first { CardLibrary.same($0.name, p.name) }?.value, tags: [t]))
            }
        }
        for (name, value) in props where !out.contains(where: { CardLibrary.same($0.prop.name, name) }) {
            out.append(CardPropRow(prop: CardProp(name: name, kind: value.array == nil ? .text : .many), value: value, tags: []))
        }
        return out
    }
}

/// Something that mentions a card (`cardMentions`).
public struct CardMention: Equatable, Identifiable {
    public enum Kind: String { case board, note, day, card, topic }
    public let path: String, title: String, kind: Kind, excerpt: String
    /// the board's text block it stands in
    public let block: String?
    public let day: String
    public var id: String { path + "#" + (block ?? "") }

    public init?(_ v: JSONValue) {
        guard let path = v["path"]?.string, !path.isEmpty else { return nil }
        self.path = path
        title = v["title"]?.string ?? ""
        kind = v["kind"]?.string.flatMap(Kind.init) ?? .note
        excerpt = v["excerpt"]?.string ?? ""
        block = v["block"]?.string
        day = v["day"]?.string ?? ""
    }

    /// The sentence cut around the card's name, so the name can be lit; all of it first when it isn't there.
    public static func around(_ sentence: String, _ title: String) -> (before: String, name: String, after: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let r = sentence.range(of: t, options: .caseInsensitive) else { return (sentence, "", "") }
        return (String(sentence[..<r.lowerBound]), String(sentence[r]), String(sentence[r.upperBound...]))
    }
}

/// A kept photo's words start with the picture itself: shown on its own, and put back in front of the words when they are saved.
public enum CardPicture {
    public static func split(_ text: String) -> (picture: String, words: String) {
        guard let r = text.range(of: #"^\s*!\[[^\]]*\]\(files/[^)]*\)[ \t]*(\n+|$)"#, options: .regularExpression) else { return ("", text) }
        return (text[r].trimmingCharacters(in: .whitespacesAndNewlines), String(text[r.upperBound...]))
    }
    public static func join(_ picture: String, _ words: String) -> String {
        if picture.isEmpty { return words }
        return words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? picture : picture + "\n\n" + words
    }
}

/// Changes to a tag and its properties as the backend's commands; what they do to the cards is cardlib.rs's.
public enum CardEdits {
    /// the colours a tag or a choice can have
    public static let colors = ["grey", "red", "orange", "yellow", "green", "blue", "purple", "pink"]

    /// The colour a new choice starts with: the first not used yet.
    public static func nextColor(_ used: [String]) -> String {
        colors.first { $0 != "grey" && !used.contains($0) } ?? colors[used.count % colors.count]
    }

    /// the lines of a card's file the Brain writes itself (cardlib.rs OWN)
    static let own: Set<String> = ["id", "title", "added", "from", "kind", "url", "file", "topics", "place", "essay", "what", "sorted", "aliases", "tags", "updated",
                                   "source", "page", "at", "mark", "color", "by", "pic", "length", "sound", "where"]
    /// Why a property can't be called this, said while he types it (nil: it can). The backend asks the same.
    public static func nameWrong(_ typed: String) -> String? {
        let n = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if own.contains(n.lowercased()) { return "Every card keeps its own “\(n)” already. Another name, such as “My \(n.lowercased())”?" }
        if n.contains(where: { ":#\n\r".contains($0) }) { return "A name can’t hold : or #." }
        if let f = n.first, "-[\"@".contains(f) { return "A name can’t start with \(f)" }
        return n.count > 60 ? "That is too long for a name." : nil
    }

    /// What was typed for a number: a number (a comma for its point too), the words as they are when it isn't one, null for nothing.
    public static func number(_ typed: String) -> JSONValue {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .null }
        let plain = t.range(of: #"^-?\d+,(\d{1,2}|\d{4,})$"#, options: .regularExpression) != nil ? t.replacingOccurrences(of: ",", with: ".")
            : t.replacingOccurrences(of: #"(\d)[\s,](?=\d{3}(\D|$))"#, with: "$1", options: .regularExpression)
        guard plain.range(of: #"^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$"#, options: .regularExpression) != nil, let n = Double(plain), n.isFinite else { return .string(t) }
        return .number(n)
    }

    static func json(_ p: CardProp) -> JSONValue {
        var o: [(String, JSONValue)] = [("name", .string(p.name)), ("kind", .string(p.kind.rawValue))]
        if p.kind == .choice || p.kind == .many {
            o.append(("options", .array(p.options.map { .object([("name", .string($0.name)), ("color", .string($0.color))]) })))
        }
        return .object(o)
    }
    public static func save(_ tag: CardTag, props: [CardProp]) -> CardCommand {
        CardCommand("tagSave", [("name", .string(tag.name)), ("props", .array(props.map(json)))])
    }
    public static func color(_ tag: String, _ color: String) -> CardCommand { CardCommand("tagSave", [("name", .string(tag)), ("color", .string(color))]) }
    public static func rename(tag: String, to: String) -> CardCommand { CardCommand("tagRename", [("name", .string(tag)), ("to", .string(to))]) }
    public static func remove(tag: String) -> CardCommand { CardCommand("tagRemove", [("name", .string(tag))]) }

    /// The property changed (nil: taken off) on each of these tags that has it.
    public static func change(_ name: String, on tags: [CardTag], to: CardProp?) -> [CardCommand] {
        tags.filter { t in t.props.contains { CardLibrary.same($0.name, name) } }.map { t in
            save(t, props: t.props.compactMap { p in CardLibrary.same(p.name, name) ? to.map { CardProp(name: p.name, kind: $0.kind, options: $0.options) } : p })
        }
    }
    public static func rename(prop: String, on tags: [CardTag], to: String) -> [CardCommand] {
        tags.map { CardCommand("propRename", [("tag", .string($0.name)), ("name", .string(prop)), ("to", .string(to))]) }
    }
    public static func rename(option: String, of prop: String, on tags: [CardTag], to: String) -> [CardCommand] {
        tags.map { CardCommand("optionRename", [("tag", .string($0.name)), ("prop", .string(prop)), ("name", .string(option)), ("to", .string(to))]) }
    }
    /// A property with one more choice (the same one when it has it).
    public static func adding(_ option: String, to p: CardProp) -> CardProp {
        if p.options.contains(where: { CardLibrary.same($0.name, option) }) { return p }
        return CardProp(name: p.name, kind: p.kind, options: p.options + [.init(name: option, color: nextColor(p.options.map(\.color)))])
    }
}
