import Foundation

/// A recorded class filed onto a page of its subject's notebook, and its flashcards into the subject's "From classes" deck: the
/// laptop's `class_onto_board` (recordings.rs, Dec 2), so a class accepted on the iPad or iPhone gets the same page and cards.
public enum ClassPage {
    /// `<the subject's notebook>/Classes/<day> <title>.board`, and that notebook (its notebook.json may need writing).
    public static func board(subject id: String, title: String, day: String, _ s: WriteOnIt.Subjects) -> (board: String, notebook: String)? {
        guard let ws = s.workstreams[id] else { return nil }
        let nb = WriteOnIt.notebooks(of: id, s).first ?? BoardFormat.notebooks + "/" + YouTube.safeName(ws.name)
        let name = YouTube.safeName("\(day) \(title)")
        return ("\(nb)/Classes/\(name.isEmpty ? day : name).board", nb)
    }

    /// A notebook.json with "Classes" last in its `order`, or nil when it keeps no order or already names it (the laptop's order_last).
    public static func orderLast(_ notebookJSON: String, entry: String = "Classes") -> String? {
        guard let v = try? JSONValue.parse(notebookJSON), let order = v["order"]?.array else { return nil }
        if order.contains(where: { $0.string == entry }) { return nil }
        return v.setting("order", .array(order + [.string(entry)])).pretty + "\n"
    }

    /// The subject's deck of class flashcards.
    public static func deck(folder: String) -> String { (folder.isEmpty ? "" : folder + "/") + "study/decks/classes.yaml" }

    /// The deck's heading, the first time a card goes in.
    public static func deckHeading(subjectName: String) -> String {
        "id: classes\ntitle: From classes\ndescription: Flashcards Claude made from your recorded \(subjectName) classes, tagged with the unit.\nflip: true\ncards: []\n"
    }

    /// A picture of the class, with its size in pixels (for its height on the page).
    public struct Picture: Sendable {
        /// Its data-folder path.
        public var file: String
        public var width: Double
        public var height: Double
        public init(file: String, width: Double, height: Double) { self.file = file; self.width = width; self.height = height }
    }

    /// The notes block's markdown: the summary, what was taught, the examples, the moments and the flashcards.
    public static func notes(_ p: Recordings.Proposal, day: String, subjectName: String) -> String {
        let c = p.classNotes
        let unit = c?.unit ?? ""
        var md = ["# \(p.title)", "", "\(day) · \(subjectName)" + (unit.isEmpty ? "" : " · \(unit)")]
        let summary = p.summary.trimmed
        if !summary.isEmpty { md += ["", summary] }
        let taught = (c?.taught ?? "").trimmed
        if !taught.isEmpty { md += ["", "## What was taught", "", taught] }
        let ex = c?.examples ?? []
        if !ex.isEmpty { md += ["", "## Examples", ""] + ex.map { "- \($0)" } }
        if !p.moments.isEmpty {
            md += ["", "## Moments", ""] + p.moments.map { "- \(Recordings.clock($0.at)) · \(Recordings.pinLabel($0.kind)): \($0.what.trimmed)" }
        }
        let cards = (c?.cards ?? []).filter(\.take)
        if !cards.isEmpty { md += ["", "## Flashcards", ""] + cards.map { "- **\($0.front)**  \n  \($0.back)" } }
        md += ["", "*From the class recorded on \(day): Recordings has its sound and the full transcript.*"]
        return md.joined(separator: "\n") + "\n"
    }

    /// The transcript block's markdown, or nil when nothing was heard.
    public static func words(_ t: Recordings.Transcript?, speakers: [String: String]) -> String? {
        let ps = t?.paragraphs() ?? []
        guard !ps.isEmpty else { return nil }
        var l = ["## Transcript"]
        for x in ps {
            let who: String = x.speaker.map { " " + (speakers[$0] ?? $0) } ?? ""
            l += ["", "**\(Recordings.clock(x.start))\(who):** \(x.text)"]
        }
        return l.joined(separator: "\n") + "\n"
    }

    /// The page's files, by their path inside the board's folder: board.json (its source the recording), the two blocks' text and
    /// the tiles holding the notes block (x 0, 760 wide), the pictures down a column beside it (x 820, 480 wide) and the transcript.
    public static func files(board: String, recording path: String, notes: String, words: String?, pictures: [Picture],
                             created: Date = Date()) -> [(file: String, text: String)] {
        var items = [BoardItem(id: "tx1", type: "text", x: 0, y: 0, fields: [("w", .number(760))])]
        let px: Double = 820, pw: Double = 480
        var y: Double = 0
        for (i, pic) in pictures.enumerated() {
            let w: Double = max(pic.width, 1)
            let ph: Double = (pw * pic.height / w).rounded()
            items.append(BoardItem(id: "im\(i + 1)", type: "image", x: px, y: y, fields: [
                ("src", .string(BoardLinks.rel(from: board, to: pic.file))), ("w", .number(pw)), ("h", .number(ph)),
            ]))
            y += ph + 24
        }
        let tx: Double = y > 0 ? px + pw + 60 : px
        if words != nil { items.append(BoardItem(id: "tx2", type: "text", x: tx, y: 0, fields: [("w", .number(720))])) }
        var out: [(file: String, text: String)] = [(BoardFormat.textFile("tx1"), notes)]
        if let words { out.append((BoardFormat.textFile("tx2"), words)) }
        var tiles: [String: [BoardItem]] = [:]
        for it in items { tiles[BoardFormat.tileKey(it.x, it.y), default: []].append(it) }
        for k in tiles.keys.sorted() { out.append((BoardFormat.tileFile(k), BoardFiles.tileJSON(strokes: [], items: tiles[k] ?? []))) }
        var meta: JSONValue = (try? JSONValue.parse(BoardFormat.boardJSON(created: created))) ?? .object([])
        meta = meta.setting("source", .object([("recording", .string(path))]))
        out.append(("board.json", BoardFormat.metaText(meta)))
        return out
    }

    /// The ticked flashcards added to the deck's text (its heading first when it is new), tagged with the unit ("class" without one)
    /// and pointing at the page they came from.
    public static func addCards(_ cards: [Recordings.Card], to text: String, unit: String?, subjectName: String, from board: String?, day: String) throws -> (text: String, added: Int) {
        var t = text.trimmed.isEmpty ? deckHeading(subjectName: subjectName) : text
        let tag = (unit ?? "").trimmed.isEmpty ? "class" : (unit ?? "").trimmed
        var n = 0
        for c in cards where c.take {
            t = try SpanishCards.addCardText(t, front: c.front, back: c.back, tags: [tag], day: day, plainTags: true, from: board ?? "").text
            n += 1
        }
        return (t, n)
    }
}
