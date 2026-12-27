import Foundation

/// A card on its way from one screen to another (a highlight's row in Nexus PDF dragged onto a board): the note, when there is one,
/// else what to make it from once it is let go. JSON under `CardDrag.type`; the laptop's `text/x-nexus-card` holds the same.
public struct CardDrag: Codable, Equatable, Sendable {
    /// the item provider's type
    public static let type = "app.nexus.card"

    /// A card not made yet: `cardNew`'s fields. `source` is a path in the data folder, `page` counts from 1.
    public struct Make: Codable, Equatable, Sendable {
        public var title: String
        public var text: String
        public var color: String?
        public var source: String?
        public var page: Int?
        public var mark: String?
        public init(title: String, text: String = "", color: String? = nil, source: String? = nil, page: Int? = nil, mark: String? = nil) {
            self.title = title; self.text = text; self.color = color; self.source = source; self.page = page; self.mark = mark
        }
    }

    public var id: String?
    public var path: String?
    public var color: String?
    public var make: Make?

    public init(_ card: CardNote) { id = card.id; path = card.path; color = card.color }
    public init(make: Make) { self.make = make }

    public var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    /// nil for anything that names neither a card nor one to make
    public init?(data: Data) {
        guard let d = try? JSONDecoder().decode(CardDrag.self, from: data), d.make != nil || !(d.id ?? "").isEmpty || !(d.path ?? "").isEmpty else { return nil }
        self = d
    }
}

public extension SharedBackend {
    /// `newCard` from what a drag or a highlight holds.
    func newCard(_ m: CardDrag.Make, folder: URL) throws -> CardNote {
        try newCard(title: m.title, text: m.text, color: m.color, source: m.source, page: m.page, mark: m.mark, folder: folder)
    }
}
