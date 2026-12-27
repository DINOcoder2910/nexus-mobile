import Foundation

/// The backend's card commands (nexus desktop/backend/src/cards.rs), by the names and JSON the laptop's screens use. Each reads or
/// writes files: call them off the main thread. A core older than the cards answers "unknown command", which is thrown.
public extension SharedBackend {
    struct OnBoard: Equatable, Identifiable, Sendable {
        public var path: String
        public var name: String
        /// the notebook it is in
        public var place: String
        /// the card's items there, top first
        public var spots: [Spot]
        public var id: String { path }
        public struct Spot: Equatable, Sendable { public var id: String; public var x, y: Double }
    }

    /// The notes a board's card items point at, in their order. `count`: on how many boards each is too, which looks at every board.
    func cardNotes(_ items: [BoardItem], board: String, count: Bool = false, folder: URL) throws -> [CardNote] {
        let asked: [JSONValue] = items.map { it in
            .object([("src", .string(it.src ?? "")), ("card", .string(it.string("card") ?? ""))])
        }
        let v = try call("cardNotes", [("board", .string(board)), ("cards", .array(asked)), ("count", .bool(count))], folder: folder)
        return (v["cards"]?.array ?? []).compactMap { CardNote($0) }
    }

    /// The Brain's cards by the words typed (newest first with none), each with `boards`; `text` is an excerpt.
    func cards(_ q: String, limit: Int = 60, folder: URL) throws -> [CardNote] {
        let v = try call("cards", [("q", .string(q)), ("limit", .number(Double(limit)))], folder: folder)
        return (v["items"]?.array ?? []).compactMap { CardNote($0) }
    }

    /// The cards read from one file of the data folder.
    func cards(from source: String, folder: URL) throws -> [CardNote] {
        let v = try call("cardsFrom", [("source", .string(source))], folder: folder)
        return (v["cards"]?.array ?? []).compactMap { CardNote($0) }
    }

    func newCard(title: String, text: String = "", color: String? = nil, source: String? = nil, page: Int? = nil, mark: String? = nil,
                 folder: URL) throws -> CardNote {
        var a: [(String, JSONValue)] = [("title", .string(title)), ("text", .string(text))]
        if let color { a.append(("color", .string(color))) }
        if let source { a.append(("source", .string(source))) }
        if let page { a.append(("page", .number(Double(page)))) }
        if let mark { a.append(("mark", .string(mark))) }
        let v = try call("cardNew", a, folder: folder)
        guard let n = CardNote(v) else { throw Failure(description: "The card could not be made.") }
        return n
    }

    /// Keeps a card's title and words. `was`: the words the edit began from, so another device's change since is merged in.
    func saveCard(_ n: CardNote, title: String? = nil, text: String? = nil, was: String? = nil, folder: URL) throws -> CardNote {
        var a: [(String, JSONValue)] = [("path", .string(n.path)), ("id", .string(n.id))]
        if let title { a.append(("title", .string(title))) }
        if let text { a.append(("text", .string(text))) }
        if let was { a.append(("was", .string(was))) }
        guard let saved = CardNote(try call("cardSave", a, folder: folder)) else { throw Failure(description: "The card could not be saved.") }
        return saved
    }

    func boards(of n: CardNote, folder: URL) throws -> [OnBoard] {
        let v = try call("cardBoards", [("path", .string(n.path)), ("id", .string(n.id))], folder: folder)
        return (v["boards"]?.array ?? []).map { b in
            let spots: [OnBoard.Spot] = (b["spots"]?.array ?? []).map { s in
                OnBoard.Spot(id: s["id"]?.string ?? "", x: s["x"]?.number ?? 0, y: s["y"]?.number ?? 0)
            }
            return OnBoard(path: b["path"]?.string ?? "", name: b["name"]?.string ?? "", place: b["where"]?.string ?? "", spots: spots)
        }
    }

    /// Puts cards (Brain ids) on a board that isn't open, in a column at its right; the items' ids, for `takeCards`.
    func putCards(_ ids: [String], on board: String, folder: URL) throws -> [String] {
        let v = try call("cardPut", [("board", .string(board)), ("ids", .array(ids.map { .string($0) }))], folder: folder)
        return (v["spots"]?.array ?? []).compactMap { $0["id"]?.string }
    }

    /// The Undo of `putCards`.
    func takeCards(_ items: [String], off board: String, folder: URL) throws {
        try call("cardOff", [("board", .string(board)), ("items", .array(items.map { .string($0) }))], folder: folder)
    }

    /// The Undo of `newCard`: the note is taken out of the Brain.
    func dropCard(_ id: String, folder: URL) throws { try call("brainRemove", [("id", .string(id))], folder: folder) }
}
